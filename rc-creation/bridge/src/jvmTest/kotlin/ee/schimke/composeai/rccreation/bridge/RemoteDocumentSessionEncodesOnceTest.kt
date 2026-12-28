package ee.schimke.composeai.rccreation.bridge

import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.ui.graphics.ImageBitmap
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.compose.capture.captureCommonRemoteDocument
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteImage
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.modifier.LocalKeyedComponentIds
import ee.schimke.composeai.rccreation.compose.state.RemoteImageBitmap
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rcplayer.protocol.RcBitmapData
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcImageLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import java.lang.ref.WeakReference
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/** A session encodes a picture once as long as the picture exists, whatever it forgets. */
val RemoteDocumentSessionEncodesOnceTest by
  testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    for (kind in SessionKind.entries) {
      test("${kind.title} encodes a hidden picture that the app holds once") {
        val encoder = SizeEncoder()
        val held = ImageBitmap(photo.width, photo.height)
        val shown = shownImage()
        val content: @Composable () -> Unit = {
          RemoteColumn {
            RemoteText("caption".rs)
            shown.value?.let { ShowPicture(RemoteImageBitmap(it), PictureUse.Image) }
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

      test("${kind.title} encodes a picture once while copying is switched between renders") {
        val encoder = SizeEncoder()
        val label = mutableStateOf("one")
        val content: @Composable () -> Unit = {
          RemoteColumn {
            key(0) { RemoteText(label.value.rs) }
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
          for (text in listOf("two", "three", "four")) {
            live.reuseUnchangedComponents = !live.reuseUnchangedComponents
            Snapshot.withMutableSnapshot { label.value = text }
            collectGarbage()
            document = live.render()
          }
        }

        assertEquals(mapOf(photoSize to 1), encoder.calls)
        assertShowsAsOneShot(content, document)
      }

      test("${kind.title} does not encode an equal picture again while the first exists") {
        val encoder = SizeEncoder()
        val first = EqualBySizeImage(ImageBitmap(photo.width, photo.height))
        val second = EqualBySizeImage(ImageBitmap(photo.width, photo.height))
        val showsSecond = mutableStateOf(false)
        val content: @Composable () -> Unit = {
          RemoteColumn {
            key(1) { ShowPicture(RemoteImageBitmap(first), PictureUse.Image) }
            if (showsSecond.value) {
              key(2) { ShowPicture(RemoteImageBitmap(second), PictureUse.Image) }
            }
          }
        }
        var document = ByteArray(0)

        withSession(encoder.platform, kind.copies, content) { live ->
          live.render()
          collectGarbage()
          Snapshot.withMutableSnapshot { showsSecond.value = true }
          document = live.render()
        }

        assertTrue(first == second && first !== second)
        assertEquals(mapOf(photoSize to 1), encoder.calls)
        assertShowsAsOneShot(content, document)
      }
      test("${kind.title} keeps the file for the equal picture it was asked for last") {
        val encoder = SizeEncoder()
        val firstShown = shownImage()
        val second = EqualBySizeImage(ImageBitmap(photo.width, photo.height))
        val showsSecond = mutableStateOf(false)
        val description = mutableStateOf("one")
        val content: @Composable () -> Unit = {
          RemoteColumn {
            if (showsSecond.value) {
              key(2) {
                RemoteImage(RemoteImageBitmap(second), contentDescription = description.value.rs)
              }
            } else {
              firstShown.value?.let {
                key(1) { ShowPicture(RemoteImageBitmap(it), PictureUse.Image) }
              }
            }
          }
        }
        var document = ByteArray(0)

        withSession(encoder.platform, kind.copies, content) { live ->
          val first = firstShown.showNewEqualBySize()
          live.render()
          Snapshot.withMutableSnapshot { showsSecond.value = true }
          live.render()
          firstShown.hide()
          assertTrue(first.isCollected(), "The first image is still held")
          live.render()
          Snapshot.withMutableSnapshot { description.value = "two" }
          document = live.render()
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

/** Shows a new [EqualBySizeImage], which only this state holds. */
private fun MutableState<ImageBitmap?>.showNewEqualBySize(): WeakReference<ImageBitmap> {
  val image = EqualBySizeImage(ImageBitmap(photo.width, photo.height))
  show(image)
  return WeakReference<ImageBitmap>(image)
}

/** An image of a host's own platform, which compares images by what they show. */
private class EqualBySizeImage(private val pixels: ImageBitmap) : ImageBitmap by pixels {
  override fun equals(other: Any?) =
    other is EqualBySizeImage && other.width == width && other.height == height

  override fun hashCode() = (width to height).hashCode()
}

/** [document] shows the one picture, and otherwise what a one-shot capture of [content] does. */
private suspend fun assertShowsAsOneShot(content: @Composable () -> Unit, document: ByteArray) {
  val encoder = SizeEncoder()
  val oneShot =
    captureCommonRemoteDocument(
      creationDisplayInfo = sessionDisplay,
      platform = encoder.platform,
    ) {
      CompositionLocalProvider(LocalKeyedComponentIds provides true, content = content)
    }

  assertPictures(document, listOf(encoder.pictureOf(photoSize)), drawings = drawingsIn(oneShot))
  assertEquals(operationsWithoutIds(oneShot), operationsWithoutIds(document))
}

private fun drawingsIn(document: ByteArray) =
  RcDocumentCodec.decode(document).operations.count { it is RcImageLayout }

/** Each operation's kind, and its text or picture. Ids differ from one composition to another. */
private fun operationsWithoutIds(document: ByteArray) =
  RcDocumentCodec.decode(document).operations.map { operation ->
    when (operation) {
      is RcTextData -> operation.text
      is RcBitmapData -> operation.data.toList()
      else -> operation::class.simpleName
    }
  }
