package ee.schimke.composeai.rccreation.compose.capture

import de.infix.testBalloon.framework.core.testSuite
import java.lang.reflect.Proxy
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNotSame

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

private class PlainImage

private class DelegatingImage(pixels: CharSequence) : CharSequence by pixels

private class HashedImage(private val hash: Int) {
    override fun hashCode(): Int = hash
}

private enum class ImageClass(
    val title: String,
    val isComparedByReference: Boolean,
    val newImage: () -> Any,
) {
    Plain("inherits equals", isComparedByReference = true, { PlainImage() }),
    Delegating(
        "delegates an interface, which passes on no equals",
        isComparedByReference = true,
        { DelegatingImage(pixels = "photo") },
    ),
    Hashed("overrides only hashCode", isComparedByReference = true, { HashedImage(hash = 1) }),
    Data("is a data class", isComparedByReference = false, { NamedImage("photo") }),
    EnumConstant(
        "is an enum, which has the equals of Enum",
        isComparedByReference = false,
        { AnnotationTarget.CLASS },
    ),
    ProxyClass(
        "is a proxy, whose handler answers equals",
        isComparedByReference = false,
        {
            Proxy.newProxyInstance(
                Runnable::class.java.classLoader,
                arrayOf(Runnable::class.java),
            ) { _, _, _ ->
                true
            }
        },
    ),
}

val ImagesHeldWeaklyTest by testSuite {
    for (type in ImageClass.entries) {
        val comparison = if (type.isComparedByReference) "by reference" else "by value"
        test("an image is compared $comparison when its class ${type.title}") {
            assertEquals(type.isComparedByReference, isComparedByReference(type.newImage()))
        }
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
