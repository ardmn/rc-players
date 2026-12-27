package ee.schimke.composeai.rccreation.bridge

import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.snapshots.Snapshot
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.common.PngBytes
import ee.schimke.composeai.rccreation.common.RemoteWriter
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.state.RemoteImageBitmap
import ee.schimke.composeai.rccreation.compose.state.rs
import kotlin.test.assertSame
import kotlin.test.assertTrue

val RemoteDocumentSessionBitmapReuseTest by
  testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    for (source in listOf(PictureSource.Plain, PictureSource.Png)) {
      test("${source.title} is hashed once for all its uses and renders") {
        val encoder = FakeEncoder()
        val bitmap = encoder.bitmapOf(photo)
        val label = mutableStateOf("one")
        val files = mutableListOf<PngBytes>()

        withSession(
          platform = encoder.platform,
          copies = false,
          content = {
            val picture = remember { source.remoteBitmapOf(bitmap) }
            RemoteColumn {
              repeat(2) { part ->
                key(part) {
                  RemoteText(label.value.rs)
                  ShowPicture(picture, PictureUse.Image)
                }
              }
            }
          },
        ) { live ->
          live.renderInto { FileRecordingWriter(it, files) }
          Snapshot.withMutableSnapshot { label.value = "two" }
          live.renderInto { FileRecordingWriter(it, files) }
        }

        assertTrue(files.size > 1, "written once")
        files.forEach { assertSame(files.first(), it) }
      }
    }

    for (source in PictureSource.entries) {
      for (use in PictureUse.entries) {
        test("copying ${source.title} of ${use.title} beside a changed text writes the same") {
          val encoder = FakeEncoder()
          val bitmap = encoder.bitmapOf(photo)
          val label = mutableStateOf("one")
          val names = if (source == PictureSource.Named) listOf(PICTURE_NAME) else emptyList()

          withBothSessions(
            platform = encoder.platform,
            content = {
              RemoteColumn {
                key(0) { RemoteText(label.value.rs) }
                key(1) { RemoteColumn { ShowPicture(source.remoteBitmap(bitmap), use) } }
              }
            },
          ) { both ->
            assertPictures(both.render(), listOf(photo), names)
            for (text in listOf("two", "three")) {
              Snapshot.withMutableSnapshot { label.value = text }
              assertPictures(both.render(), listOf(photo), names)
              assertTrue(both.copying.reusedComponentCount > 0, "nothing copied at $text")
            }
          }
        }
      }
    }

    for (use in PictureUse.entries) {
      test("copying one picture of ${use.title} in two components writes the same") {
        val encoder = FakeEncoder()
        val shared = encoder.bitmapOf(photo)
        val other = encoder.bitmapOf(badge)
        val caption = mutableStateOf("first")
        val firstPicture = mutableStateOf(shared)
        val showsFirst = mutableStateOf(true)

        withBothSessions(
          platform = encoder.platform,
          content = {
            RemoteColumn {
              if (showsFirst.value) {
                key(1) {
                  RemoteColumn {
                    RemoteText(caption.value.rs)
                    ShowPicture(RemoteImageBitmap(firstPicture.value), use)
                  }
                }
              }
              key(2) { RemoteColumn { ShowPicture(RemoteImageBitmap(shared), use) } }
            }
          },
        ) { both ->
          assertPictures(both.render(), listOf(photo), drawings = 2)
          Snapshot.withMutableSnapshot { caption.value = "changed" }
          assertPictures(both.render(), listOf(photo), drawings = 2)
          assertTrue(both.copying.reusedComponentCount > 0, "nothing copied")
          Snapshot.withMutableSnapshot { firstPicture.value = other }
          assertPictures(both.render(), listOf(photo, badge))
          Snapshot.withMutableSnapshot { firstPicture.value = shared }
          assertPictures(both.render(), listOf(photo), drawings = 2)
          Snapshot.withMutableSnapshot { showsFirst.value = false }
          assertPictures(both.render(), listOf(photo))
        }
      }
    }
  }

/** Writes into [writer] and adds each picture's file to [files]. */
private class FileRecordingWriter(
  private val writer: RemoteWriter,
  private val files: MutableList<PngBytes>,
) : RemoteWriter by writer {
  override fun addBitmapPng(png: PngBytes, width: Int, height: Int): Int {
    files += png
    return writer.addBitmapPng(png, width, height)
  }
}
