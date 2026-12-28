package ee.schimke.composeai.rccreation.bridge.tokotlin

import androidx.compose.runtime.Composable
import ee.schimke.composeai.rccreation.bridge.tokotlin.generated.CorpusButtonFilled
import ee.schimke.composeai.rccreation.bridge.tokotlin.generated.CorpusTextBody
import ee.schimke.composeai.rccreation.bridge.tokotlin.generated.CorpusTitleCard
import ee.schimke.composeai.rccreation.bridge.tokotlin.generated.ImageSampleDp
import ee.schimke.composeai.rccreation.bridge.tokotlin.generated.InteractionSampleDp
import ee.schimke.composeai.rccreation.bridge.tokotlin.generated.InteractionSampleLegacy
import ee.schimke.composeai.rccreation.bridge.tokotlin.generated.LayoutSampleDp
import ee.schimke.composeai.rccreation.bridge.tokotlin.generated.LayoutSampleLegacy
import ee.schimke.composeai.rccreation.bridge.tokotlin.generated.NamedValuesSampleDp
import ee.schimke.composeai.rccreation.bridge.tokotlin.generated.TextSampleDp
import ee.schimke.composeai.rccreation.bridge.tokotlin.generated.TextSampleLegacy
import ee.schimke.composeai.rccreation.bridge.tokotlin.generated.VariableLengthsSampleDp
import ee.schimke.composeai.rccreation.compose.capture.ComposeUiCapturePlatform
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.capture.RemoteDensityBehavior
import ee.schimke.composeai.rccreation.compose.layout.RemoteBox
import ee.schimke.composeai.rccreation.compose.layout.RemoteComposable
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.drawWithContent
import ee.schimke.composeai.rccreation.compose.modifier.padding
import ee.schimke.composeai.rccreation.compose.modifier.size
import ee.schimke.composeai.rccreation.compose.state.RemotePaint
import ee.schimke.composeai.rccreation.compose.state.rdp
import ee.schimke.composeai.rccreation.compose.state.rsp

internal const val SAMPLE_WIDTH = 360
internal const val SAMPLE_HEIGHT = 480

/** Density 2: at 160 dpi a dp is a pixel, and a lost density would change no byte. */
internal const val SAMPLE_DPI = 320

/** Not 1, so a lost font scale changes the bytes. */
private const val SAMPLE_FONT_SCALE = 1.5f

/** A hand-written sample and the source generated from its capture. */
internal class RoundTripCase(
  val name: String,
  val behavior: RemoteDensityBehavior,
  val source: @Composable @RemoteComposable () -> Unit,
  val generated: @Composable @RemoteComposable () -> Unit,
)

/** A corpus document and the source generated from it. */
internal class CorpusCase(
  val name: String,
  val file: String,
  val generated: @Composable @RemoteComposable () -> Unit,
)

private val Dp = RemoteDensityBehavior.Dp

internal val Legacy = RemoteDensityBehavior.Legacy

internal val roundTripCases =
  listOf(
    RoundTripCase("LayoutSampleDp", Dp, { LayoutSample() }, { LayoutSampleDp() }),
    RoundTripCase("LayoutSampleLegacy", Legacy, { LayoutSample() }, { LayoutSampleLegacy() }),
    RoundTripCase("TextSampleDp", Dp, { TextSample() }, { TextSampleDp() }),
    RoundTripCase("TextSampleLegacy", Legacy, { TextSample() }, { TextSampleLegacy() }),
    RoundTripCase("NamedValuesSampleDp", Dp, { NamedValuesSample() }, { NamedValuesSampleDp() }),
    RoundTripCase("InteractionSampleDp", Dp, { InteractionSample() }, { InteractionSampleDp() }),
    RoundTripCase(
      "InteractionSampleLegacy",
      Legacy,
      { InteractionSample() },
      { InteractionSampleLegacy() },
    ),
    RoundTripCase("ImageSampleDp", Dp, { ImageSample() }, { ImageSampleDp() }),
    RoundTripCase(
      "VariableLengthsSampleDp",
      Dp,
      { VariableLengthsSample() },
      { VariableLengthsSampleDp() },
    ),
  )

internal val corpusCases =
  listOf(
    CorpusCase(
      "CorpusTextBody",
      "text-body__ideal__default__compact.rc",
      { CorpusTextBody() },
    ),
    CorpusCase(
      "CorpusButtonFilled",
      "button-filled__ideal__default__compact.rc",
      { CorpusButtonFilled() },
    ),
    CorpusCase(
      "CorpusTitleCard",
      "titlecard__ideal__content-image__compact.rc",
      { CorpusTitleCard() },
    ),
  )

/** A sample's content and the density behaviour it is captured with. */
internal class SampleScenario(
  val name: String,
  val behavior: RemoteDensityBehavior,
  val content: @Composable @RemoteComposable () -> Unit,
) {
  val display
    get() =
      RemoteCreationDisplayInfo(
        SAMPLE_WIDTH,
        SAMPLE_HEIGHT,
        SAMPLE_DPI,
        fontScale = SAMPLE_FONT_SCALE,
        densityBehavior = behavior,
      )
}

/** The hand-written content of each round trip case. */
internal val handWrittenScenarios = roundTripCases.map {
  SampleScenario("${it.name} source", it.behavior, it.source)
}

/** A drawing reads the direction and the font scale when it is written, not when it is composed. */
@Composable
@RemoteComposable
private fun DrawingInsidePadding() {
  RemoteBox(
    modifier =
      RemoteModifier.size(100.rdp).padding(start = 6.rdp, end = 20.rdp).drawWithContent {
        drawCircle(paint = RemotePaint(), radius = 20.rsp.toPx())
        drawContent()
      },
  ) {}
}

/** Every hand-written and generated sample, and a drawing that depends on the display. */
internal val sampleScenarios =
  handWrittenScenarios +
    SampleScenario("DrawingInsidePadding", Dp) { DrawingInsidePadding() } +
    roundTripCases.map { SampleScenario(it.name, it.behavior, it.generated) } +
    corpusCases.map { SampleScenario(it.name, Legacy, it.generated) }

/** Encodes the samples' pictures, which a capture without an encoder leaves out. */
internal val samplePicturePlatform = ComposeUiCapturePlatform(encodePng = ::encodePng)
