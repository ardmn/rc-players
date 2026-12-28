package ee.schimke.composeai.rccreation.compose.capture

import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNull
import kotlin.test.assertSame

private val PNG = RemotePngImage(byteArrayOf(1, 2), width = 1, height = 2)

/** An image compared by its name, so that two instances can be equal. */
private data class NamedImage(val name: String)

private class CountingEncoder(private val answer: RemotePngImage? = PNG) :
    RemoteCapturePlatform by RemoteCapturePlatform.None {
    var calls = 0
    var broken = false

    override fun encodePng(image: Any): RemotePngImage? {
        calls++
        check(!broken) { "encoder is broken" }
        return answer
    }
}

class EncodedImagesTest {
    private val images = EncodedImages()

    // Held past a test's last lookup: a collected image is asked for again.
    private val held = mutableListOf<NamedImage>()

    private fun heldImage() = NamedImage("photo").also { held += it }

    @AfterTest
    fun releaseImages() {
        held.clear()
    }

    @Test
    fun aHeldImageIsEncodedOnce() {
        val encoder = CountingEncoder()
        val image = heldImage()

        val answers = List(2) { images.getOrEncode(image, encoder) }

        assertEquals(listOf<RemotePngImage?>(PNG, PNG), answers)
        assertEquals(1, encoder.calls)
    }

    @Test
    fun anEqualImageFindsTheEntry() {
        val encoder = CountingEncoder()
        images.getOrEncode(heldImage(), encoder)

        assertEquals(PNG, images.getOrEncode(heldImage(), encoder))
        assertEquals(1, encoder.calls)
    }

    @Test
    fun bothEqualImagesAreFoundAfterTheSecondIsAskedFor() {
        val encoder = CountingEncoder()
        val first = heldImage()
        val second = heldImage()
        images.getOrEncode(first, encoder)
        images.getOrEncode(second, encoder)

        images.forgetCollected()

        assertEquals(PNG, images.getOrEncode(first, encoder))
        assertEquals(PNG, images.getOrEncode(second, encoder))
        assertEquals(1, encoder.calls)
    }

    @Test
    fun aNullAnswerIsKept() {
        val encoder = CountingEncoder(answer = null)
        val image = heldImage()

        repeat(2) { assertNull(images.getOrEncode(image, encoder)) }

        assertEquals(1, encoder.calls)
    }

    @Test
    fun anEncoderThatThrowsIsAskedAgain() {
        val encoder = CountingEncoder()
        val image = heldImage()
        encoder.broken = true
        assertFailsWith<IllegalStateException> { images.getOrEncode(image, encoder) }
        encoder.broken = false

        assertEquals(PNG, images.getOrEncode(image, encoder))
        assertEquals(2, encoder.calls)
    }

    @Test
    fun aWeakReferenceGivesItsObjectWhileItIsHeld() {
        val image = heldImage()

        assertSame(image, WeakReference(image).get())
    }
}
