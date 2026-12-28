package ee.schimke.composeai.rccreation.compose.capture

/** Which images can be held weakly, and the map for them. */
internal interface ImagesHeldWeakly {
    /**
     * Whether only [image] itself is equal to it, so that its entry may go when it is collected.
     */
    fun canHold(image: Any): Boolean

    /** A map which drops the entry of a collected image. */
    fun <V> newMap(firstCapacity: Int): MutableMap<Any, V>
}

/** Null where the platform cannot tell how a class compares: every image is kept there. */
internal expect val imagesHeldWeakly: ImagesHeldWeakly?
