package ee.schimke.composeai.rccreation.bridge

import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.snapshots.Snapshot
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.compose.capture.captureCommonRemoteDocument
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.state.RemoteImageBitmap
import ee.schimke.composeai.rccreation.compose.state.rs
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue

val RemoteDocumentSessionBitmapFailureTest by
  testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    for (use in PictureUse.entries) {
      test("a picture of ${use.title} that cannot be encoded is asked for once and copied") {
        val encoder = FakeEncoder()
        val bitmap = encoder.bitmapOf(photo, returnsNull = true)
        val label = mutableStateOf("one")

        withSession(
          platform = encoder.platform,
          copies = true,
          content = {
            RemoteColumn {
              key(0) { RemoteText(label.value.rs) }
              key(1) { RemoteColumn { ShowPicture(RemoteImageBitmap(bitmap), use) } }
            }
          },
        ) { copying ->
          assertPictures(copying.render(), emptyList(), dropped = 1)
          Snapshot.withMutableSnapshot { label.value = "two" }
          assertPictures(copying.render(), emptyList(), dropped = 1)
          assertTrue(copying.reusedComponentCount > 0, "nothing copied")
        }

        assertEquals(mapOf(bitmap to 1), encoder.calls)
      }

      test("sessions agree on a picture of ${use.title} their encoder returned null for once") {
        val encoder = FakeEncoder()
        val bitmap = encoder.bitmapOf(photo, returnsNull = true)
        val label = mutableStateOf("one")

        withBothSessions(
          platform = encoder.platform,
          content = {
            RemoteColumn {
              key(0) { RemoteText(label.value.rs) }
              key(1) { RemoteColumn { ShowPicture(RemoteImageBitmap(bitmap), use) } }
            }
          },
        ) { both ->
          assertPictures(both.render(), emptyList(), dropped = 1)
          encoder.encodesTo(bitmap, photo)
          Snapshot.withMutableSnapshot { label.value = "two" }
          assertPictures(both.render(), emptyList(), dropped = 1)
        }
      }
    }

    for (kind in SessionKind.entries) {
      test("${kind.title} drops a picture its encoder returns null for") {
        val encoder = FakeEncoder()
        val dropped = encoder.bitmapOf(photo, returnsNull = true)
        val kept = encoder.bitmapOf(badge)

        withSession(
          platform = encoder.platform,
          copies = kind.copies,
          content = {
            RemoteColumn {
              ShowPicture(RemoteImageBitmap(dropped), PictureUse.Image)
              ShowPicture(RemoteImageBitmap(kept), PictureUse.Canvas)
            }
          },
        ) { live ->
          assertPictures(live.render(), listOf(badge), dropped = 1)
        }
      }

      test("${kind.title} fails a first render its encoder throws in and completes the next") {
        val encoder = FakeEncoder()
        val bitmap = encoder.bitmapOf(photo)
        encoder.broken = true

        withSession(
          platform = encoder.platform,
          copies = kind.copies,
          content = { ShowPicture(RemoteImageBitmap(bitmap), PictureUse.Image) },
        ) { live ->
          assertFailsWith<EncoderFailure> { live.render() }
          encoder.broken = false

          assertPictures(live.render(), listOf(photo))
        }
      }

      for (use in PictureUse.entries) {
        test("${kind.title} fails a later render on a new picture from ${use.title} and recovers") {
          val encoder = FakeEncoder()
          val first = encoder.bitmapOf(photo)
          val second = encoder.bitmapOf(badge)
          val shown = mutableStateOf(first)

          withSession(
            platform = encoder.platform,
            copies = kind.copies,
            content = { ShowPicture(RemoteImageBitmap(shown.value), use) },
          ) { live ->
            live.render()
            encoder.broken = true
            Snapshot.withMutableSnapshot { shown.value = second }
            assertFailsWith<EncoderFailure> { live.render() }
            encoder.broken = false

            assertPictures(live.render(), listOf(badge))
          }
        }
      }
    }

    test("a one-shot capture drops a picture its encoder returns null for") {
      val encoder = FakeEncoder()
      val dropped = encoder.bitmapOf(photo, returnsNull = true)
      val kept = encoder.bitmapOf(badge)

      val document =
        captureCommonRemoteDocument(
          creationDisplayInfo = sessionDisplay,
          platform = encoder.platform,
        ) {
          RemoteColumn {
            ShowPicture(RemoteImageBitmap(dropped), PictureUse.Image)
            ShowPicture(RemoteImageBitmap(kept), PictureUse.Canvas)
          }
        }

      assertPictures(document, listOf(badge), dropped = 1)
    }

    for (way in listOf(CaptureWay.OneShot, CaptureWay.IntoWriter)) {
      for (use in PictureUse.entries) {
        test("${way.title} fails on a throwing encoder of ${use.title} and then completes") {
          val encoder = FakeEncoder()
          val bitmap = encoder.bitmapOf(photo)
          encoder.broken = true

          assertFailsWith<EncoderFailure> {
            capturePicture(way, encoder.platform) { ShowPicture(RemoteImageBitmap(bitmap), use) }
          }
          encoder.broken = false
          val document =
            capturePicture(way, encoder.platform) { ShowPicture(RemoteImageBitmap(bitmap), use) }

          assertPictures(document, listOf(photo))
        }
      }
    }
  }
