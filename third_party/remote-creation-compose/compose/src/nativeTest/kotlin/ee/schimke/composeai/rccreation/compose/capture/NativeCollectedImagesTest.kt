package ee.schimke.composeai.rccreation.compose.capture

import de.infix.testBalloon.framework.core.testSuite
import kotlin.native.runtime.GC
import kotlin.native.runtime.NativeRuntimeApi
import kotlin.test.assertEquals
import kotlin.time.Duration.Companion.seconds
import kotlin.time.TimeSource

/** Far longer than a collection and its cleaner take, so only a kept entry reaches it. */
private val COLLECTION_DEADLINE = 10.seconds

private class PlainImage

private data class ValueImage(val name: String)

@OptIn(NativeRuntimeApi::class)
val NativeCollectedImagesTest by testSuite {
    test("a collected image's entry goes and one equal by value stays") {
        val collected = CollectedImages()
        val entries = HashMap<ImageKey, Unit>()
        val app = mutableListOf<Any>()
        addImages(app, collected, entries)
        // The first walk, so that only the cleaner can ask for the next one.
        collected.removeFrom(entries)

        app.clear()
        val start = TimeSource.Monotonic.markNow()
        while (entries.size > 1) {
            check(start.elapsedNow() < COLLECTION_DEADLINE) { "The entry is still there" }
            GC.collect()
            collected.removeFrom(entries)
        }

        assertEquals(listOf<Any?>(ValueImage("photo")), entries.keys.map { it.image })
    }
}

// Its own function, so that no local of the test holds an image.
private fun addImages(
    app: MutableList<Any>,
    collected: CollectedImages,
    entries: MutableMap<ImageKey, Unit>,
) {
    app += PlainImage()
    app += ValueImage("photo")
    app.forEach { entries[collected.keyOf(it)] = Unit }
}
