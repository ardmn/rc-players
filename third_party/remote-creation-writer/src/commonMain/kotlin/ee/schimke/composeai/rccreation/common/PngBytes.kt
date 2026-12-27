package ee.schimke.composeai.rccreation.common

/**
 * A PNG file by its content. A live session looks its pictures up in every render, so the hash
 * reads a fixed number of bytes: some spread over the file, and its end, where the last checksum
 * tells similar pictures of one size apart (https://www.w3.org/TR/png-3/#5Chunk-layout).
 */
internal class PngBytes(private val bytes: ByteArray) {
  private val hash = hashOf(bytes)

  override fun equals(other: Any?): Boolean =
    other is PngBytes &&
      hash == other.hash &&
      (bytes === other.bytes || bytes.contentEquals(other.bytes))

  override fun hashCode(): Int = hash

  private companion object {
    const val SPREAD_BYTES = 64

    /** The last data chunk's checksum, 4 bytes, and the IEND chunk, 12. */
    const val END_BYTES = 16

    /** Loops, not ranges added up: those would box each of the bytes. */
    fun hashOf(bytes: ByteArray): Int {
      var hash = bytes.size
      for (index in bytes.indices step bytes.size / SPREAD_BYTES + 1) hash =
        hash * 31 + bytes[index]
      for (index in maxOf(0, bytes.size - END_BYTES) until bytes.size) hash =
        hash * 31 + bytes[index]
      return hash
    }
  }
}
