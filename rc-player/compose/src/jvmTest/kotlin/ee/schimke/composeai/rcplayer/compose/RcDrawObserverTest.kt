package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.Density
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDrawTextAnchored
import ee.schimke.composeai.rcplayer.protocol.RcDrawTextOnPath
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcIntegerConstant
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPathCommands
import ee.schimke.composeai.rcplayer.protocol.RcPathData
import ee.schimke.composeai.rcplayer.protocol.RcRunAction
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextFromFloat
import ee.schimke.composeai.rcplayer.protocol.RcValueIntegerChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import kotlin.test.Test
import kotlin.test.assertEquals

class RcDrawObserverTest {
  @Test
  fun anAnchoredRunIsReportedWithItsOrigin() {
    // The baseline origin a `DrawTextAnchored` resolves to leaves nothing behind once painted;
    // the observer is how an inspector learns it. Anchored left (pan -1) on its baseline, the
    // origin
    // is the anchor itself.
    val runs = mutableListOf<RcTextRun>()
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 60, legacyHeight = 30, modern = false),
        listOf(
          RcTextData(10, "Hi"),
          RcDrawTextAnchored(
            10,
            RcFloatWord.literal(12f),
            RcFloatWord.literal(20f),
            RcFloatWord.literal(-1f),
            RcFloatWord.literal(0f),
            RcDrawTextAnchored.BASELINE_RELATIVE,
          ),
        ),
      )
    val scene =
      ImageComposeScene(width = 60, height = 30, density = Density(1f)) {
        CompositionLocalProvider(LocalRcDrawObserver provides RcDrawObserver { runs += it }) {
          RcComposePlayer(document, Modifier.fillMaxSize())
        }
      }
    try {
      scene.render()
    } finally {
      scene.close()
    }

    val run = runs.last()
    assertEquals("Hi", run.text)
    assertEquals(2, run.glyphCount)
    assertEquals(20f, run.originY, 0.01f)
  }

  @Test
  fun pathTextThatRunsOffItsPathStillReportsTheGlyphsItDrew() {
    // A 30 px path cannot hold the whole string. The glyphs that fit are drawn, and the observer
    // must hear about them even though the walk stops early.
    val runs = mutableListOf<RcTextRun>()
    val command = { it: Int -> RcFloatWord(0x7fc00000 or it) }
    val pad = RcFloatWord.literal(0f)
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 60, legacyHeight = 30, modern = false),
        listOf(
          RcTextData(10, "Hello world, this is long"),
          RcPathData(
            20,
            listOf(
              command(RcPathCommands.MOVE),
              RcFloatWord.literal(0f),
              RcFloatWord.literal(20f),
              command(RcPathCommands.LINE),
              pad,
              pad,
              RcFloatWord.literal(30f),
              RcFloatWord.literal(20f),
              command(RcPathCommands.DONE),
            ),
          ),
          RcDrawTextOnPath(10, 20, RcFloatWord.literal(0f), RcFloatWord.literal(0f)),
        ),
      )
    val scene =
      ImageComposeScene(width = 60, height = 30, density = Density(1f)) {
        CompositionLocalProvider(LocalRcDrawObserver provides RcDrawObserver { runs += it }) {
          RcComposePlayer(document, Modifier.fillMaxSize())
        }
      }
    try {
      scene.render()
    } finally {
      scene.close()
    }

    val run = runs.last()
    check(run.glyphCount in 1 until 25) { "expected a partial run, got ${run.glyphCount} glyphs" }
    assertEquals(run.glyphCount, run.glyphs.size)
  }

  @Test
  fun aRunActionOnAnotherValueLeavesWhatAnAccumulatorDraws() {
    // Codex r10 P2 2: the unrelated action changes nothing drawn.
    val drawnWithoutAction = drawnTexts(accumulatorDocument(runAction = emptyList()))
    val drawnWithAction =
      drawnTexts(
        accumulatorDocument(
          runAction =
            listOf(
              RcRunAction,
              RcValueIntegerChangeAction(UNRELATED_ID, UNRELATED_VALUE),
              RcNoArg(RcOpcodes.CONTAINER_END),
            ),
        ),
      )

    assertEquals(listOf(FIRST_FRAME_COUNT), drawnWithoutAction)
    assertEquals(drawnWithoutAction, drawnWithAction)
  }

  /** `x = 3`, then `x = x + 1`, [runAction], and x drawn formatted, all flat. */
  private fun accumulatorDocument(runAction: List<RcOperation>): RcDocument {
    val count = RcFloatWord(NAN_REFERENCE or COUNT_ID)
    return RcDocument(
      RcHeader(RcVersion(1, 0, 0), legacyWidth = 100, legacyHeight = 100, modern = false),
      listOf(
        RcFloatConstant(COUNT_ID, RcFloatWord.literal(3f)),
        RcIntegerConstant(UNRELATED_ID, 0),
        RcFloatExpression(COUNT_ID, listOf(count, RcFloatWord.literal(1f), RcFloatWord(ADD)), null),
      ) +
        runAction +
        listOf(
          RcTextFromFloat(COUNT_TEXT_ID, count, digitsBefore = 255, digitsAfter = 0, flags = 517),
          RcDrawTextAnchored(
            COUNT_TEXT_ID,
            RcFloatWord.literal(TEXT_ANCHOR),
            RcFloatWord.literal(TEXT_ANCHOR),
            RcFloatWord.literal(0f),
            RcFloatWord.literal(0f),
            0,
          ),
        ),
    )
  }

  private fun drawnTexts(document: RcDocument): List<String> {
    val runs = mutableListOf<String>()
    val scene =
      ImageComposeScene(width = 100, height = 100, density = Density(1f)) {
        CompositionLocalProvider(LocalRcDrawObserver provides RcDrawObserver { runs += it.text }) {
          RcComposePlayer(document, Modifier.fillMaxSize())
        }
      }
    try {
      scene.render()
    } finally {
      scene.close()
    }
    return runs
  }
}

private const val COUNT_ID = 61
private const val COUNT_TEXT_ID = 72
private const val UNRELATED_ID = 82
private const val UNRELATED_VALUE = 7

/** `3 + 1`, main's first frame; AndroidX draws 6, tracked as a separate task. */
private const val FIRST_FRAME_COUNT = "4"

/** Where the count is drawn: anywhere inside the 100 px scene. */
private const val TEXT_ANCHOR = 25f

/** A NaN-boxed id reference. */
private const val NAN_REFERENCE = 0x7fc00000

/** AndroidX AnimatedFloatExpression ADD. */
private const val ADD = 0xffb10001.toInt()
