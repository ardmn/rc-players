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

val EncodeOncePlatformTest by testSuite {
    test("a held image is encoded once") {
        val encoder = CountingEncoder()
        val encodeOnce = EncodeOncePlatform(encoder)
        val image = NamedImage("photo")

        val answers = List(2) { encodeOnce.encodePng(image) }

        assertEquals(listOf<RemotePngImage?>(PNG, PNG), answers)
        assertEquals(1, encoder.calls)
    }

    test("an equal image finds the entry") {
        val encoder = CountingEncoder()
        val encodeOnce = EncodeOncePlatform(encoder)
        encodeOnce.encodePng(NamedImage("photo"))

        assertEquals(PNG, encodeOnce.encodePng(NamedImage("photo")))
        assertEquals(1, encoder.calls)
    }

    test("both equal images are found after the second is asked for") {
        val encoder = CountingEncoder()
        val encodeOnce = EncodeOncePlatform(encoder)
        val first = NamedImage("photo")
        val second = NamedImage("photo")
        encodeOnce.encodePng(first)
        encodeOnce.encodePng(second)

        encodeOnce.forgetCollected()

        assertEquals(PNG, encodeOnce.encodePng(first))
        assertEquals(PNG, encodeOnce.encodePng(second))
        assertEquals(1, encoder.calls)
    }

    test("a null answer is kept") {
        val encoder = CountingEncoder(answer = null)
        val encodeOnce = EncodeOncePlatform(encoder)
        val image = NamedImage("photo")

        repeat(2) { assertNull(encodeOnce.encodePng(image)) }

        assertEquals(1, encoder.calls)
    }

    test("an encoder that throws is asked again") {
        val encoder = CountingEncoder()
        val encodeOnce = EncodeOncePlatform(encoder)
        val image = NamedImage("photo")
        encoder.broken = true
        assertFailsWith<IllegalStateException> { encodeOnce.encodePng(image) }
        encoder.broken = false

        assertEquals(PNG, encodeOnce.encodePng(image))
        assertEquals(2, encoder.calls)
    }
}
