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

private val SESSION_RENDERS =
  listOf(CaptureWay.FirstRender, CaptureWay.SecondRender, CaptureWay.CopyingSecondRender)

/** What the text beside the sample says in this render. */
private val CaptureWay.label
  get() = if (this == CaptureWay.FirstRender) FIRST_LABEL else CHANGED_LABEL

/** Not the default, so a session or a capture that loses it differs. */
private val DIRECTION = RemoteLayoutDirection.Rtl

/**
 * A live [ee.schimke.composeai.rccreation.compose.capture.RemoteDocumentSession] writes, for each
 * sample, what a one-shot capture of the same content writes, pictures included.
 */
val RemoteDocumentSessionSamplesTest by
  testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    for (scenario in sampleScenarios) {
      // Without keyed ids a session copies nothing.
      for (way in SESSION_RENDERS - CaptureWay.CopyingSecondRender) {
        test("${scenario.name}: ${way.title} is a one-shot capture") {
          val expected = oneShot(scenario, way.label, keyedIds = false)

          val document = sessionRender(scenario, way, keyedIds = false)

          assertSameCapture(expected, document, way.title)
        }
      }

      // A keyed id comes from where the content is called from, so ids are compared by order.
      for (way in SESSION_RENDERS) {
        test("${scenario.name}: with keyed ids, ${way.title} is a one-shot capture but for ids") {
          val expected = withIdsByOrder(oneShot(scenario, way.label, keyedIds = true))

          // A copying session also fails here if it copied nothing.
          val document = withIdsByOrder(sessionRender(scenario, way))

          assertSameCapture(expected, document, way.title)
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

      assertPictures(document, listOf(picture), names = listOf("hero"), drawings = 2)
    }
  }

@Composable
private fun ThemedColorSupport() {
  RemoteText((if (currentProfileSupportsThemedColors()) "themed" else "plain").rs)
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
  keyedIds: Boolean = true,
  profile: Profile = ExperimentalProfile,
): ByteArray =
  captureInSession(
    way = way,
    platform = samplePicturePlatform,
    picture = scenario.content,
    display = scenario.display,
    layoutDirection = DIRECTION,
    profile = profile,
    keyedIds = keyedIds,
  )
