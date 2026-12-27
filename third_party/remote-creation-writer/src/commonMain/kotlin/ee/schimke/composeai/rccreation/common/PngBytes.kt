package ee.schimke.composeai.rccreation.common

/**
 * A PNG file that a document finds again by its content. It hashes the file once, when it is made,
 * so keep one for a picture that is written often. [bytes] is not copied: use a new array for
 * another picture.
 */
public class PngBytes(public val bytes: ByteArray) {
  // Of the first content: it tells pictures apart that a caller wrote from one array in turn.
  private val hash = bytes.contentHashCode()

  override fun equals(other: Any?): Boolean =
    other is PngBytes && hash == other.hash && bytes.contentEquals(other.bytes)

  override fun hashCode(): Int = hash
}
