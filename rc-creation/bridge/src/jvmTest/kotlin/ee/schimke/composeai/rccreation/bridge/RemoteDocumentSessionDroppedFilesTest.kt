package ee.schimke.composeai.rccreation.bridge

import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.ui.graphics.ImageBitmap
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.common.PngBytes
import ee.schimke.composeai.rccreation.compose.layout.RemoteCanvas
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.state.RemoteImageBitmap
import ee.schimke.composeai.rccreation.compose.state.rs
import java.lang.ref.Reference
import java.lang.ref.WeakReference
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/** Several, so that dropping only the last or the first one asked for is not enough. */
private const val COLLECTED_PICTURES = 3

/** A session drops the file of a collected image that nothing else can be equal to. */
val RemoteDocumentSessionDroppedFilesTest by
  testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    for (kind in SessionKind.entries) {
      for (lastRender in LastRender.entries) {
        test("${kind.title} drops the files of collected pictures in ${lastRender.title}") {
          val encoder = SizeEncoder()
          val shown = ShownImage()
          val drawingFails = mutableStateOf(false)

          withSession(
            platform = encoder.platform,
            copies = kind.copies,
            content = {
              RemoteColumn {
                key("caption") { RemoteText("caption".rs) }
                shown.onScreen?.let { ShowPicture(RemoteImageBitmap(it), PictureUse.Image) }
                // It asks for no picture: asking for one could itself drop the files.
                RemoteCanvas(modifier = RemoteModifier) {
                  if (drawingFails.value) throw DrawingFailure()
                }
              }
            },
          ) { live ->
            val files = mutableMapOf<ImageSize, WeakReference<PngBytes>>()
            val living = ImageBitmap(photo.width, photo.height)
            shown.show(living)
            live.renderRecording(files)
            // The app holds them all, so that they are collected together.
            val images = MutableList(COLLECTED_PICTURES) { ImageBitmap(it + 1, photo.height) }
            val collected = images.map { WeakReference(it) }
            images.forEach {
              shown.show(it)
              live.renderRecording(files)
            }
            shown.hide()
            live.renderTwiceAndCheckCopies(kind)
            assertEquals(COLLECTED_PICTURES + 1, files.size, "files written")

            images.clear()
            assertEquals(0, collected.count { !it.isCollected() }, "images are still held")
            val dropped = files.filterKeys { it != photoSize }.values
            when (lastRender) {
              LastRender.Succeeds -> renderUntilCollected(dropped) { live.render() }
              LastRender.Fails -> {
                Snapshot.withMutableSnapshot { drawingFails.value = true }
                renderUntilCollected(dropped) {
                  assertFailsWith<DrawingFailure> { live.render() }
                  assertEquals(kind.copies, live.reusedComponentCount > 0, "copied")
                }
              }
            }

            assertNotNull(files.getValue(photoSize).get(), "The living image's file is gone")
            Reference.reachabilityFence(living)
          }
        }
      }

      for (image in ComparedByReference.entries) {
        test("${kind.title} forgets a hidden image that ${image.title}") {
          val encoder = SizeEncoder()
          val shown = ShownImage()

          withSession(
            platform = encoder.platform,
            copies = kind.copies,
            content = {
              RemoteColumn {
                RemoteText("caption".rs)
                shown.onScreen?.let { ShowPicture(RemoteImageBitmap(it), PictureUse.Image) }
              }
            },
          ) { live ->
            val files = mutableMapOf<ImageSize, WeakReference<PngBytes>>()
            val hidden = shown.showNew(image)
            live.renderRecording(files)
            shown.hide()
            live.renderTwiceAndCheckCopies(kind)

            assertTrue(hidden.isCollected(), "The image is still held")
            renderUntilCollected(listOf(files.getValue(photoSize))) { live.render() }
          }
        }
      }

      test("${kind.title} drops a collected picture's file and keeps one compared by value") {
        val encoder = SizeEncoder()
        val shown = ShownImage()

        withSession(
          platform = encoder.platform,
          copies = kind.copies,
          content = {
            RemoteColumn {
              RemoteText("caption".rs)
              shown.onScreen?.let { ShowPicture(RemoteImageBitmap(it), PictureUse.Image) }
            }
          },
        ) { live ->
          val files = mutableMapOf<ImageSize, WeakReference<PngBytes>>()
          shown.showNewComparedByValue(narrowSize)
          live.renderRecording(files)
          val hidden = shown.showNew()
          live.renderRecording(files)
          shown.hide()
          live.renderTwiceAndCheckCopies(kind)

          assertTrue(hidden.isCollected(), "The image is still held")
          renderUntilCollected(listOf(files.getValue(photoSize))) { live.render() }
          assertNotNull(
            files.getValue(narrowSize).get(),
            "The file of the image compared by value is gone",
          )
        }
      }
    }
  }

/** Renders, and notes in [files] each file handed to the writer, without holding it. */
private fun BitmapSession.renderRecording(files: MutableMap<ImageSize, WeakReference<PngBytes>>) =
  renderInto { writer ->
    FileRecordingWriter(writer) { png, size -> files[size] = WeakReference(png) }
  }

/** A session copies only from a render into a document, into the next such render. */
private fun BitmapSession.renderTwiceAndCheckCopies(kind: SessionKind) {
  render()
  render()
  assertEquals(kind.copies, reusedComponentCount > 0, "copied")
}

private class DrawingFailure : RuntimeException("no drawing")

/** Shows a new image of this kind, which only the app's holder keeps. */
private fun ShownImage.showNew(kind: ComparedByReference): WeakReference<ImageBitmap> {
  val image = kind.wrap(ImageBitmap(photo.width, photo.height))
  show(image)
  return WeakReference(image)
}

/** An image that hands its calls to another and is compared by reference. */
private class DelegatingImage(pixels: ImageBitmap) : ImageBitmap by pixels

/** Its own hash code does not make it equal to anything else. */
private class HashOnlyImage(pixels: ImageBitmap) : ImageBitmap by pixels {
  override fun hashCode() = width
}

private val narrowSize = ImageSize(width = 1, height = photo.height)

/** Equal to every image of the same size. */
private class EqualBySize(private val size: ImageSize, pixels: ImageBitmap) :
  ImageBitmap by pixels {
  override fun equals(other: Any?) = other is EqualBySize && other.size == size

  override fun hashCode() = size.hashCode()
}

/** Shows a new image of [size] that others can be equal to, which only the app's holder keeps. */
private fun ShownImage.showNewComparedByValue(size: ImageSize) =
  show(EqualBySize(size, ImageBitmap(size.width, size.height)))

private enum class ComparedByReference(val title: String, val wrap: (ImageBitmap) -> ImageBitmap) {
  Delegating("delegates to another", ::DelegatingImage),
  HashOnly("overrides only hashCode", ::HashOnlyImage),
}

private enum class LastRender(val title: String) {
  Succeeds("the next renders"),
  Fails("the next renders, which fail"),
}
