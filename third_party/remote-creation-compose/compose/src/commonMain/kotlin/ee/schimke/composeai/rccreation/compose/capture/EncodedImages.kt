package ee.schimke.composeai.rccreation.compose.capture

/** The PNG of each image, encoded once; the PNG of a collected image is forgotten. */
internal class EncodedImages {
    private val entries = HashMap<ImageKey, RemotePngImage?>()
    private val collected = CollectedImages()
    private val probe = ProbeKey()

    /** What [encoder] answered for [image]; it is asked only for an image not held here. */
    fun getOrEncode(image: Any, encoder: RemoteCapturePlatform): RemotePngImage? {
        probe.image = image
        try {
            val png = entries[probe]
            // A kept null is an answer too.
            if (png != null || probe in entries) return png
        } finally {
            probe.image = null
        }
        // Copied: the encoder may write its next image into the same array.
        val png =
            encoder.encodePng(image)?.let {
                RemotePngImage(it.bytes.copyOf(), it.width, it.height)
            }
        entries[collected.keyOf(image)] = png
        return png
    }

    /** Drops the PNGs of the images that have been collected. */
    fun forgetCollected() = collected.removeFrom(entries)
}

/** The key a lookup searches with, reused so that a lookup allocates nothing. */
private class ProbeKey : ImageKey() {
    private var hash = 0

    // Hashed here, once, as the map may ask for the hash twice.
    override var image: Any? = null
        set(value) {
            field = value
            if (value != null) hash = value.hashCode()
        }

    override fun hashCode(): Int = hash
}
