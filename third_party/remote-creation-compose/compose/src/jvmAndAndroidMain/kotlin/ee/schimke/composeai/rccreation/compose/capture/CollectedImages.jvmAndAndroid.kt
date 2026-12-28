package ee.schimke.composeai.rccreation.compose.capture

import java.lang.ref.ReferenceQueue
import java.lang.ref.WeakReference

internal actual class CollectedImages {
    private val queue = ReferenceQueue<Any>()

    actual fun keyOf(image: Any): ImageKey =
        if (image.hashCode() == System.identityHashCode(image)) {
            WeakKey(image = image, queue = queue)
        } else {
            StrongKey(image)
        }

    // Polled, not asked: asking a reference for its image can keep the image through a collection.
    actual fun removeFrom(entries: MutableMap<ImageKey, *>) {
        while (true) {
            val reference = queue.poll() ?: return
            entries.remove((reference as KeyReference).key)
        }
    }
}

/** The key of an image that may be collected; its [reference] then enters the queue. */
internal class WeakKey(image: Any, queue: ReferenceQueue<Any>) : ImageKey() {
    // Kept, so that the entry is still found for removal once the image is gone.
    private val hash = image.hashCode()
    val reference = KeyReference(key = this, image = image, queue = queue)

    override val image: Any?
        get() = reference.get()

    override fun hashCode(): Int = hash
}

/** A weak reference to an image that knows the [key] of its entry. */
internal class KeyReference(val key: ImageKey, image: Any, queue: ReferenceQueue<Any>) :
    WeakReference<Any>(image, queue)
