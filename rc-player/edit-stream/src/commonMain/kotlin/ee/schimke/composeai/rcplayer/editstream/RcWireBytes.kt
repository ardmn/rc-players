package ee.schimke.composeai.rcplayer.editstream

import ee.schimke.composeai.rcplayer.protocol.RcWireIdField

/** A copy of operation [index]'s bytes, with its id fields moved by [remap] when there is one. */
public fun RcWireIndex.operationBytes(index: Int, remap: RcIdRemap? = null): ByteArray {
  val from = start(index)
  val copy = bytes.copyOfRange(from, end(index))
  if (remap == null || remap.isIdentity) return copy
  for (f in idStarts[index] until idStarts[index + 1]) {
    val entry = idFields[f]
    val offset = entry and RcWireIndex.OFFSET_MASK
    val kind = entry ushr RcWireIndex.KIND_SHIFT
    val id = RcWireIdField.read(copy, offset, kind)
    val moved = remap.map(id)
    if (moved != id) RcWireIdField.write(copy, offset, kind, moved)
  }
  return copy
}

/**
 * Reads a changeset. Anything malformed is an [IllegalArgumentException], never an index out of
 * bounds: a Wasm build without range checks traps on that one, which no caller can catch.
 */
internal class RcByteReader(private val bytes: ByteArray, position: Int) {
  var position: Int = position
    private set

  fun u8(): Int {
    require(position < bytes.size) { "The changeset is cut short" }
    return bytes[position++].toInt() and 0xff
  }

  /** Moves past [count] literal bytes, and returns where they start. */
  fun skip(count: Int): Int {
    require(count in 0..remaining()) { "$count bytes past the changeset's end" }
    return position.also { position += count }
  }

  fun varint(): Int {
    var result = 0
    var shift = 0
    while (true) {
      require(shift < 35) { "Malformed varint" }
      val b = u8()
      result = result or ((b and 0x7f) shl shift)
      if (b and 0x80 == 0) return result
      shift += 7
    }
  }

  fun zigzag(): Int = varint().let { (it ushr 1) xor -(it and 1) }

  fun int32(): Int = (u8() shl 24) or (u8() shl 16) or (u8() shl 8) or u8()

  /** Bytes left to read: what any length read off the packet must fit in before it sizes a copy. */
  fun remaining(): Int = bytes.size - position

  fun remap(): RcIdRemap {
    val steps = varint()
    if (steps == 0) return RcIdRemap.Identity
    // Each step is two varints, so at least two bytes: a count past that is malformed, and is
    // refused before it sizes an allocation.
    require(steps in 1..remaining() / 2) {
      "A changeset names $steps remap steps in ${remaining()} bytes"
    }
    val starts = IntArray(steps)
    val deltas = IntArray(steps)
    var start = 0
    for (i in 0 until steps) {
      start += varint()
      starts[i] = start
      deltas[i] = zigzag()
    }
    return RcIdRemap(starts, deltas)
  }
}

/** The bytes a varint holding [value] takes. */
internal fun varintSize(value: Int): Int {
  var v = value ushr 7
  var n = 1
  while (v != 0) {
    v = v ushr 7
    n++
  }
  return n
}

internal class RcByteBuffer(capacity: Int) {
  var array = ByteArray(capacity.coerceAtLeast(16))
  var size = 0
    private set

  private fun ensure(extra: Int) {
    if (size + extra > array.size) array = array.copyOf(maxOf(size + extra, array.size * 2))
  }

  fun u8(value: Int) {
    ensure(1)
    array[size++] = value.toByte()
  }

  fun varint(value: Int) {
    var v = value
    while (v and 0x7f.inv() != 0) {
      u8((v and 0x7f) or 0x80)
      v = v ushr 7
    }
    u8(v)
  }

  fun zigzag(value: Int) = varint((value shl 1) xor (value shr 31))

  fun int32(value: Int) {
    u8(value ushr 24)
    u8(value ushr 16)
    u8(value ushr 8)
    u8(value)
  }

  fun bytes(source: ByteArray, from: Int, to: Int) {
    ensure(to - from)
    source.copyInto(array, size, from, to)
    size += to - from
  }

  fun clear() {
    size = 0
  }

  fun toByteArray(): ByteArray = array.copyOf(size)
}
