package ee.schimke.composeai.rcplayer.desktop

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.editstream.RcRecordedInput
import ee.schimke.composeai.rcplayer.editstream.RcRecordingAnnotation
import ee.schimke.composeai.rcplayer.editstream.RcStreamRecording
import ee.schimke.composeai.rcplayer.editstream.RcStreamRecordingFormat
import java.awt.Rectangle
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.PrintStream
import java.nio.file.Files
import javax.imageio.ImageIO
import kotlin.test.assertContains
import kotlin.test.assertEquals
import kotlin.test.assertNotEquals
import kotlin.test.assertTrue

/** `--rcrec`: the demo recording, edited and drawn. */
val RcRecordingCommandsTest by testSuite {
  testFixture {
    object {
      val dir: File = Files.createTempDirectory("rcrec").toFile()

      val demo = File(dir, "demo.rcrec").apply { writeBytes(RcRecordingDemo.record()) }
    }
  } asContextForEach
    {
      test("the demo has a screen a dialog input and markers") {
        val recording = RcStreamRecording.read(demo.readBytes())
        assertTrue(recording.complete)
        val (screen, dialog) = recording.tracks
        assertEquals(2_800_000L, dialog.startMicros)
        assertEquals(4_300_000L, dialog.endMicros)
        assertEquals("1", dialog.meta[RcStreamRecordingFormat.META_Z])
        // The search was typed, and is withheld.
        assertTrue(screen.inputs.any { (it.value as? RcRecordedInput.Key)?.keyCode == 0 })
        assertEquals(
          listOf("Add to cart", "Checkout dialog", "Search"),
          recording.markers.map { it.value },
        )
        val (status, text) = runCommand("info", demo.path)
        assertEquals(0, status)
        assertContains(text, "track 2 \"Added to cart\": shown 00:02.80 to 00:04.30")
        assertContains(text, "5 withheld")
      }

      test("annotate adds notes in the source times") {
        val out = File(dir, "notes.rcrec")
        val (status, _) =
          runCommand(
            "annotate",
            demo.path,
            out.path,
            "--add",
            "kind=highlight",
            "at=0.3",
            "for=1",
            "rect=246,170,100,48",
            "text=Tap Add",
            "--add",
            "kind=blur",
            "at=3s",
            "rect=40,40,20,20",
            "track=2",
            "color=#ff0000",
            "--marker",
            "at=4000ms",
            "text=Checkout tapped",
          )
        assertEquals(0, status)
        val recording = RcStreamRecording.read(out.readBytes())
        val highlight = recording.annotations.single()
        assertEquals(300_000L, highlight.micros)
        assertEquals(RcRecordingAnnotation.HIGHLIGHT, highlight.value.kind)
        assertEquals("Tap Add", highlight.value.text)
        val blur = recording.tracks[1].annotations.single()
        // Two seconds by default, cut where the dialog ends.
        assertEquals(3_000_000L to 1_300_000L, blur.micros to blur.value.durationMicros)
        assertEquals(0xFFFF0000.toInt(), blur.value.color)
        assertContains(recording.markers.map { it.value }, "Checkout tapped")
      }

      test("a frame is the viewport with the dialog over the screen") {
        val recording = RcStreamRecording.read(demo.readBytes())
        RcRecordingRenderer(recording, RcRecordingOverlays(input = false, markers = false)).use {
          assertEquals(Rectangle(0, 0, 360, 640), it.canvas)
          val before = it.frame(2_700_000)
          val dialog = it.frame(3_000_000)
          assertEquals(360 to 640, before.width to before.height)
          // Inside the dialog's bounds (30,200 300×220) the frame changed; above it, nothing did.
          assertNotEquals(before.getRGB(60, 240), dialog.getRGB(60, 240))
          assertEquals(before.getRGB(180, 60), dialog.getRGB(180, 60))
        }
        RcRecordingRenderer(recording, viewport = Rectangle(0, 130, 360, 200)).use {
          val frame = it.frame(0)
          assertEquals(360 to 200, frame.width to frame.height)
        }
      }

      test("crop sheet and frames draw") {
        val cropped = File(dir, "crop.rcrec")
        assertEquals(
          0,
          runCommand("crop", demo.path, cropped.path, "0,130,360,330").first,
        )
        val sheet = File(dir, "sheet.png")
        assertEquals(
          0,
          runCommand(
              "sheet",
              cropped.path,
              sheet.path,
              "--frames",
              "4",
              "--width",
              "100",
            )
            .first,
        )
        val image = ImageIO.read(sheet)
        // Four 100-px-wide frames of the 360×330 viewport, in one row.
        assertEquals(4 * 112 + 12, image.width)
        val frames = File(dir, "frames/")
        assertEquals(
          0,
          runCommand("video", demo.path, frames.path + "/", "--fps", "2").first,
        )
        // 9.6 s at 2 fps: a frame every half second from 0.
        assertEquals(20, frames.listFiles()!!.count { it.name.endsWith(".png") })
      }

      test("split concat and slowmo") {
        val parts = File(dir, "parts")
        val (status, text) = runCommand("split", demo.path, parts.path)
        assertEquals(0, status)
        assertContains(text, "track-2-added-to-cart.rcrec")
        val dialog = RcStreamRecording.read(File(parts, "track-2-added-to-cart.rcrec").readBytes())
        assertEquals("Added to cart", dialog.meta[RcStreamRecordingFormat.META_TITLE])
        // Its 1.5 s on screen, from 0, and shown to the end: its last frame is not empty.
        assertEquals(1_500_000L, dialog.durationMicros)
        assertEquals(0L, dialog.tracks.single().startMicros)
        assertTrue(dialog.tracks.single().shownAt(1_500_000))
        // On its own, the dialog is drawn at its own size.
        RcRecordingRenderer(dialog).use { assertEquals(Rectangle(0, 0, 300, 220), it.canvas) }

        val joined = File(dir, "joined.rcrec")
        assertEquals(
          0,
          runCommand(
              "concat",
              joined.path,
              demo.path,
              "--gap",
              "0.5",
              File(parts, "track-1-shop.rcrec").path,
            )
            .first,
        )
        // 9.6 s, half a second, 9.6 s.
        assertEquals(19_700_000L, RcStreamRecording.read(joined.readBytes()).durationMicros)

        val slow = File(dir, "slow.rcrec")
        assertEquals(
          0,
          runCommand("slowmo", demo.path, slow.path, "0.5", "1", "4x").first,
        )
        // Half a second four times slower: 1.5 s longer.
        assertEquals(11_100_000L, RcStreamRecording.read(slow.readBytes()).durationMicros)
        assertEquals(
          2,
          runCommand("slowmo", demo.path, slow.path, "0.5", "1", "fast").first,
        )
      }

      test("extract writes each document shown") {
        val out = File(dir, "extract")
        val (status, text) = runCommand("extract", demo.path, "3.5", out.path)
        assertEquals(0, status)
        assertEquals(2, out.listFiles()!!.size)
        assertContains(text, "track-2-00.03.50.rc")
      }

      test("times read every way they are written") {
        assertEquals(1_500_000, parseTime("1.5"))
        assertEquals(1_500_000, parseTime("1.5s"))
        assertEquals(1_500_000, parseTime("1500ms"))
        assertEquals(61_500_000, parseTime("01:01.5"))
        assertEquals(
          2,
          runCommand("trim", demo.path, File(dir, "x").path, "soon").first,
        )
      }
    }
}

private fun runCommand(vararg args: String): Pair<Int, String> {
  val bytes = ByteArrayOutputStream()
  val previous = System.out
  System.setOut(PrintStream(bytes, true, Charsets.UTF_8))
  try {
    return rcrecCommand(args.toList()) to bytes.toString(Charsets.UTF_8)
  } finally {
    System.setOut(previous)
  }
}
