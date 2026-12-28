package ee.schimke.composeai.rccreation.compose.capture

/**
 * [platform], asked once for each image: a live session re-renders on every edit, and a PNG encode
 * costs far more than the rest of a render.
 */
internal class EncodeOncePlatform(private val platform: RemoteCapturePlatform) :
    RemoteCapturePlatform by platform {
    // An image's class decides its map, so no image is in both. Each map is made for its first
    // image: an empty one takes memory too.
    private var byReference: MutableMap<Any, RemotePngImage>? = null
    private var byValue: MutableMap<Any, RemotePngImage>? = null

    override fun encodePng(image: Any): RemotePngImage? {
        val known = byReference?.get(image) ?: byValue?.get(image)
        if (known != null) return known.takeIf { it !== NOT_ENCODED }
        // Copied: the encoder may write its next image into the same array.
        val png =
            platform.encodePng(image)?.let {
                RemotePngImage(bytes = it.bytes.copyOf(), width = it.width, height = it.height)
            }
        entriesFor(image)[image] = png ?: NOT_ENCODED
        return png
    }

    /** Drops the PNGs of the images that have been collected. */
    fun forgetCollected() {
        // A weak map drops them when it is read; a render without pictures reads it only here.
        byReference?.size
    }

    private fun entriesFor(image: Any): MutableMap<Any, RemotePngImage> =
        if (isComparedByReference(image)) {
            byReference
                ?: imagesHeldWeakly<RemotePngImage>(FIRST_CAPACITY).also { byReference = it }
        } else {
            byValue ?: HashMap<Any, RemotePngImage>(FIRST_CAPACITY).also { byValue = it }
        }
}

/** Most sessions show a few pictures; the default table has places for 16. */
private const val FIRST_CAPACITY = 4

/** Kept for an image without a PNG, so that the encoder is not asked for it again. */
private val NOT_ENCODED = RemotePngImage(bytes = ByteArray(0), width = 0, height = 0)
