package ee.schimke.composeai.rccreation.bridge

import androidx.compose.runtime.Composable
import ee.schimke.composeai.rccreation.bridge.tokotlin.encodePng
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

/** The generated corpus: named values, host actions, images, text and every layout. */
internal val corpusSamples: List<Pair<String, @Composable () -> Unit>> =
  listOf(
    "CorpusButtonFilled" to { CorpusButtonFilled() },
    "CorpusTextBody" to { CorpusTextBody() },
    "CorpusTitleCard" to { CorpusTitleCard() },
    "ImageSampleDp" to { ImageSampleDp() },
    "InteractionSampleDp" to { InteractionSampleDp() },
    "InteractionSampleLegacy" to { InteractionSampleLegacy() },
    "LayoutSampleDp" to { LayoutSampleDp() },
    "LayoutSampleLegacy" to { LayoutSampleLegacy() },
    "NamedValuesSampleDp" to { NamedValuesSampleDp() },
    "TextSampleDp" to { TextSampleDp() },
    "TextSampleLegacy" to { TextSampleLegacy() },
    "VariableLengthsSampleDp" to { VariableLengthsSampleDp() },
  )

/** Encodes the samples' pictures, which a capture without an encoder leaves out. */
internal val corpusPicturePlatform = ComposeUiCapturePlatform(encodePng = ::encodePng)
