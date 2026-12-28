package ee.schimke.composeai.rccreation.compose.capture

import java.util.WeakHashMap

// `Object` requires a symmetric `equals`, so a class that inherits it is equal to nothing else.
internal actual fun isComparedByReference(image: Any): Boolean =
    try {
        image.javaClass.getMethod("equals", Any::class.java).declaringClass == Any::class.java
    } catch (_: LinkageError) {
        // A public method names a class that is not there; a `HashMap` still works with the image.
        false
    }

/** Most sessions show a few pictures, and a `WeakHashMap` makes its whole table at once. */
private const val FIRST_CAPACITY = 4

internal actual fun <V> imagesHeldWeakly(): MutableMap<Any, V> = WeakHashMap(FIRST_CAPACITY)
