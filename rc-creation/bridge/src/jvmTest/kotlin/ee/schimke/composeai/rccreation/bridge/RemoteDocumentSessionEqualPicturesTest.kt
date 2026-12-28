package ee.schimke.composeai.rccreation.bridge

import androidx.compose.runtime.Composable
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.ui.graphics.ImageBitmap
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.compose.layout.RemoteCanvas
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteImage
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxSize
import ee.schimke.composeai.rccreation.compose.state.RemoteImageBitmap
import ee.schimke.composeai.rccreation.compose.state.rs
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/** A session encodes pictures that are equal by value once, whatever is hidden or collected. */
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
        assertShowsAsOneShot(content, document, drawings = 2)
      }

      test("${kind.title} keeps the file for a second equal picture after the first is gone") {
        val encoder = SizeEncoder()
        val firstShown = ShownImage()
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
              firstShown.onScreen?.let {
                key(1) { ShowPicture(RemoteImageBitmap(it), PictureUse.Image) }
              }
            }
          }
        }
        var document = ByteArray(0)

        withSession(encoder.platform, kind.copies, content) { live ->
          firstShown.showNewEqualBySize()
          live.render()
          Snapshot.withMutableSnapshot { showsSecond.value = true }
          live.render()
          firstShown.hide()
          collectGarbage()
          live.render()
          Snapshot.withMutableSnapshot { description.value = "two" }
          document = live.render()
        }

        assertEquals(mapOf(photoSize to 1), encoder.calls)
        assertShowsAsOneShot(content, document)
      }

      test("${kind.title} keeps the file of a shown picture after its equal copy is hidden") {
        val encoder = SizeEncoder()
        val first = EqualBySizeImage(ImageBitmap(photo.width, photo.height))
        val secondShown = ShownImage()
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
                secondShown.onScreen?.let { ShowPicture(RemoteImageBitmap(it), PictureUse.Image) }
              }
            }
          }
        }
        var document = ByteArray(0)

        withSession(encoder.platform, kind.copies, content) { live ->
          live.render()
          secondShown.showNewEqualBySize()
          live.render()
          secondShown.hide()
          live.render()
          collectGarbage()
          live.render()
          Snapshot.withMutableSnapshot { description.value = "two" }
          document = live.render()
        }

        assertEquals(mapOf(photoSize to 1), encoder.calls)
        assertShowsAsOneShot(content, document)
      }

      test("${kind.title} keeps the file of a hidden held picture after its equal is hidden") {
        val encoder = SizeEncoder()
        val held = EqualBySizeImage(ImageBitmap(photo.width, photo.height))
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
          shown.showNewEqualBySize()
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

      test("${kind.title} does not encode a picture again after two equal ones were hidden") {
        val encoder = SizeEncoder()
        val firstShown = ShownImage()
        val secondShown = ShownImage()
        val content: @Composable () -> Unit = {
          RemoteColumn {
            key(1) {
              RemoteColumn {
                firstShown.onScreen?.let { ShowPicture(RemoteImageBitmap(it), PictureUse.Image) }
              }
            }
            key(2) {
              RemoteColumn {
                secondShown.onScreen?.let { ShowPicture(RemoteImageBitmap(it), PictureUse.Image) }
              }
            }
          }
        }
        var document = ByteArray(0)

        withSession(encoder.platform, kind.copies, content) { live ->
          firstShown.showNewEqualBySize()
          live.render()
          secondShown.showNewEqualBySize()
          live.render()
          firstShown.hide()
          secondShown.hide()
          live.render()
          collectGarbage()
          live.render()
          firstShown.showNewEqualBySize()
          document = live.render()
        }

        assertEquals(mapOf(photoSize to 1), encoder.calls)
        assertShowsAsOneShot(content, document)
      }

      test("${kind.title} does not encode a new picture equal to the only one, now hidden") {
        val encoder = SizeEncoder()
        val shown = ShownImage()
        val content: @Composable () -> Unit = {
          RemoteColumn {
            RemoteText("caption".rs)
            shown.onScreen?.let { ShowPicture(RemoteImageBitmap(it), PictureUse.Image) }
          }
        }
        var document = ByteArray(0)

        withSession(encoder.platform, kind.copies, content) { live ->
          shown.showNewEqualBySize()
          live.render()
          shown.hide()
          live.render()
          collectGarbage()
          live.render()
          shown.showNewEqualBySize()
          document = live.render()
        }

        assertEquals(mapOf(photoSize to 1), encoder.calls)
        assertShowsAsOneShot(content, document)
      }

      for (pair in EqualPair.entries) {
        for (encoderAfterHiding in EncoderAfterHiding.entries) {
          val title = "${kind.title} asks once for ${pair.title}, one met only by the id cache"
          test("$title, ${encoderAfterHiding.title}") {
            val encoder = SizeEncoder()
            val firstShown = ShownImage()
            val secondShown = ShownImage()
            val second = firstShown.showNewAndReturnEqual(pair)
            val content: @Composable () -> Unit = {
              // Of equal images in one canvas, the one drawn last is the one encoded.
              val images = listOfNotNull(secondShown.onScreen, firstShown.onScreen)
              RemoteCanvas(modifier = RemoteModifier.fillMaxSize()) {
                images.forEach { drawImage(RemoteImageBitmap(it)) }
              }
            }
            var document = ByteArray(0)

            withSession(encoder.platform, kind.copies, content) { live ->
              secondShown.show(second)
              val both = live.render()
              assertPictures(both, listOf(encoder.pictureOf(photoSize)), drawings = 2)
              firstShown.hide()
              secondShown.hide()
              encoder.broken = encoderAfterHiding == EncoderAfterHiding.Throws
              live.render()
              collectGarbage()
              live.render()
              secondShown.show(second)
              document = live.render()
            }

            assertEquals(mapOf(photoSize to 1), encoder.calls)
            assertShowsAsOneShot(content, document)
          }
        }
      }
    }
  }

private enum class EncoderAfterHiding(val title: String) {
  Works("with a working encoder"),
  Throws("with an encoder that now throws"),
}

/** Shows a new [EqualBySizeImage], which only the app's holder keeps. */
private fun ShownImage.showNewEqualBySize() = show(newEqualBySize())

private fun newEqualBySize() = EqualBySizeImage(ImageBitmap(photo.width, photo.height))

/** An image of a host's own platform, which compares images by what they show. */
private class EqualBySizeImage(private val pixels: ImageBitmap) : ImageBitmap by pixels {
  override fun equals(other: Any?) =
    other is EqualBySizeImage && other.width == width && other.height == height

  override fun hashCode() = (width to height).hashCode()
}

/** Takes its number from its identity and hands it to its copies, which are equal to it. */
private class NumberedImage(private val pixels: ImageBitmap, copied: Int? = null) :
  ImageBitmap by pixels {
  private val number: Int = copied ?: System.identityHashCode(this)

  fun copy() = NumberedImage(pixels, number)

  override fun equals(other: Any?) = other is NumberedImage && other.number == number

  override fun hashCode() = number
}

/** Two images that are equal, though each is an object of its own. */
private class TwoEqualImages(val first: ImageBitmap, val second: ImageBitmap)

private enum class EqualPair(val title: String, val newImages: () -> TwoEqualImages) {
  BySize(
    "two images equal by size",
    { TwoEqualImages(first = newEqualBySize(), second = newEqualBySize()) },
  ),
  ByIdentityHash(
    "an image and its copy equal by identity hash",
    {
      val original = NumberedImage(ImageBitmap(photo.width, photo.height))
      TwoEqualImages(first = original, second = original.copy())
    },
  ),
}

/** Shows the first of two new images, which only the app's holder keeps, and returns the second. */
private fun ShownImage.showNewAndReturnEqual(pair: EqualPair): ImageBitmap {
  val images = pair.newImages()
  show(images.first)
  return images.second
}
