package ee.schimke.composeai.rcplayer.runtime

import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * A float write is not a read ([RcPlayerState.valueReadObserver]): as in Compose's snapshot
 * observers, a scope that only writes a value (a draw pass writing its loop index) must not
 * subscribe to it, or its own next write invalidates it again.
 */
class RcFloatWriteObservationTest {
  private val state = RcPlayerState(RcDocument(RcHeader(RcVersion(1, 0, 0)), emptyList()))
  private val reads = mutableListOf<Int>()

  @Test
  fun writingAFloatReportsNoRead() {
    state.valueReadObserver = reads::add

    state.setFloat(WRITTEN_ID, 1f)
    state.setFloat(WRITTEN_ID, 2f)

    assertTrue(WRITTEN_ID !in reads, "a write reported a read: $reads")
  }

  /** AndroidX writes only a value `!=` the one it holds (RemoteComposeState.java:300). */
  @Test
  fun aZeroOverAZeroKeepsItsSign() {
    state.setFloat(WRITTEN_ID, 0f)

    state.setFloat(WRITTEN_ID, -0f)

    assertEquals(0f.toRawBits(), state.float(WRITTEN_ID)?.toRawBits())
  }

  private companion object {
    /** Any id outside the reserved system range. */
    const val WRITTEN_ID = 42
  }
}
