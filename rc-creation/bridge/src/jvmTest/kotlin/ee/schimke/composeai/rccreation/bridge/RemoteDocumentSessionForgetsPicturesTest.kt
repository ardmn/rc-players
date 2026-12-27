package ee.schimke.composeai.rccreation.bridge

import androidx.compose.runtime.Composable
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.ui.graphics.ImageBitmap
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.compose.layout.RemoteCanvas
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxSize
import ee.schimke.composeai.rccreation.compose.state.RemoteImageBitmap
import ee.schimke.composeai.rccreation.compose.state.rs
import java.lang.management.ManagementFactory
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue

private const val MANY_PICTURES = 40

/** Room for the last render's own picture and for what else the JVM keeps. */
private const val FEW_PICTURES = 5

private const val FAILED_RENDERS = 3

val RemoteDocumentSessionForgetsPicturesTest by
  testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    for (kind in SessionKind.entries) {
      for (source in ShownAs.entries) {
        test("${kind.title} lets a hidden picture from ${source.title} be collected") {
          val encoder = SizeEncoder()
          val shown = shownImage()

          withSession(
            platform = encoder.platform,
            copies = kind.copies,
            content = {
              RemoteColumn {
                RemoteText("caption".rs)
                shown.value?.let { source.Show(it) }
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
          val encoder = SizeEncoder(pngBytes = PICTURE_BYTES)
          val shown = shownImage()
          val label = mutableStateOf("one")

          withSession(
            platform = encoder.platform,
            copies = kind.copies,
            content = {
              RemoteColumn {
                RemoteText(label.value.rs)
                shown.value?.let { ShowPicture(RemoteImageBitmap(it), PictureUse.Image) }
              }
            },
          ) { live ->
            // Loads the classes before the heap is measured.
            shown.showNew()
            live.render()
            shown.hide()
            live.render()
            val before = usedHeapBytes()

            // The app holds them all, so that they are collected together, before one render.
            val images = MutableList(MANY_PICTURES) { ImageBitmap(it + 1, photo.height) }
            images.forEach {
              shown.show(it)
              live.render()
            }
            images.clear()
            shown.hide()
            collectGarbage()
            when (lastRender) {
              LastRender.Succeeds -> live.render()
              LastRender.Fails -> {
                encoder.broken = true
                shown.showNew(ImageSize(MANY_PICTURES + 1, photo.height))
                assertFailsWith<EncoderFailure> { live.render() }
              }
            }

            val grown = usedHeapBytes() - before
            assertTrue(grown < FEW_PICTURES * PICTURE_BYTES, "$grown more bytes are held")
          }
        }
      }

      test("${kind.title} asks once for a picture with no file and lets it be collected") {
        val encoder = SizeEncoder(returnsNull = true)
        val shown = shownImage()
        val label = mutableStateOf("one")

        withSession(
          platform = encoder.platform,
          copies = kind.copies,
          content = {
            RemoteColumn {
              RemoteText(label.value.rs)
              shown.value?.let { ShowPicture(RemoteImageBitmap(it), PictureUse.Image) }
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
        val shown = shownImage()

        withSession(
          platform = encoder.platform,
          copies = kind.copies,
          content = {
            shown.value?.let { ShowPicture(RemoteImageBitmap(it), PictureUse.Image) }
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

private fun usedHeapBytes(): Long {
  collectGarbage()
  return ManagementFactory.getMemoryMXBean().heapMemoryUsage.used
}
