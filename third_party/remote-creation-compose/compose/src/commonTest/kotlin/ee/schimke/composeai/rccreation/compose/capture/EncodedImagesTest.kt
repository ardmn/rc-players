package ee.schimke.composeai.rccreation.compose.capture

import de.infix.testBalloon.framework.core.testSuite
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNull

private val PNG = RemotePngImage(byteArrayOf(1, 2), width = 1, height = 2)

/** An image compared by its name, so that two instances can be equal. */
internal data class NamedImage(val name: String)

internal class CountingEncoder(private val answer: RemotePngImage? = PNG) :
    RemoteCapturePlatform by RemoteCapturePlatform.None {
    var calls = 0
    var broken = false

    override fun encodePng(image: Any): RemotePngImage? {
        calls++
        check(!broken) { "encoder is broken" }
        return answer
    }
}

val EncodedImagesTest by testSuite {
    test("a held image is encoded once") {
        val images = EncodedImages()
        val encoder = CountingEncoder()
        val image = NamedImage("photo")

        val answers = List(2) { images.getOrEncode(image, encoder) }

        assertEquals(listOf<RemotePngImage?>(PNG, PNG), answers)
        assertEquals(1, encoder.calls)
    }

    test("an equal image finds the entry") {
        val images = EncodedImages()
        val encoder = CountingEncoder()
        images.getOrEncode(NamedImage("photo"), encoder)

        assertEquals(PNG, images.getOrEncode(NamedImage("photo"), encoder))
        assertEquals(1, encoder.calls)
    }

    test("both equal images are found after the second is asked for") {
        val images = EncodedImages()
        val encoder = CountingEncoder()
        val first = NamedImage("photo")
        val second = NamedImage("photo")
        images.getOrEncode(first, encoder)
        images.getOrEncode(second, encoder)

        images.forgetCollected()

        assertEquals(PNG, images.getOrEncode(first, encoder))
        assertEquals(PNG, images.getOrEncode(second, encoder))
        assertEquals(1, encoder.calls)
    }

    test("a null answer is kept") {
        val images = EncodedImages()
        val encoder = CountingEncoder(answer = null)
        val image = NamedImage("photo")

        repeat(2) { assertNull(images.getOrEncode(image, encoder)) }

        assertEquals(1, encoder.calls)
    }

    test("an encoder that throws is asked again") {
        val images = EncodedImages()
        val encoder = CountingEncoder()
        val image = NamedImage("photo")
        encoder.broken = true
        assertFailsWith<IllegalStateException> { images.getOrEncode(image, encoder) }
        encoder.broken = false

        assertEquals(PNG, images.getOrEncode(image, encoder))
        assertEquals(2, encoder.calls)
    }
}
