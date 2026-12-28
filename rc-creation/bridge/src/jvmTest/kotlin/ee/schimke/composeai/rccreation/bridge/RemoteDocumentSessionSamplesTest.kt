package ee.schimke.composeai.rccreation.bridge

import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.mutableStateOf
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.bridge.tokotlin.SampleScenario
import ee.schimke.composeai.rccreation.bridge.tokotlin.assertSameCapture
import ee.schimke.composeai.rccreation.bridge.tokotlin.encodePng
import ee.schimke.composeai.rccreation.bridge.tokotlin.handWrittenScenarios
import ee.schimke.composeai.rccreation.bridge.tokotlin.sampleBitmap
import ee.schimke.composeai.rccreation.bridge.tokotlin.samplePicturePlatform
import ee.schimke.composeai.rccreation.bridge.tokotlin.sampleScenarios
import ee.schimke.composeai.rccreation.compose.capture.captureCommonRemoteDocument
import ee.schimke.composeai.rccreation.compose.modifier.LocalKeyedComponentIds
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import kotlin.test.assertEquals

private enum class Moment(val title: String, val way: CaptureWay, val label: String) {
  FirstRender("first render", CaptureWay.FirstRender, FIRST_LABEL),
  AfterTextChange("render after the text changed", CaptureWay.SecondRender, CHANGED_LABEL),
}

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

      for (way in listOf(CaptureWay.SecondRender, CaptureWay.CopyingSecondRender)) {
        test("${scenario.name}: with keyed ids, ${way.title} is a new session's first") {
          val expected = sessionRender(scenario, CaptureWay.FirstRender, firstLabel = CHANGED_LABEL)

          // A copying session also fails here if it copied nothing.
          val document = sessionRender(scenario, way)

          assertSameCapture(expected, document, way.title)
        }
      }

      test("${scenario.name}: with keyed ids, a session's first render holds what a capture does") {
        val expected = oneShot(scenario, FIRST_LABEL, keyedIds = true)

        val document = sessionRender(scenario, CaptureWay.FirstRender)

        // Ids are not compared: a keyed id comes from where the content is called from.
        assertEquals(contents(expected), contents(document))
      }
    }

    test("the image sample's capture holds its picture") {
      val scenario = handWrittenScenarios.single { it.name == "ImageSample" }
      val picture =
        EmbeddedPicture(
          sampleBitmap.width,
          sampleBitmap.height,
          requireNotNull(encodePng(sampleBitmap)).toList(),
        )

      val document = oneShot(scenario, FIRST_LABEL, keyedIds = false)

      assertEquals(listOf(picture), contents(document).pictures)
    }
  }

/** What a document holds, apart from its ids. */
private data class Contents(
  val operationTypes: List<String>,
  val pictures: List<EmbeddedPicture>,
  val texts: List<String>,
)

private fun contents(document: ByteArray): Contents {
  val operations = RcDocumentCodec.decode(document).operations
  return Contents(
    operationTypes = operations.map { it.javaClass.name },
    pictures = embeddedPictures(operations),
    texts = operations.filterIsInstance<RcTextData>().map { it.text },
  )
}

private suspend fun oneShot(
  scenario: SampleScenario,
  label: String,
  keyedIds: Boolean,
): ByteArray =
  captureCommonRemoteDocument(
    creationDisplayInfo = scenario.display,
    platform = samplePicturePlatform,
    profile = ExperimentalProfile,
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
): ByteArray =
  captureInSession(
    way = way,
    platform = samplePicturePlatform,
    picture = scenario.content,
    firstLabel = firstLabel,
    display = scenario.display,
    profile = ExperimentalProfile,
    keyedIds = keyedIds,
  )
