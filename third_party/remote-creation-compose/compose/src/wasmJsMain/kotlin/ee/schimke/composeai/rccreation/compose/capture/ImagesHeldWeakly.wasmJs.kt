package ee.schimke.composeai.rccreation.compose.capture

// Kotlin/Wasm cannot tell how a class compares, so every image is kept.
internal actual fun isComparedByReference(image: Any): Boolean = false

internal actual fun <V> imagesHeldWeakly(firstCapacity: Int): MutableMap<Any, V> =
    HashMap(firstCapacity)
