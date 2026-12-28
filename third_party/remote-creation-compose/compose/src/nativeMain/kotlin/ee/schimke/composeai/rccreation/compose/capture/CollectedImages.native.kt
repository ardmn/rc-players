package ee.schimke.composeai.rccreation.compose.capture

import kotlin.concurrent.atomics.AtomicBoolean
import kotlin.concurrent.atomics.ExperimentalAtomicApi
import kotlin.experimental.ExperimentalNativeApi
import kotlin.native.identityHashCode
import kotlin.native.ref.WeakReference
import kotlin.native.ref.createCleaner

@OptIn(ExperimentalNativeApi::class, ExperimentalAtomicApi::class)
internal actual class CollectedImages {
    private val garbageCollected = AtomicBoolean(true)

    actual fun keyOf(image: Any): ImageKey =
        if (image.hashCode() == image.identityHashCode()) WeakKey(image) else StrongKey(image)

    // Walked only after a collection: asking a reference for its image can keep the image.
    actual fun removeFrom(entries: MutableMap<ImageKey, *>) {
        if (!garbageCollected.exchange(false)) return
        // Held by nobody, so the next collection runs it; armed before the walk to miss none.
        createCleaner(garbageCollected) { it.store(true) }
        entries.keys.removeAll { it.image == null }
    }
}

/** The key of an image that may be collected. */
@OptIn(ExperimentalNativeApi::class)
internal class WeakKey(image: Any) : ImageKey() {
    // Kept, so that the entry is still found for removal once the image is gone.
    private val hash = image.hashCode()
    private val reference = WeakReference(image)

    override val image: Any?
        get() = reference.get()

    override fun hashCode(): Int = hash
}
