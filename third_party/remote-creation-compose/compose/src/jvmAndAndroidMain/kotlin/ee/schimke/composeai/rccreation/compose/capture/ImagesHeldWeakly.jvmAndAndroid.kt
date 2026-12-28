package ee.schimke.composeai.rccreation.compose.capture

import java.util.WeakHashMap

// `Object` requires a symmetric `equals`, so a class that inherits it is equal to nothing else.
internal fun isComparedByReference(image: Any): Boolean =
    try {
        image.javaClass.getMethod("equals", Any::class.java).declaringClass == Any::class.java
    } catch (_: LinkageError) {
        // A public method names a class that is not there; a `HashMap` still works with the image.
        false
    }

internal actual val imagesHeldWeakly: ImagesHeldWeakly? =
    object : ImagesHeldWeakly {
        override fun canHold(image: Any): Boolean = isComparedByReference(image)

        override fun <V> newMap(firstCapacity: Int): MutableMap<Any, V> = WeakHashMap(firstCapacity)
    }
