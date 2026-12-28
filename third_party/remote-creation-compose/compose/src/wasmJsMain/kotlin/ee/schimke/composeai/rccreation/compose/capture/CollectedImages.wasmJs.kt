package ee.schimke.composeai.rccreation.compose.capture

// Kotlin/Wasm has no public identity hash, so no image is known to be compared by reference.
internal actual class CollectedImages {
    actual fun keyOf(image: Any): ImageKey = StrongKey(image)

    actual fun removeFrom(entries: MutableMap<ImageKey, *>) {}
}
