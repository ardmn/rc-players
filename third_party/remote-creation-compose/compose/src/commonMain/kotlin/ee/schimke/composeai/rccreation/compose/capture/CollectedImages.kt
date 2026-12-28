package ee.schimke.composeai.rccreation.compose.capture

/** Which images may be collected, and which of them have been. */
internal expect class CollectedImages() {
    /** A key that lets [image] be collected only if its `hashCode` is its identity hash. */
    fun keyOf(image: Any): ImageKey

    /** Removes the entries of the images that have been collected. */
    fun removeFrom(entries: MutableMap<ImageKey, *>)
}
