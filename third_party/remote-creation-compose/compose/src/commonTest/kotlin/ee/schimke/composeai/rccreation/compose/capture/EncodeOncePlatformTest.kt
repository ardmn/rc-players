package ee.schimke.composeai.rccreation.compose.capture

import de.infix.testBalloon.framework.core.testSuite
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

private val PNG = RemotePngImage(byteArrayOf(1, 2), width = 1, height = 2)

/** An image compared by its name, so that two instances can be equal. */
internal data class NamedImage(val name: String)

/** An image that only itself is equal to. */
private class UniqueImage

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

/** Answers each image with a file of its own, numbered by the call. */
private class NumberingEncoder : RemoteCapturePlatform by RemoteCapturePlatform.None {
    var calls = 0

    override fun encodePng(image: Any): RemotePngImage {
        calls++
        return RemotePngImage(byteArrayOf(calls.toByte()), width = calls, height = 1)
    }
}

private enum class EncoderAnswer(val title: String, val png: RemotePngImage?) {
    File("a file", PNG),
    NoFile("no file", png = null),
}

private enum class ImageKind(val title: String, val newImage: () -> Any) {
    ByValue("compared by value", { NamedImage("photo") }),
    ByReference("compared by reference", { UniqueImage() }),
}

/** More than the first table of either map holds, so that both have grown. */
private const val IMAGES_OF_EACH_KIND = 20

val EncodeOncePlatformTest by testSuite {
    for (kind in ImageKind.entries) {
        for (answer in EncoderAnswer.entries) {
            test("a held image ${kind.title} is encoded once when it has ${answer.title}") {
                val encoder = CountingEncoder(answer.png)
                val encodeOnce = EncodeOncePlatform(encoder)
                val image = kind.newImage()

                val answers = List(2) { encodeOnce.encodePng(image) }

                assertEquals(List(2) { answer.png }, answers)
                assertEquals(1, encoder.calls)
            }
        }

        test("an encoder that throws is asked again for an image ${kind.title}") {
            val encoder = CountingEncoder()
            val encodeOnce = EncodeOncePlatform(encoder)
            val image = kind.newImage()
            encoder.broken = true
            assertFailsWith<IllegalStateException> { encodeOnce.encodePng(image) }
            encoder.broken = false

            assertEquals(PNG, encodeOnce.encodePng(image))
            assertEquals(2, encoder.calls)
        }
    }

    for (answer in EncoderAnswer.entries) {
        test("an equal image is given ${answer.title} of the first at once") {
            val encoder = CountingEncoder(answer.png)
            val encodeOnce = EncodeOncePlatform(encoder)
            encodeOnce.encodePng(NamedImage("photo"))

            assertEquals(answer.png, encodeOnce.encodePng(NamedImage("photo")))
            assertEquals(1, encoder.calls)
        }

        test("both of two equal images find ${answer.title} after the first was encoded") {
            val encoder = CountingEncoder(answer.png)
            val encodeOnce = EncodeOncePlatform(encoder)
            val first = NamedImage("photo")
            val second = NamedImage("photo")
            encodeOnce.encodePng(first)
            encodeOnce.encodePng(second)

            encodeOnce.forgetCollected()

            assertEquals(answer.png, encodeOnce.encodePng(first))
            assertEquals(answer.png, encodeOnce.encodePng(second))
            assertEquals(1, encoder.calls)
        }
    }

    test("many images of both kinds each keep their own file") {
        val encoder = NumberingEncoder()
        val encodeOnce = EncodeOncePlatform(encoder)
        val images =
            List(IMAGES_OF_EACH_KIND) { listOf(NamedImage("photo $it"), UniqueImage()) }.flatten()

        val files = images.map { encodeOnce.encodePng(it) }
        encodeOnce.forgetCollected()

        assertEquals(images.size, files.toSet().size, "different files")
        assertEquals(files, images.map { encodeOnce.encodePng(it) })
        assertEquals(images.size, encoder.calls)
    }
}
