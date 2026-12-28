package ee.schimke.composeai.rccreation.compose.capture

import kotlin.native.runtime.GC
import kotlin.native.runtime.NativeRuntimeApi
import kotlin.test.Test
import kotlin.test.assertNull

class NativeWeakReferenceTest {
    @OptIn(NativeRuntimeApi::class)
    @Test
    fun aCollectedObjectIsGone() {
        val reference = weakRef()

        GC.collect()

        assertNull(reference.get())
    }

    // Its own function, so that no local of the test holds the object.
    private fun weakRef() = WeakReference(Any())
}
