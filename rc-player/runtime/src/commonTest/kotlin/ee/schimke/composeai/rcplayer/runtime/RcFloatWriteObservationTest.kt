package ee.schimke.composeai.rcplayer.runtime

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcComponentValue
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/**
 * A float write is not a read ([RcPlayerState.valueReadObserver]): as in Compose's snapshot
 * observers, a scope that only writes a value (a draw pass writing its loop index) must not
 * subscribe to it, or its own next write invalidates it again.
 */
val RcFloatWriteObservationTest by testSuite {
  testFixture {
    object {
      val state = RcPlayerState(RcDocument(RcHeader(RcVersion(1, 0, 0)), emptyList()))

      val reads = mutableListOf<Int>()
    }
  } asContextForEach
    {
      test("writing a float reports no read") {
        state.valueReadObserver = reads::add

        state.setFloat(WRITTEN_ID, 1f)
        state.setFloat(WRITTEN_ID, 2f)

        assertTrue(WRITTEN_ID !in reads, "a write reported a read: $reads")
      }

      /** AndroidX writes only a value `!=` the one it holds (RemoteComposeState.java:300). */
      test("a zero over a zero keeps its sign") {
        state.setFloat(WRITTEN_ID, 0f)

        state.setFloat(WRITTEN_ID, -0f)

        assertEquals(0f.toRawBits(), state.float(WRITTEN_ID)?.toRawBits())
      }

      /** The same `!=` rule: a -0 position over the seeded 0 is no change to publish. */
      test("a negative zero position over a zero is no change") {
        val positioned =
          RcPlayerState(
            RcDocument(
              RcHeader(RcVersion(1, 0, 0)),
              listOf(
                RcComponentValue(
                  RcComponentValue.LOCAL_X,
                  componentId = COMPONENT_ID,
                  valueId = WRITTEN_ID,
                ),
              ),
            ),
          )

        val changed =
          positioned.publishComponentGeometry(
            COMPONENT_ID,
            RcComponentGeometry(
              width = 0f,
              height = 0f,
              localX = -0f,
              localY = 0f,
              rootX = 0f,
              rootY = 0f,
            ),
          )

        assertFalse(changed)
      }
    }
}

/** The component whose position the document reads. */
private const val COMPONENT_ID = 7

/** Any id outside the reserved system range. */
private const val WRITTEN_ID = 42
