package ee.schimke.composeai.rccreation.common

/** The longest array to ask for, as in the JDK's `ArraysSupport`: some JVMs make no longer ones. */
internal const val LONGEST_ARRAY: Int = Int.MAX_VALUE - 8

/**
 * The length of the array that replaces one of [current] bytes: twice that, or [required] bytes and
 * [spare] more if they are more, and never more than [LONGEST_ARRAY].
 */
internal fun grownCapacity(current: Int, required: Long, spare: Int): Int {
  require(required <= LONGEST_ARRAY) { "A document section of $required bytes" }

  val preferred = maxOf(current * 2L, required + spare)
  return minOf(preferred, LONGEST_ARRAY.toLong()).toInt()
}

/** Growable, write-only Remote Compose protocol buffer. */
public class RemoteWireBuffer(initialCapacity: Int = 256) {
  private var bytes = ByteArray(initialCapacity)
  public var size: Int = 0
    private set

  private fun ensureCapacity(additionalBytes: Int) {
    val required = size + additionalBytes
    if (required > bytes.size) bytes = bytes.copyOf(maxOf(bytes.size * 2, required))
  }

  /**
   * LOCAL PATCH (rc-players): makes room for [byteCount] bytes that several writes bring. A new
   * array has room for an eighth of them more: with none left, the next write would double it.
   */
  internal fun reserve(byteCount: Int) {
    require(byteCount >= 0) { "Room for $byteCount bytes" }

    val required = size.toLong() + byteCount
    if (required <= bytes.size) return
    bytes = bytes.copyOf(grownCapacity(bytes.size, required, spare = byteCount / 8))
  }

  public fun writeByte(value: Int) {
    ensureCapacity(1)
    bytes[size++] = value.toByte()
  }

  public fun writeShort(value: Int) {
    ensureCapacity(2)
    bytes[size++] = (value ushr 8).toByte()
    bytes[size++] = value.toByte()
  }

  public fun writeInt(value: Int) {
    ensureCapacity(4)
    bytes[size++] = (value ushr 24).toByte()
    bytes[size++] = (value ushr 16).toByte()
    bytes[size++] = (value ushr 8).toByte()
    bytes[size++] = value.toByte()
  }

  public fun overwriteInt(offset: Int, value: Int) {
    require(offset >= 0 && offset + 4 <= size)
    bytes[offset] = (value ushr 24).toByte()
    bytes[offset + 1] = (value ushr 16).toByte()
    bytes[offset + 2] = (value ushr 8).toByte()
    bytes[offset + 3] = value.toByte()
  }

  public fun writeLong(value: Long) {
    ensureCapacity(8)
    for (shift in 56 downTo 0 step 8) bytes[size++] = (value ushr shift).toByte()
  }

  public fun writeFloat(value: Float): Unit = writeInt(value.toRawBits())

  public fun writeBytes(value: ByteArray) {
    ensureCapacity(value.size)
    value.copyInto(bytes, size)
    size += value.size
  }

  public fun writeUtf8(value: String) {
    val encoded = value.encodeToByteArray()
    writeInt(encoded.size)
    writeBytes(encoded)
  }

  public fun toByteArray(): ByteArray = bytes.copyOf(size)

  /** LOCAL PATCH (rc-players): the bytes written from [from] up to [to]. */
  public fun copyRange(from: Int, to: Int = size): ByteArray {
    require(from in 0..to && to <= size)
    return bytes.copyOfRange(from, to)
  }
}
