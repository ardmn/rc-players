package ee.schimke.composeai.rccreation.compose.capture

/** The PNG of each image of a session, encoded once. */
internal class EncodedImages {
    // Made for the first such image: an empty one takes memory too.
    private var byReference: MutableMap<Any, RemotePngImage>? = null
    private val byValue = HashMap<Any, RemotePngImage>()

    /** What [encoder] answered for [image]; it is asked only for an image not held here. */
    fun getOrEncode(image: Any, encoder: RemoteCapturePlatform): RemotePngImage? {
        val known = byReference?.get(image) ?: byValue[image]
        if (known != null) return known.takeIf { it !== NOT_ENCODED }
        // Copied: the encoder may write its next image into the same array.
        val png =
            encoder.encodePng(image)?.let {
                RemotePngImage(bytes = it.bytes.copyOf(), width = it.width, height = it.height)
            }
        remember(image = image, png = png ?: NOT_ENCODED)
        return png
    }

    /** Drops the PNGs of the images that have been collected. */
    fun forgetCollected() {
        // A weak map drops them when it is read; a render without pictures reads it only here.
        byReference?.size
    }

    private fun remember(image: Any, png: RemotePngImage) {
        if (isComparedByReference(image)) {
            val entries =
                byReference ?: imagesHeldWeakly<RemotePngImage>().also { byReference = it }
            entries[image] = png
        } else {
            byValue[image] = png
        }
    }
}

/** Kept for an image without a PNG, so that the encoder is not asked for it again. */
private val NOT_ENCODED = RemotePngImage(bytes = ByteArray(0), width = 0, height = 0)
