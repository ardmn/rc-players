package ee.schimke.composeai.rccreation.compose.capture

/** Whether only [image] itself is equal to it, so that its entry may go when it is collected. */
internal expect fun isComparedByReference(image: Any): Boolean

/** A map for such images, which drops the entry of a collected one; null where there is none. */
internal expect fun <V> imagesHeldWeakly(firstCapacity: Int): MutableMap<Any, V>?
