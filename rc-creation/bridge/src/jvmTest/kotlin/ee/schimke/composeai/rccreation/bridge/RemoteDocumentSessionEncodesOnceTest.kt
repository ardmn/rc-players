package ee.schimke.composeai.rccreation.bridge

import androidx.compose.runtime.Composable
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.ui.graphics.ImageBitmap
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteImage
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.state.RemoteImageBitmap
import ee.schimke.composeai.rccreation.compose.state.rs
import kotlin.test.assertEquals

/** A session encodes a picture once as long as the picture exists, whatever it forgets. */
val RemoteDocumentSessionEncodesOnceTest by
  testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    for (kind in SessionKind.entries) {
      test("${kind.title} encodes a hidden picture that the app holds once") {
        val encoder = SizeEncoder()
        val held = ImageBitmap(photo.width, photo.height)
        val shown = ShownImage()
        val content: @Composable () -> Unit = {
          RemoteColumn {
            RemoteText("caption".rs)
            shown.onScreen?.let { ShowPicture(RemoteImageBitmap(it), PictureUse.Image) }
          }
        }
        var document = ByteArray(0)

        withSession(encoder.platform, kind.copies, content) { live ->
          shown.show(held)
          live.render()
          shown.hide()
          live.render()
          collectGarbage()
          live.render()
          shown.show(held)
          document = live.render()
        }

        assertEquals(mapOf(photoSize to 1), encoder.calls)
        assertShowsAsOneShot(content, document)
      }

      test("${kind.title} encodes a copied picture once when its component changes") {
        val encoder = SizeEncoder()
        val beside = mutableStateOf("one")
        val own = mutableStateOf("own")
        val content: @Composable () -> Unit = {
          RemoteColumn {
            key(0) { RemoteText(beside.value.rs) }
            key(1) {
              RemoteColumn {
                val image = remember { ImageBitmap(photo.width, photo.height) }
                RemoteImage(RemoteImageBitmap(image), contentDescription = own.value.rs)
              }
            }
          }
        }
        var document = ByteArray(0)

        withSession(encoder.platform, kind.copies, content) { live ->
          live.render()
          for (text in listOf("two", "three")) {
            Snapshot.withMutableSnapshot { beside.value = text }
            live.render()
            assertEquals(kind.copies, live.reusedComponentCount > 0, "copied at $text")
          }
          collectGarbage()
          live.render()
          Snapshot.withMutableSnapshot { own.value = "changed" }
          document = live.render()
        }

        assertEquals(mapOf(photoSize to 1), encoder.calls)
        assertShowsAsOneShot(content, document)
      }

      test("${kind.title} encodes a picture once after one of its two components is removed") {
        val encoder = SizeEncoder()
        val showsFirst = mutableStateOf(true)
        val caption = mutableStateOf("one")
        val content: @Composable () -> Unit = {
          val image = remember { ImageBitmap(photo.width, photo.height) }
          RemoteColumn {
            if (showsFirst.value) {
              key(1) { RemoteColumn { ShowPicture(RemoteImageBitmap(image), PictureUse.Image) } }
            }
            key(2) {
              RemoteColumn {
                RemoteImage(RemoteImageBitmap(image), contentDescription = caption.value.rs)
              }
            }
          }
        }
        var document = ByteArray(0)

        withSession(encoder.platform, kind.copies, content) { live ->
          live.render()
          Snapshot.withMutableSnapshot { showsFirst.value = false }
          live.render()
          collectGarbage()
          live.render()
          Snapshot.withMutableSnapshot { caption.value = "two" }
          document = live.render()
        }

        assertEquals(mapOf(photoSize to 1), encoder.calls)
        assertShowsAsOneShot(content, document)
      }

      test("${kind.title} encodes a picture once while copying is switched on and off") {
        val encoder = SizeEncoder()
        val content: @Composable () -> Unit = {
          RemoteColumn {
            key(0) { RemoteText("caption".rs) }
            key(1) {
              RemoteColumn {
                val image = remember { ImageBitmap(photo.width, photo.height) }
                ShowPicture(RemoteImageBitmap(image), PictureUse.Image)
              }
            }
          }
        }
        var document = ByteArray(0)

        withSession(encoder.platform, kind.copies, content) { live ->
          live.render()
          for (copying in listOf(!kind.copies, kind.copies, !kind.copies)) {
            live.reuseUnchangedComponents = copying
            // A switch forgets the recorded parts, so only the second render can copy.
            live.render()
            collectGarbage()
            document = live.render()
            assertEquals(copying, live.reusedComponentCount > 0, "copied with copying $copying")
          }
        }

        assertEquals(mapOf(photoSize to 1), encoder.calls)
        assertShowsAsOneShot(content, document)
      }
    }

    for (way in listOf(CaptureWay.SecondRender, CaptureWay.CopyingSecondRender)) {
      test("${way.title} never asks the encoder for a RemotePngImage") {
        val encoder = SizeEncoder()
        val unused = ImageBitmap(photo.width, photo.height)

        capturePicture(way, encoder.platform) {
          ShowPicture(PictureSource.Png.remoteBitmap(unused), PictureUse.Image)
        }

        assertEquals(emptyMap<ImageSize, Int>(), encoder.calls)
      }
    }
  }
