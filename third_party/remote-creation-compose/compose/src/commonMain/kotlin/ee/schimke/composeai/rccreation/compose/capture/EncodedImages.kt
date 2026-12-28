package ee.schimke.composeai.rccreation.compose.capture

/**
 * The PNG of each image, encoded once and kept while the image exists; of equal ones, one is held.
 */
internal class EncodedImages {
    private val entries = HashMap<ImageKey, EncodedImage>()
    private val probe = ProbeKey()

    /** Gone once garbage has been collected, which is when an image may be gone too. */
    private var sentinel = WeakReference(Any())

    /** What [encoder] answered for [image]; it is asked only for an image not held here. */
    fun getOrEncode(image: Any, encoder: RemoteCapturePlatform): RemotePngImage? {
        probe.image = image
        val found =
            try {
                entries[probe]
            } finally {
                probe.image = null
            }
        if (found != null) {
            // Once two equal images were seen, one is held, so that no living one loses its PNG.
            if (found.reference.get() !== image) found.equalImage = image
            return found.png
        }
        // Copied: the encoder may write its next image into the same array.
        val png =
            encoder.encodePng(image)?.let {
                RemotePngImage(it.bytes.copyOf(), it.width, it.height)
            }
        val encoded = EncodedImage(image, png)
        entries[encoded] = encoded
        return png
    }

    /** Drops the PNGs of the images that have been collected. */
    fun forgetCollected() {
        if (sentinel.get() != null) return
        // Replaced before the walk, so that a collection during it is not missed.
        sentinel = WeakReference(Any())
        entries.keys.removeAll { it.image == null }
    }
}

/** An image as a map key: equal to a key of an equal image, while both images exist. */
private sealed class ImageKey {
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

/** The [png] of an image, and its own key in the map. It holds no image but [equalImage]. */
private class EncodedImage(image: Any, val png: RemotePngImage?) : ImageKey() {
    val reference = WeakReference(image)
    var equalImage: Any? = null
    override val image: Any?
        get() = equalImage ?: reference.get()

    // Kept, so that the entry is still found for removal once the image is gone.
    private val hash = image.hashCode()

    override fun hashCode(): Int = hash
}

/** The key a lookup searches with, reused so that a lookup allocates nothing. */
private class ProbeKey : ImageKey() {
    override var image: Any? = null

    override fun hashCode(): Int = image.hashCode()
}
