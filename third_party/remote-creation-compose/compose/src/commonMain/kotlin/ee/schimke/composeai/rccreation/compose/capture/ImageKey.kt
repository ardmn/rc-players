package ee.schimke.composeai.rccreation.compose.capture

/** An image as a map key: equal to a key of an equal image, while both images exist. */
internal abstract class ImageKey {
    abstract val image: Any?

    abstract override fun hashCode(): Int

    final override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is ImageKey) return false
        val mine = image ?: return false
        val theirs = other.image ?: return false
        return mine === theirs || mine == theirs
    }
}

/** The key of an image that stays as long as the map does. */
internal class StrongKey(override val image: Any) : ImageKey() {
    private val hash = image.hashCode()

    override fun hashCode(): Int = hash
}
