package ee.schimke.composeai.rcplayer.compose

import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import ee.schimke.composeai.rcplayer.protocol.RcCanvasLayout
import ee.schimke.composeai.rcplayer.protocol.RcConditionalOperations
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcHostAction
import ee.schimke.composeai.rcplayer.protocol.RcImpulseProcess
import ee.schimke.composeai.rcplayer.protocol.RcImpulseStart
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcRunAction
import ee.schimke.composeai.rcplayer.protocol.RcValueFloatChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWakeIn
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent
import kotlin.test.Test
import kotlin.test.assertTrue

class RcRunActionRenderTest {
  // Read a document-local marker immediately after each RunAction, without using
  // a host callback as a frame counter.
  private class PaintLog : RcDrawObserver {
    val markers = mutableListOf<Float>()

    override fun onTextRun(run: RcTextRun) = Unit

    override fun onConditional(branch: RcBranch) {
      markers += branch.left
    }
  }

  private fun marker(value: Float) = RcValueFloatChangeAction(100, RcFloatWord.literal(value))

  private fun readMarker() =
    RcConditionalOperations(
      RcConditionalOperations.EQUAL,
      RcFloatWord(0x7fc00000 or 100),
      RcFloatWord.literal(0f),
    )

  @OptIn(ExperimentalTestApi::class, ExperimentalComposeUiApi::class)
  @Test
  fun impulseInitializesOnceThenProcessesOnTheNextFrame() =
    runSkikoComposeUiTest(size = Size(20f, 20f), density = Density(1f)) {
      mainClock.autoAdvance = false
      val log = PaintLog()
      val events = mutableListOf<RcPlayerEvent>()
      val end = RcNoArg(RcOpcodes.CONTAINER_END)
      val document =
        RcDocument(
          RcHeader(RcVersion(1, 0, 0), legacyWidth = 20, legacyHeight = 20, modern = false),
          listOf(
            RcRootLayout(1),
            RcLayoutContent(2),
            RcCanvasLayout(3, 30),
            RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(20f)),
            RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(20f)),
            RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
            RcImpulseStart(RcFloatWord.literal(1f), RcFloatWord.literal(0f)),
            RcRunAction,
            RcHostAction(77),
            marker(77f),
            end,
            readMarker(),
            end,
            RcImpulseProcess,
            RcRunAction,
            RcHostAction(78),
            marker(78f),
            end,
            readMarker(),
            end,
            end,
            end,
            end,
            end,
            end,
            end,
          ),
        )
      setContent {
        CompositionLocalProvider(LocalRcDrawObserver provides log) {
          RcComposePlayer(document, onEvent = events::add)
        }
      }
      mainClock.advanceTimeByFrame()
      waitForIdle()
      assertTrue(events.isEmpty())
      assertTrue(77f in log.markers)
      assertTrue(78f in log.markers)
      assertTrue(
        log.markers.indexOf(77f) < log.markers.indexOf(78f),
      )
      val processCount = log.markers.count { it == 78f }

      mainClock.advanceTimeByFrame()
      mainClock.advanceTimeByFrame()
      waitForIdle()
      assertTrue(log.markers.count { it == 78f } > processCount)
      assertTrue(log.markers.count { it == 77f } == 1)
      assertTrue(events.isEmpty())
    }

  @OptIn(ExperimentalTestApi::class, ExperimentalComposeUiApi::class)
  @Test
  fun wakeInSchedulesARepeatingComposeRepaint() =
    runSkikoComposeUiTest(size = Size(20f, 20f), density = Density(1f)) {
      mainClock.autoAdvance = false
      val log = PaintLog()
      val events = mutableListOf<RcPlayerEvent>()
      val end = RcNoArg(RcOpcodes.CONTAINER_END)
      val document =
        RcDocument(
          RcHeader(RcVersion(1, 0, 0), legacyWidth = 20, legacyHeight = 20, modern = false),
          listOf(
            RcRootLayout(1),
            RcLayoutContent(2),
            RcCanvasLayout(3, 30),
            RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(20f)),
            RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(20f)),
            RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
            RcWakeIn(RcFloatWord.literal(0f)),
            RcRunAction,
            RcHostAction(78),
            marker(78f),
            end,
            readMarker(),
            end,
            end,
            end,
            end,
            end,
          ),
        )
      setContent {
        CompositionLocalProvider(LocalRcDrawObserver provides log) {
          RcComposePlayer(document, onEvent = events::add)
        }
      }
      mainClock.advanceTimeByFrame()
      waitForIdle()
      mainClock.advanceTimeByFrame() // Apply the WakeIn discovered during the first draw.
      waitForIdle()
      val initiallyRendered = log.markers.count { it == 78f }
      assertTrue(initiallyRendered > 0)

      val beforeWake = log.markers.count { it == 78f }

      mainClock.advanceTimeByFrame()
      mainClock.advanceTimeByFrame()
      waitForIdle()
      assertTrue(log.markers.count { it == 78f } > beforeWake)
      assertTrue(events.isEmpty())
    }

  @Test
  fun composePaintingRunsLocalChangesWithoutHostCallbacks() {
    val log = PaintLog()
    val events = mutableListOf<RcPlayerEvent>()
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 20, legacyHeight = 20, modern = false),
        listOf(
          RcRootLayout(1),
          RcLayoutContent(2),
          RcCanvasLayout(3, 30),
          RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(20f)),
          RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(20f)),
          RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
          RcRunAction,
          RcHostAction(77),
          marker(77f),
          end,
          readMarker(),
          end,
          end,
          end,
          end,
          end,
        ),
      )
    val scene =
      ImageComposeScene(width = 20, height = 20, density = Density(1f)) {
        CompositionLocalProvider(LocalRcDrawObserver provides log) {
          RcComposePlayer(document, onEvent = events::add)
        }
      }
    try {
      scene.render().close()

      assertTrue(events.isEmpty())
      assertTrue(77f in log.markers)
    } finally {
      scene.close()
    }
  }
}
