package ee.schimke.composeai.rccreation.bridge

import androidx.compose.runtime.Composable
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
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
import java.lang.ref.WeakReference
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/** A session encodes equal pictures once while at least one of them exists. */
val RemoteDocumentSessionEqualPicturesTest by
  testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    for (kind in SessionKind.entries) {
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

      test("${kind.title} keeps the file of a shown picture after its equal copy is collected") {
        val encoder = SizeEncoder()
        val first = EqualBySizeImage(ImageBitmap(photo.width, photo.height))
        val secondShown = shownImage()
        val description = mutableStateOf("one")
        val content: @Composable () -> Unit = {
          RemoteColumn {
            key(1) {
              RemoteColumn {
                RemoteImage(RemoteImageBitmap(first), contentDescription = description.value.rs)
              }
            }
            key(2) {
              RemoteColumn {
                secondShown.value?.let { ShowPicture(RemoteImageBitmap(it), PictureUse.Image) }
              }
            }
          }
        }
        var document = ByteArray(0)

        withSession(encoder.platform, kind.copies, content) { live ->
          live.render()
          val second = secondShown.showNewEqualBySize()
          live.render()
          secondShown.hide()
          live.render()
          assertTrue(second.isCollected(), "The second image is still held")
          live.render()
          Snapshot.withMutableSnapshot { description.value = "two" }
          document = live.render()
        }

        assertEquals(mapOf(photoSize to 1), encoder.calls)
        assertShowsAsOneShot(content, document)
      }

      test("${kind.title} keeps the file of a hidden held picture after its equal is collected") {
        val encoder = SizeEncoder()
        val held = EqualBySizeImage(ImageBitmap(photo.width, photo.height))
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
          val equal = shown.showNewEqualBySize()
          live.render()
          shown.hide()
          live.render()
          assertTrue(equal.isCollected(), "The equal image is still held")
          live.render()
          shown.show(held)
          document = live.render()
        }

        assertEquals(mapOf(photoSize to 1), encoder.calls)
        assertShowsAsOneShot(content, document)
      }

      test("${kind.title} encodes a picture again once all its equals are collected") {
        val encoder = SizeEncoder()
        val firstShown = shownImage()
        val secondShown = shownImage()
        val content: @Composable () -> Unit = {
          RemoteColumn {
            key(1) {
              RemoteColumn {
                firstShown.value?.let { ShowPicture(RemoteImageBitmap(it), PictureUse.Image) }
              }
            }
            key(2) {
              RemoteColumn {
                secondShown.value?.let { ShowPicture(RemoteImageBitmap(it), PictureUse.Image) }
              }
            }
          }
        }
        var document = ByteArray(0)

        withSession(encoder.platform, kind.copies, content) { live ->
          val first = firstShown.showNewEqualBySize()
          live.render()
          val second = secondShown.showNewEqualBySize()
          live.render()
          firstShown.hide()
          secondShown.hide()
          live.render()
          assertTrue(first.isCollected(), "The first image is still held")
          assertTrue(second.isCollected(), "The second image is still held")
          live.render()
          firstShown.showNewEqualBySize()
          document = live.render()
        }

        assertEquals(mapOf(photoSize to 2), encoder.calls)
        assertShowsAsOneShot(content, document)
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
