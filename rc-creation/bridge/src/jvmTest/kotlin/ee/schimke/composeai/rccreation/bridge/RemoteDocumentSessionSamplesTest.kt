package ee.schimke.composeai.rccreation.bridge

import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.mutableStateOf
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.bridge.tokotlin.Legacy
import ee.schimke.composeai.rccreation.bridge.tokotlin.SampleScenario
import ee.schimke.composeai.rccreation.bridge.tokotlin.assertSameCapture
import ee.schimke.composeai.rccreation.bridge.tokotlin.encodePng
import ee.schimke.composeai.rccreation.bridge.tokotlin.handWrittenScenarios
import ee.schimke.composeai.rccreation.bridge.tokotlin.sampleBitmap
import ee.schimke.composeai.rccreation.bridge.tokotlin.samplePicturePlatform
import ee.schimke.composeai.rccreation.bridge.tokotlin.sampleScenarios
import ee.schimke.composeai.rccreation.common.Profile
import ee.schimke.composeai.rccreation.common.RcPlatformProfiles
import ee.schimke.composeai.rccreation.compose.capture.captureCommonRemoteDocument
import ee.schimke.composeai.rccreation.compose.capture.currentProfileSupportsThemedColors
import ee.schimke.composeai.rccreation.compose.layout.RemoteLayoutDirection
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.modifier.LocalKeyedComponentIds
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rcplayer.edit.toStructuralText
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import kotlin.test.assertEquals

private enum class Moment(val title: String, val way: CaptureWay, val label: String) {
  FirstRender("first render", CaptureWay.FirstRender, FIRST_LABEL),
  AfterTextChange("render after the text changed", CaptureWay.SecondRender, CHANGED_LABEL),
}

private val SESSION_RENDERS =
  listOf(CaptureWay.FirstRender, CaptureWay.SecondRender, CaptureWay.CopyingSecondRender)

/** Not the default, so a session or a capture that loses it differs. */
private val DIRECTION = RemoteLayoutDirection.Rtl

/**
 * A live [ee.schimke.composeai.rccreation.compose.capture.RemoteDocumentSession] writes, for each
 * sample, what a one-shot capture of the same content writes, pictures included.
 */
val RemoteDocumentSessionSamplesTest by
  testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    for (scenario in sampleScenarios) {
      for (moment in Moment.entries) {
        test("${scenario.name}: a session's ${moment.title} is a one-shot capture") {
          val expected = oneShot(scenario, moment.label, keyedIds = false)

          val document = sessionRender(scenario, moment.way, keyedIds = false)

          assertSameCapture(expected, document, moment.title)
        }
      }

      // A keyed id comes from where the content is called from, so ids are compared by order.
      for (way in SESSION_RENDERS) {
        test("${scenario.name}: with keyed ids, ${way.title} is a one-shot capture but for ids") {
          val label = if (way == CaptureWay.FirstRender) FIRST_LABEL else CHANGED_LABEL
          val expected = textWithIdsByOrder(oneShot(scenario, label, keyedIds = true))

          // A copying session also fails here if it copied nothing.
          val document = textWithIdsByOrder(sessionRender(scenario, way))

          assertEquals(expected, document)
        }
      }
    }

    // A profile that lacks an operation, so content that asks writes something else for it.
    test("a session asks its profile what a capture does") {
      val scenario = SampleScenario("ThemedColorSupport", Legacy) { ThemedColorSupport() }
      val profile = RcPlatformProfiles.WIDGETS_V6
      val expected = oneShot(scenario, FIRST_LABEL, keyedIds = false, profile = profile)

      val document =
        sessionRender(scenario, CaptureWay.FirstRender, keyedIds = false, profile = profile)

      assertSameCapture(expected, document, "under $profile")
    }

    test("the image sample's capture holds its picture") {
      val scenario = handWrittenScenarios.single { it.name == "ImageSampleDp source" }
      val picture =
        EmbeddedPicture(
          sampleBitmap.width,
          sampleBitmap.height,
          requireNotNull(encodePng(sampleBitmap)).toList(),
        )

      val document = oneShot(scenario, FIRST_LABEL, keyedIds = false)

      assertEquals(listOf(picture), embeddedPictures(RcDocumentCodec.decode(document).operations))
    }
  }

@Composable
private fun ThemedColorSupport() {
  RemoteText((if (currentProfileSupportsThemedColors()) "themed" else "plain").rs)
}

/** An id field, or the style property of a text that names its component. */
private val ID_FIELD = Regex("""(?:\b\w*[iI]d=|\bIntValue\(id=1, value=)(-?\d+)\b""")
private val INTEGER = Regex("""(?<![\d.-])-?\d+(?![\d.])""")

/** Below it are the player's system variables and the ids of style properties. */
private const val FIRST_DOCUMENT_ID = 42

/** The whole document as text, where an id, also in a reference, is its place among the ids. */
private fun textWithIdsByOrder(document: ByteArray): String {
  val text = RcDocumentCodec.decode(document).toStructuralText()
  val placeById =
    ID_FIELD.findAll(text)
      .map { it.groupValues[1] }
      .filter { it.toInt() !in -1 until FIRST_DOCUMENT_ID }
      .distinct()
      .withIndex()
      .associate { (place, id) -> id to "#$place" }
  return INTEGER.replace(text) { placeById[it.value] ?: it.value }
}

private suspend fun oneShot(
  scenario: SampleScenario,
  label: String,
  keyedIds: Boolean,
  profile: Profile = ExperimentalProfile,
): ByteArray =
  captureCommonRemoteDocument(
    creationDisplayInfo = scenario.display,
    layoutDirection = DIRECTION,
    platform = samplePicturePlatform,
    profile = profile,
    content = {
      CompositionLocalProvider(LocalKeyedComponentIds provides keyedIds) {
        BesideText(mutableStateOf(label), scenario.content)
      }
    },
  )

private fun sessionRender(
  scenario: SampleScenario,
  way: CaptureWay,
  firstLabel: String = FIRST_LABEL,
  keyedIds: Boolean = true,
  profile: Profile = ExperimentalProfile,
): ByteArray =
  captureInSession(
    way = way,
    platform = samplePicturePlatform,
    picture = scenario.content,
    firstLabel = firstLabel,
    display = scenario.display,
    layoutDirection = DIRECTION,
    profile = profile,
    keyedIds = keyedIds,
  )
