package ee.schimke.composeai.rcconformance.engine

import ee.schimke.composeai.rcconformance.corpus.parseGold
import ee.schimke.composeai.rcconformance.runner.ConformanceRunner
import ee.schimke.composeai.rcplayer.compose.RcTypefaceLoader
import ee.schimke.composeai.rcplayer.protocol.RcAnimationSpec
import ee.schimke.composeai.rcplayer.protocol.RcCanvasLayout
import ee.schimke.composeai.rcplayer.protocol.RcClickModifier
import ee.schimke.composeai.rcplayer.protocol.RcComponentValue
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcLayoutAnimation
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcRowLayout
import ee.schimke.composeai.rcplayer.protocol.RcValueFloatChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import kotlin.io.encoding.Base64
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject

class CmpAnimationClockTest {
  // A click grows the canvas linearly from 20 to 120 px over 100 ms. Its measured
  // width is observable without the corpus, fonts, screenshots or platform text metrics.
  private fun runTimeline(steps: String, checks: String) {
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 160, legacyHeight = 20, modern = false),
        listOf(
          RcFloatConstant(100, RcFloatWord.literal(20f)),
          RcComponentValue(RcComponentValue.WIDTH, 5, 101),
          RcRootLayout(1),
          RcLayoutContent(2),
          RcRowLayout(3, 30, 1, 4, RcFloatWord.literal(0f)),
          RcLayoutContent(4),
          RcCanvasLayout(5, 50),
          RcWidthModifier(RcDimensionType.EXACT, RcFloatWord(0x7fc00000 or 100)),
          RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(20f)),
          RcAnimationSpec(
            1,
            RcFloatWord.literal(100f),
            4,
            RcFloatWord.literal(100f),
            4,
            RcLayoutAnimation.FadeIn,
            RcLayoutAnimation.FadeOut,
          ),
          RcClickModifier,
          RcValueFloatChangeAction(100, RcFloatWord.literal(120f)),
          end,
          RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
          end,
          end,
          end,
          end,
          end,
          end,
        ),
      )
    val gold =
      parseGold(
        Json.parseToJsonElement(
            """
      {"format_version":2,"name":"width","category":"test","profile":"core",
       "parameters":{"width":160,"height":20},"document_base64":"${Base64.encode(RcDocumentCodec.encode(document))}",
       "timeline":[{"id":"initial","kind":"paint"},{"id":"start","kind":"click","x":4,"y":4},$steps],
       "checks":[$checks]}
    """,
          )
          .jsonObject,
      )
    val result = ConformanceRunner(CmpEngine(RcTypefaceLoader.Empty)).run(gold)
    assertEquals("PASS", result.status, result.error ?: result.diffs.toString())
  }

  @Test
  fun advancesSampleExactMillisecondsAcrossClicks() {
    runTimeline(
      """{"id":"twenty","kind":"advance_time","advance_millis":20},
         {"id":"again","kind":"click","x":4,"y":4},
         {"id":"twentyFive","kind":"advance_time","advance_millis":5},
         {"id":"end","kind":"advance_time","advance_millis":75}""",
      """{"at":"twenty","probe":"float","target":101,"expect":40},
         {"at":"again","probe":"float","target":101,"expect":40},
         {"at":"twentyFive","probe":"float","target":101,"expect":45},
         {"at":"end","probe":"float","target":101,"expect":120}""",
    )
  }

  @Test
  fun frameSequencesStillUseSixtyHertz() {
    runTimeline(
      """{"id":"frames","kind":"frame_sequence","total_frames":6,"capture":[3,6]}""",
      """{"at":"frame_3","probe":"float","target":101,"expect":70},
         {"at":"frame_6","probe":"float","target":101,"expect":120}""",
    )
  }
}
