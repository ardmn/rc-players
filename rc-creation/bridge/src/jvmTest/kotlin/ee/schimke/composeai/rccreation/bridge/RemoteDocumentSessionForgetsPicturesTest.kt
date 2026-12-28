package ee.schimke.composeai.rccreation.bridge

import androidx.compose.runtime.Composable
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
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxSize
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

private const val FAILED_RENDERS = 3

val RemoteDocumentSessionForgetsPicturesTest by
  testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    for (kind in SessionKind.entries) {
      for (source in ShownAs.entries) {
        test("${kind.title} lets a hidden picture from ${source.title} be collected") {
          val encoder = SizeEncoder()
          val shown = ShownImage()

          withSession(
            platform = encoder.platform,
            copies = kind.copies,
            content = {
              RemoteColumn {
                RemoteText("caption".rs)
                shown.onScreen?.let { source.Show(it) }
              }
            },
          ) { live ->
            val image = shown.showNew()
            assertPictures(live.render(), listOf(encoder.pictureOf(photoSize)), source.names)
            shown.hide()
            live.render()

            assertTrue(image.isCollected(), "The image is still held")
          }
        }
      }

      for (lastRender in LastRender.entries) {
        test("${kind.title} drops the files of collected pictures in ${lastRender.title}") {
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
            val living = ImageBitmap(photo.width, photo.height)
            shown.show(living)
            live.renderRecording(files)
            // The app holds them all, so that they are collected together, before one render.
            val images = MutableList(COLLECTED_PICTURES) { ImageBitmap(it + 1, photo.height) }
            val collected = images.map { WeakReference(it) }
            images.forEach {
              shown.show(it)
              live.renderRecording(files)
            }
            shown.hide()
            live.renderRecording(files)
            assertEquals(COLLECTED_PICTURES + 1, files.size, "files written")

            images.clear()
            assertEquals(0, collected.count { !it.isCollected() }, "images are still held")
            collectGarbage()
            when (lastRender) {
              LastRender.Succeeds -> live.renderRecording(files)
              LastRender.Fails -> {
                encoder.broken = true
                shown.showNew(ImageSize(COLLECTED_PICTURES + 1, photo.height))
                assertFailsWith<EncoderFailure> { live.renderRecording(files) }
              }
            }

            val dropped = files.filterKeys { it != photoSize }.values
            assertEquals(0, dropped.count { !it.isCollected() }, "files are still held")
            collectGarbage()
            assertNotNull(files.getValue(photoSize).get(), "The living image's file is gone")
            Reference.reachabilityFence(living)
          }
        }
      }

      test("${kind.title} forgets a hidden image that delegates to another") {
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
          val image = shown.showNewDelegating()
          live.renderRecording(files)
          shown.hide()
          live.renderRecording(files)

          assertTrue(image.isCollected(), "The image is still held")
          collectGarbage()
          live.renderRecording(files)
          assertTrue(files.getValue(photoSize).isCollected(), "The file is still held")
        }
      }

      test("${kind.title} asks once for a picture with no file and lets it be collected") {
        val encoder = SizeEncoder(returnsNull = true)
        val shown = ShownImage()
        val label = mutableStateOf("one")

        withSession(
          platform = encoder.platform,
          copies = kind.copies,
          content = {
            RemoteColumn {
              RemoteText(label.value.rs)
              shown.onScreen?.let { ShowPicture(RemoteImageBitmap(it), PictureUse.Image) }
            }
          },
        ) { live ->
          val image = shown.showNew()
          assertPictures(live.render(), emptyList(), dropped = 1)
          collectGarbage()
          Snapshot.withMutableSnapshot { label.value = "two" }
          assertPictures(live.render(), emptyList(), dropped = 1)
          assertEquals(mapOf(photoSize to 1), encoder.calls)
          shown.hide()
          live.render()

          assertTrue(image.isCollected(), "The image is still held")
        }
      }

      test("${kind.title} keeps no picture of renders that failed and completes the next") {
        val encoder = SizeEncoder()
        val shown = ShownImage()

        withSession(
          platform = encoder.platform,
          copies = kind.copies,
          content = {
            shown.onScreen?.let { ShowPicture(RemoteImageBitmap(it), PictureUse.Image) }
          },
        ) { live ->
          encoder.broken = true
          val failed =
            List(FAILED_RENDERS) { render ->
              val image = shown.showNew(ImageSize(render + 1, photo.height))
              assertFailsWith<EncoderFailure> { live.render() }
              image
            }
          encoder.broken = false
          shown.hide()
          shown.showNew()

          assertPictures(live.render(), listOf(encoder.pictureOf(photoSize)))
          assertEquals(0, failed.count { !it.isCollected() }, "images are still held")
        }
      }
    }
  }

/** Renders, and notes in [files] each file handed to the writer, without holding it. */
private fun BitmapSession.renderRecording(files: MutableMap<ImageSize, WeakReference<PngBytes>>) =
  renderInto { writer ->
    FileRecordingWriter(writer) { png, size -> files[size] = WeakReference(png) }
  }

/** Shows a new [DelegatingImage], which only the app's holder keeps. */
private fun ShownImage.showNewDelegating(): WeakReference<ImageBitmap> {
  val image = DelegatingImage(ImageBitmap(photo.width, photo.height))
  show(image)
  return WeakReference<ImageBitmap>(image)
}

/** An image that hands its calls to another and is compared by reference. */
private class DelegatingImage(pixels: ImageBitmap) : ImageBitmap by pixels

private enum class LastRender(val title: String) {
  Succeeds("the next render"),
  Fails("the next render, which fails"),
}

private enum class ShownAs(val title: String, private val source: PictureSource?) {
  Plain("an ImageBitmap", PictureSource.Plain),
  Named("a named ImageBitmap", PictureSource.Named),
  Mutable("a mutable ImageBitmap", PictureSource.Mutable),
  DrawLambda("an ImageBitmap made in a draw lambda", source = null);

  /** The image variables of a document that shows the picture. */
  val names: List<String>
    get() = if (source == PictureSource.Named) listOf(PICTURE_NAME) else emptyList()

  @Composable
  fun Show(image: ImageBitmap) {
    if (source == null) {
      RemoteCanvas(modifier = RemoteModifier.fillMaxSize()) {
        drawImage(RemoteImageBitmap(image))
      }
    } else {
      ShowPicture(source.remoteBitmap(image), PictureUse.Image)
    }
  }
}
