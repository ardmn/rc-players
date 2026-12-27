package ee.schimke.composeai.rccreation.bridge

import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.snapshots.Snapshot
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.compose.capture.RemoteCapturePlatform
import ee.schimke.composeai.rccreation.compose.capture.captureCommonRemoteDocument
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.state.RemoteImageBitmap
import ee.schimke.composeai.rccreation.compose.state.rs
import kotlin.test.assertEquals

val RemoteDocumentSessionBitmapTest by
  testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    for (source in PictureSource.entries) {
      for (use in PictureUse.entries) {
        for (way in CaptureWay.entries) {
          test("${source.title} shown by ${use.title} is embedded by ${way.title}") {
            val encoder = FakeEncoder()
            val bitmap = encoder.bitmapOf(photo)
            val platform =
              if (source == PictureSource.Png) RemoteCapturePlatform.None else encoder.platform

            val document =
              capturePicture(way, platform) { ShowPicture(source.remoteBitmap(bitmap), use) }

            val names = if (source == PictureSource.Named) listOf(PICTURE_NAME) else emptyList()
            assertPictures(document, listOf(photo), names)
          }
        }
      }
    }

    test("one picture drawn twice is embedded once") {
      val encoder = FakeEncoder()
      val bitmap = encoder.bitmapOf(photo)

      val document =
        captureCommonRemoteDocument(
          creationDisplayInfo = sessionDisplay,
          platform = encoder.platform,
        ) {
          RemoteColumn {
            ShowPicture(RemoteImageBitmap(bitmap), PictureUse.Image)
            ShowPicture(RemoteImageBitmap(bitmap), PictureUse.Canvas)
          }
        }

      assertPictures(document, listOf(photo), drawings = 2)
    }

    for (kind in SessionKind.entries) {
      test("${kind.title} encodes each picture once over several renders") {
        val encoder = FakeEncoder()
        val first = encoder.bitmapOf(photo)
        val second = encoder.bitmapOf(badge)
        val label = mutableStateOf("one")

        withSession(
          platform = encoder.platform,
          copies = kind.copies,
          content = {
            RemoteColumn {
              RemoteText(label.value.rs)
              ShowPicture(RemoteImageBitmap(first), PictureUse.Image)
              ShowPicture(RemoteImageBitmap(second), PictureUse.Canvas)
            }
          },
        ) { live ->
          live.render()
          Snapshot.withMutableSnapshot { label.value = "two" }
          live.render()
          live.render()
        }

        assertEquals(mapOf(first to 1, second to 1), encoder.calls)
      }

      test("${kind.title} keeps each picture of an encoder that refills one array") {
        val encoder = FakeEncoder(refilledArray = ByteArray(photo.bytes.size))
        val first = encoder.bitmapOf(photo)
        val second = encoder.bitmapOf(badge)
        val shown = mutableStateOf(first)

        withSession(
          platform = encoder.platform,
          copies = kind.copies,
          content = { ShowPicture(RemoteImageBitmap(shown.value), PictureUse.Image) },
        ) { live ->
          assertPictures(live.render(), listOf(photo))
          Snapshot.withMutableSnapshot { shown.value = second }
          assertPictures(live.render(), listOf(badge))
          Snapshot.withMutableSnapshot { shown.value = first }
          assertPictures(live.render(), listOf(photo))
        }
      }

      for (use in PictureUse.entries) {
        for (source in PictureSource.entries) {
          test(
            "${kind.title} follows ${source.title} of ${use.title} replaced, removed and put back",
          ) {
            val encoder = FakeEncoder()
            val bitmaps = listOf(photo, badge).associateWith { encoder.bitmapOf(it) }
            val shown = mutableStateOf<EmbeddedPicture?>(photo)
            val names = if (source == PictureSource.Named) listOf(PICTURE_NAME) else emptyList()

            withSession(
              platform = encoder.platform,
              copies = kind.copies,
              content = {
                RemoteColumn {
                  RemoteText("caption".rs)
                  shown.value?.let { picture ->
                    // A named value keeps the default it began with, so a new one needs a new key.
                    key(if (source == PictureSource.Named) picture else source) {
                      ShowPicture(source.remoteBitmap(bitmaps.getValue(picture), picture), use)
                    }
                  }
                }
              },
            ) { live ->
              assertPictures(live.render(), listOf(photo), names)
              Snapshot.withMutableSnapshot { shown.value = badge }
              assertPictures(live.render(), listOf(badge), names)
              Snapshot.withMutableSnapshot { shown.value = null }
              assertPictures(live.render(), emptyList())
              Snapshot.withMutableSnapshot { shown.value = photo }
              assertPictures(live.render(), listOf(photo), names)
            }
          }
        }
      }
    }
  }
