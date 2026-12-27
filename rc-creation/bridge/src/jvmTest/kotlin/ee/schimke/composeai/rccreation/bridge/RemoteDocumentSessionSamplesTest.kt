package ee.schimke.composeai.rccreation.bridge

import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.State
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.snapshots.Snapshot
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.bridge.tokotlin.assertSameCapture
import ee.schimke.composeai.rccreation.bridge.tokotlin.generated.ImageSampleDp
import ee.schimke.composeai.rccreation.compose.capture.captureCommonRemoteDocument
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.modifier.LocalKeyedComponentIds
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rcplayer.protocol.RcBitmapData
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import kotlin.test.assertEquals
import kotlin.test.assertTrue

private enum class Moment(val title: String, val text: String) {
  FirstRender("first render", "Header"),
  AfterTextChange("render after the text changed", "Changed"),
}

/**
 * A live [ee.schimke.composeai.rccreation.compose.capture.RemoteDocumentSession] writes, for each
 * corpus sample, what a one-shot capture of the same content writes, pictures included.
 */
val RemoteDocumentSessionSamplesTest by
  testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    for ((name, sample) in corpusSamples) {
      for (moment in Moment.entries) {
        test("$name: a session's ${moment.title} is a one-shot capture") {
          val expected = oneShot(moment.text, sample, keyedIds = false)

          val document = sessionDocument(SessionKind.RendersAll, moment, sample, keyedIds = false)

          assertSameCapture(expected, document, moment.title)
        }

        for (kind in SessionKind.entries) {
          test("$name: with keyed ids, ${kind.title}'s ${moment.title} matches a capture") {
            val expected = oneShot(moment.text, sample, keyedIds = true)

            val document = sessionDocument(kind, moment, sample, keyedIds = true)

            // Ids are not compared: a keyed id comes from where the content is called from.
            assertEquals(operationTypes(expected), operationTypes(document))
            assertEquals(inlinePictures(expected), inlinePictures(document))
          }
        }
      }
    }

    test("the image sample's one-shot capture holds its inline picture") {
      val document = oneShot(Moment.FirstRender.text, { ImageSampleDp() }, keyedIds = false)

      val picture = inlinePictures(document).single()
      assertTrue(picture.bytes.isNotEmpty(), "an empty picture")
    }
  }

private fun operationTypes(document: ByteArray): List<String> =
  RcDocumentCodec.decode(document).operations.map { it.javaClass.name }

private data class InlinePicture(val width: Int, val height: Int, val bytes: List<Byte>)

private fun inlinePictures(document: ByteArray): List<InlinePicture> =
  RcDocumentCodec.decode(document)
    .operations
    .filterIsInstance<RcBitmapData>()
    .filter { it.encoding == RcBitmapData.ENCODING_INLINE }
    .map { InlinePicture(it.width, it.height, it.data.toList()) }

@Composable
private fun BesideText(
  text: State<String>,
  sample: @Composable () -> Unit,
) {
  RemoteColumn {
    key(0) { RemoteText(text.value.rs) }
    key(1) { RemoteColumn { sample() } }
  }
}

private suspend fun oneShot(
  text: String,
  sample: @Composable () -> Unit,
  keyedIds: Boolean,
): ByteArray =
  captureCommonRemoteDocument(
    creationDisplayInfo = sessionDisplay,
    platform = corpusPicturePlatform,
    profile = ExperimentalProfile,
    content = {
      CompositionLocalProvider(LocalKeyedComponentIds provides keyedIds) {
        BesideText(mutableStateOf(text), sample)
      }
    },
  )

/** What a session of [kind] writes at [moment], after rendering the moments before it. */
private fun sessionDocument(
  kind: SessionKind,
  moment: Moment,
  sample: @Composable () -> Unit,
  keyedIds: Boolean,
): ByteArray {
  val text = mutableStateOf(Moment.FirstRender.text)
  var document = ByteArray(0)
  withSession(
    platform = corpusPicturePlatform,
    copies = kind.copies,
    content = { BesideText(text, sample) },
    newWriter = { newDocumentWriter(ExperimentalProfile) },
    keyedIds = keyedIds,
  ) { live ->
    document = live.render()
    if (moment == Moment.AfterTextChange) {
      Snapshot.withMutableSnapshot { text.value = moment.text }
      document = live.render()
      if (kind.copies) assertTrue(live.reusedComponentCount > 0, "nothing copied")
    }
  }
  return document
}
