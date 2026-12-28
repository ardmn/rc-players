package ee.schimke.composeai.rccreation.compose.capture

import de.infix.testBalloon.framework.core.testSuite
import java.lang.ref.Reference
import kotlin.test.assertEquals
import kotlin.test.assertIs

private interface Picture

private class PlainPicture : Picture

private class DelegatingPicture(picture: Picture) : Picture by picture

private data class WrappingPicture(val picture: Picture)

private data class NamedPicture(val name: String)

val CollectedImagesTest by testSuite {
    test("an enqueued reference removes its entry and no other") {
        val collected = CollectedImages()
        val images = List(3) { PlainPicture() }
        val keys = images.map(collected::keyOf)
        val entries = keys.associateWithTo(HashMap()) {}

        assertIs<WeakKey>(keys.first()).reference.enqueue()
        collected.removeFrom(entries)

        assertEquals(keys.drop(1).toSet(), entries.keys)
        Reference.reachabilityFence(images)
    }

    // A collector clears a reference before it enqueues it: only a walk would see this one.
    test("a cleared reference that is not enqueued removes nothing") {
        val collected = CollectedImages()
        val image = PlainPicture()
        val key = assertIs<WeakKey>(collected.keyOf(image))
        val entries = hashMapOf<ImageKey, Unit>(key to Unit)

        key.reference.clear()
        collected.removeFrom(entries)

        assertEquals(setOf<ImageKey>(key), entries.keys)
    }

    test("an image equal by value has a strong key") {
        assertIs<StrongKey>(CollectedImages().keyOf(NamedPicture("photo")))
    }

    test("an image that delegates to another has a weak key") {
        assertIs<WeakKey>(CollectedImages().keyOf(DelegatingPicture(PlainPicture())))
    }

    test("a data class around an image has a strong key") {
        assertIs<StrongKey>(CollectedImages().keyOf(WrappingPicture(PlainPicture())))
    }
}
