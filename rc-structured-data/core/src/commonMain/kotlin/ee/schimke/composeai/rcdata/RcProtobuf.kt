package ee.schimke.composeai.rcdata

import ee.schimke.composeai.rcdata.RcDataNumberEncoding.Double
import ee.schimke.composeai.rcdata.RcDataNumberEncoding.Fixed32
import ee.schimke.composeai.rcdata.RcDataNumberEncoding.Fixed64
import ee.schimke.composeai.rcdata.RcDataNumberEncoding.ZigZag

/**
 * Protobuf, read without its descriptors: [RcDataStep.Number] into a message, then
 * [RcDataStep.Index] or [RcDataStep.Key] into a repeated field.
 *
 * A message is kept as the fields its bytes hold, and only the ones on a path are looked into, so a
 * write leaves every other field's bytes as they were. Not read: groups, and packed repeated
 * numbers, which are bytes to a reader without descriptors.
 */
@ExperimentalRcStructuredData
public object RcProtobuf : RcDataFormat {
  override val id: String = "protobuf"

  override fun parse(bytes: ByteArray): RcDataNode = RcProtoMessage(readProtoFields(bytes))
}

private const val VARINT = 0
private const val BITS64 = 1
private const val BYTES = 2
private const val BITS32 = 5

/** One field as it was found: [bits] for a number, [bytes] for a string, bytes or a message. */
private class RcProtoField(
  val number: Int,
  val wireType: Int,
  val bits: Long = 0,
  val bytes: ByteArray = NoBytes,
)

private val NoBytes = ByteArray(0)

private class RcProtoMessage(val fields: List<RcProtoField>) : RcDataNode {
  override val elements: List<RcDataNode>
    get() = emptyList()

  override fun child(step: RcDataStep): RcDataNode? {
    if (step !is RcDataStep.Number) return null
    val found = fields.filter { it.number == step.number }
    return if (found.isEmpty()) null else RcProtoValues(step, found)
  }

  override fun scalar(type: RcDataType): RcDataScalar? = null

  override fun withScalar(value: RcDataScalar): RcDataNode? = null

  override fun withChild(step: RcDataStep, child: RcDataNode): RcDataNode? {
    if (step !is RcDataStep.Number) return null
    val values = (child as RcProtoValues).fields.iterator()
    // Each occurrence where the one before it was, so nothing else in the message moves.
    val next = ArrayList<RcProtoField>(fields.size + 1)
    fields.forEach { field ->
      if (field.number != step.number) next += field
      else if (values.hasNext()) next += values.next()
    }
    values.forEach { next += it }
    return RcProtoMessage(next)
  }

  override fun absent(step: RcDataStep): RcDataNode? =
    (step as? RcDataStep.Number)?.let { RcProtoValues(it, emptyList()) }

  override fun encode(): ByteArray = writeProtoFields(fields)
}

/** The occurrences of one field: a repeated field's elements, or the one value of a plain one. */
private class RcProtoValues(val step: RcDataStep.Number, val fields: List<RcProtoField>) :
  RcDataNode {
  override val elements: List<RcDataNode>
    get() = fields.map { RcProtoValues(step, listOf(it)) }

  /**
   * The message a plain field holds. One written in parts is their merge, as protobuf says, which
   * their bytes one after the other are. (Of a scalar written twice the last one counts.)
   */
  private fun message(): RcProtoMessage? {
    if (fields.any { it.wireType != BYTES }) return null
    return try {
      RcProtoMessage(fields.flatMap { readProtoFields(it.bytes) })
    } catch (_: RcDataException) {
      null // A string or bytes, not a message.
    }
  }

  override fun child(step: RcDataStep): RcDataNode? =
    when (step) {
      is RcDataStep.Index,
      is RcDataStep.Key -> elements.getOrNull(elements.positionOf(step))
      else -> message()?.child(step)
    }

  override fun scalar(type: RcDataType): RcDataScalar? {
    val field = fields.lastOrNull() ?: return null
    if (field.wireType == BYTES) {
      if (type != RcDataType.Text) return null
      return try {
        RcDataScalar.Text(field.bytes.decodeToString(throwOnInvalidSequence = true))
      } catch (_: CharacterCodingException) {
        null
      }
    }
    val fixed = step.encoding == Fixed32 || step.encoding == Fixed64
    val number: Number =
      when {
        field.wireType == BITS32 && !fixed -> Float.fromBits(field.bits.toInt())
        field.wireType == BITS64 && !fixed -> kotlin.Double.fromBits(field.bits)
        // Sign extended, as fixed64 is by its width.
        field.wireType == BITS32 -> field.bits.toInt().toLong()
        step.encoding == ZigZag -> (field.bits ushr 1) xor -(field.bits and 1)
        else -> field.bits
      }
    return when (type) {
      RcDataType.Text -> RcDataScalar.Text(number.toString())
      RcDataType.Integer ->
        (number as? Long)
          ?.takeIf { it in Int.MIN_VALUE..Int.MAX_VALUE }
          ?.let { RcDataScalar.Integer(it.toInt()) }
      RcDataType.Float -> RcDataScalar.Float(number.toFloat())
      RcDataType.Boolean -> (number as? Long)?.let { RcDataScalar.Boolean(it != 0L) }
      RcDataType.Count,
      RcDataType.Presence -> null
    }
  }

  override fun withScalar(value: RcDataScalar): RcDataNode? {
    val field = protoField(value, fields.lastOrNull()?.wireType) ?: return null
    return RcProtoValues(step, fields.dropLast(1) + field)
  }

  /** [value] as this field holds it: like the one [found], or else as its encoding says. */
  private fun protoField(value: RcDataScalar, found: Int?): RcProtoField? {
    val wireType =
      found
        ?: when (step.encoding) {
          Fixed32 -> BITS32
          Fixed64,
          Double -> BITS64
          else ->
            when (value) {
              is RcDataScalar.Text -> BYTES
              is RcDataScalar.Float -> BITS32
              else -> VARINT
            }
        }
    if (value is RcDataScalar.Text) {
      if (wireType != BYTES) return null
      return RcProtoField(step.number, BYTES, bytes = value.value.encodeToByteArray())
    }
    if (wireType == BYTES) return null
    val fixed = step.encoding == Fixed32 || step.encoding == Fixed64
    val bits: Long =
      when (value) {
        is RcDataScalar.Float ->
          when {
            fixed || wireType == VARINT -> return null
            wireType == BITS32 -> value.value.toRawBits().toLong() and 0xffffffffL
            else -> value.value.toDouble().toRawBits()
          }
        else -> {
          val long =
            when (value) {
              is RcDataScalar.Integer -> value.value.toLong()
              is RcDataScalar.Boolean -> if (value.value) 1L else 0L
              else -> return null
            }
          when {
            wireType == VARINT ->
              if (step.encoding == ZigZag) (long shl 1) xor (long shr 63) else long
            fixed -> if (wireType == BITS32) long and 0xffffffffL else long
            wireType == BITS32 -> long.toFloat().toRawBits().toLong() and 0xffffffffL
            else -> long.toDouble().toRawBits()
          }
        }
      }
    return RcProtoField(step.number, wireType, bits)
  }

  override fun withChild(step: RcDataStep, child: RcDataNode): RcDataNode? =
    when (step) {
      is RcDataStep.Index,
      is RcDataStep.Key -> {
        val position = elements.positionOf(step)
        if (position < 0) null
        else {
          val field = (child as RcProtoValues).fields.single()
          RcProtoValues(this.step, fields.toMutableList().also { it[position] = field })
        }
      }
      else ->
        message()?.withChild(step, child)?.let {
          val merged = RcProtoField(this.step.number, BYTES, bytes = it.encode())
          RcProtoValues(this.step, listOf(merged))
        }
    }

  override fun absent(step: RcDataStep): RcDataNode? = message()?.absent(step)

  /** A message's own bytes, which its type decodes; any other field as a message of just it. */
  override fun encode(): ByteArray =
    fields.singleOrNull()?.takeIf { it.wireType == BYTES }?.bytes ?: writeProtoFields(fields)

  /**
   * A message, a string or bytes. A repeated field is not read whole: its bytes don't tell one
   * element from several, so it is changed an element at a time.
   */
  override fun decode(bytes: ByteArray): RcDataNode? =
    if (fields.size > 1) null else decodeElement(bytes)

  /** A message, a string or bytes: what [encode] gives of a number says no more than its field. */
  override fun decodeElement(bytes: ByteArray): RcDataNode? {
    if (fields.any { it.wireType != BYTES }) return null
    return RcProtoValues(step, listOf(RcProtoField(step.number, BYTES, bytes = bytes)))
  }

  override fun withElements(elements: List<RcDataNode>): RcDataNode =
    RcProtoValues(step, elements.flatMap { (it as RcProtoValues).fields })
}

private fun readProtoFields(bytes: ByteArray): List<RcProtoField> {
  var at = 0
  fun need(count: Int) {
    if (count < 0 || count > bytes.size - at) throw RcDataException("Truncated protobuf at $at")
  }
  fun varint(): Long {
    var value = 0L
    var shift = 0
    while (shift < 70) {
      need(1)
      val byte = bytes[at++].toInt()
      value = value or ((byte and 0x7f).toLong() shl shift)
      if (byte >= 0) return value
      shift += 7
    }
    throw RcDataException("Protobuf varint too long at $at")
  }
  fun bits(count: Int): Long {
    need(count)
    var value = 0L
    for (i in 0 until count) value = value or ((bytes[at + i].toLong() and 0xff) shl (8 * i))
    at += count
    return value
  }
  return buildList {
    while (at < bytes.size) {
      val tag = varint()
      val number = (tag ushr 3).toInt()
      if (tag !in 8..0xffffffffL) throw RcDataException("Invalid protobuf field at $at")
      add(
        when (val wireType = (tag and 7).toInt()) {
          VARINT -> RcProtoField(number, wireType, varint())
          BITS64 -> RcProtoField(number, wireType, bits(8))
          BITS32 -> RcProtoField(number, wireType, bits(4))
          BYTES -> {
            val size = varint()
            if (size !in 0..Int.MAX_VALUE) throw RcDataException("Truncated protobuf at $at")
            need(size.toInt())
            at += size.toInt()
            RcProtoField(number, wireType, bytes = bytes.copyOfRange(at - size.toInt(), at))
          }
          else -> throw RcDataException("Unsupported protobuf wire type $wireType at $at")
        },
      )
    }
  }
}

private fun writeProtoFields(fields: List<RcProtoField>): ByteArray {
  val chunks = ArrayList<ByteArray>()
  fun varint(value: Long) {
    val out = ByteArray(10)
    var rest = value
    var size = 0
    do {
      val more = rest ushr 7 != 0L
      out[size++] = ((rest and 0x7f) or (if (more) 0x80 else 0)).toByte()
      rest = rest ushr 7
    } while (more)
    chunks += out.copyOf(size)
  }
  fun bits(value: Long, count: Int) {
    chunks += ByteArray(count) { (value ushr (8 * it)).toByte() }
  }
  fields.forEach { field ->
    varint((field.number.toLong() shl 3) or field.wireType.toLong())
    when (field.wireType) {
      VARINT -> varint(field.bits)
      BITS64 -> bits(field.bits, 8)
      BITS32 -> bits(field.bits, 4)
      else -> {
        varint(field.bytes.size.toLong())
        chunks += field.bytes
      }
    }
  }
  val out = ByteArray(chunks.sumOf { it.size })
  var at = 0
  chunks.forEach {
    it.copyInto(out, at)
    at += it.size
  }
  return out
}
