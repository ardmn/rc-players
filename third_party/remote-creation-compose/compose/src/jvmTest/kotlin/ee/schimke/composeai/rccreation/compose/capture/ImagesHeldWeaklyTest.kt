package ee.schimke.composeai.rccreation.compose.capture

import de.infix.testBalloon.framework.core.testSuite
import java.lang.reflect.Proxy
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNotSame
import kotlin.test.assertTrue

internal class MissingAtRunTime

internal class ImageNamingMissingType {
    fun drawOn(target: MissingAtRunTime) = Unit
}

/** An [ImageNamingMissingType] loaded where the class its method takes is not there. */
private fun imageWithoutItsMethodsType(): Any {
    val type = ImageNamingMissingType::class.java
    val loader =
        object : ClassLoader(type.classLoader) {
            override fun loadClass(name: String, resolve: Boolean): Class<*> {
                if (name == MissingAtRunTime::class.java.name) throw ClassNotFoundException(name)
                if (name != type.name) return super.loadClass(name, resolve)
                val path = name.replace(oldChar = '.', newChar = '/') + ".class"
                val bytes = requireNotNull(parent.getResourceAsStream(path)).use { it.readBytes() }
                return findLoadedClass(name) ?: defineClass(name, bytes, 0, bytes.size)
            }
        }
    return loader.loadClass(type.name).getDeclaredConstructor().newInstance()
}

val ImagesHeldWeaklyTest by testSuite {
    test("an image that inherits equals is compared by reference") {
        class PlainImage

        assertTrue(isComparedByReference(PlainImage()))
    }

    test("delegating an interface passes on no equals") {
        class DelegatingImage(pixels: CharSequence) : CharSequence by pixels

        assertTrue(isComparedByReference(DelegatingImage(pixels = "photo")))
    }

    test("a hashCode of its own leaves an image compared by reference") {
        class HashedImage(private val hash: Int) {
            override fun hashCode(): Int = hash
        }

        assertTrue(isComparedByReference(HashedImage(hash = 1)))
    }

    test("a data class is compared by value") {
        assertFalse(isComparedByReference(NamedImage("photo")))
    }

    test("an enum constant is compared by the equals of Enum") {
        assertFalse(isComparedByReference(AnnotationTarget.CLASS))
    }

    test("a proxy is compared by what its handler answers") {
        val image =
            Proxy.newProxyInstance(
                Runnable::class.java.classLoader,
                arrayOf(Runnable::class.java),
            ) { _, _, _ ->
                true
            }

        assertFalse(isComparedByReference(image))
    }

    test("an identity hash handed to a copy does not make the original compared by reference") {
        class CopiedImage(copiedHash: Int? = null) {
            val comparedHash = copiedHash ?: System.identityHashCode(this)

            override fun equals(other: Any?): Boolean =
                other is CopiedImage && other.comparedHash == comparedHash

            override fun hashCode(): Int = comparedHash
        }
        val original = CopiedImage()
        val copy = CopiedImage(copiedHash = original.comparedHash)

        assertNotSame(original, copy)
        assertEquals(System.identityHashCode(original), original.hashCode())
        assertEquals(original, copy)
        assertFalse(isComparedByReference(original))
    }

    test("an image whose methods name a missing class is kept by value") {
        val encoder = CountingEncoder()
        val encodeOnce = EncodeOncePlatform(encoder)
        val image = imageWithoutItsMethodsType()
        assertFailsWith<NoClassDefFoundError> {
            image.javaClass.getMethod("equals", Any::class.java)
        }

        repeat(2) { encodeOnce.encodePng(image) }

        assertEquals(1, encoder.calls)
        assertFalse(isComparedByReference(image))
    }
}
