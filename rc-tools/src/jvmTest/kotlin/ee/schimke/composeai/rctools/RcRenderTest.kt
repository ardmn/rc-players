package ee.schimke.composeai.rctools

import de.infix.testBalloon.framework.core.testSuite
import java.awt.image.BufferedImage
import javax.imageio.ImageIO
import kotlin.test.assertContains
import kotlin.test.assertEquals
import kotlin.test.assertNotEquals

/** A rectangle of a color, 100 by 50 in a document of 200 by 100. */
private fun square(argb: Int): ByteArray =
  document(
    """{"op":"PaintData","words":[4,$argb]}""",
    """{"op":"DrawRect","first":0,"second":0,"third":100,"fourth":50}""",
  )

private val GREEN by lazy { square(-16711936) }

private fun FakeIo.render(vararg arguments: String): Int =
  run("rcrender", arguments.toList(), this, listOf(RCRENDER))

private fun picture(document: ByteArray, vararg arguments: String): BufferedImage {
  val io = FakeIo("card.rc" to document)
  assertEquals(0, io.render("-l", *arguments, "card.rc"), io.errors.value)
  return ImageIO.read(io.output.inputStream())
}

private val BufferedImage.size: Pair<Int, Int>
  get() = width to height

/** How much of the row at 20 is drawn on. */
private fun drawnWidth(document: ByteArray, vararg arguments: String): Int =
  picture(document, *arguments).let { image -> (0 until 200).count { image.getRGB(it, 20) != 0 } }

val RcRenderTest by testSuite {
  test("a document is drawn at the size in its header") {
    val image = picture(GREEN)
    assertEquals(200 to 100, image.size)
    assertEquals(listOf(0xff00ff00.toInt(), 0), listOf(image.getRGB(98, 48), image.getRGB(102, 52)))
  }

  test("-s draws it larger, and -g in another space") {
    val twice = picture(GREEN, "-s", "2")
    assertEquals(400 to 200, twice.size)
    assertEquals(
      listOf(0xff00ff00.toInt(), 0),
      listOf(twice.getRGB(198, 98), twice.getRGB(202, 102)),
    )
    assertEquals(300 to 160, picture(CARD, "-g", "300x160").size)
  }

  test("a version of a recording is what was shown then") {
    val blue = square(-16776961)
    val film = ok("rctar", "-c", input = GREEN + blue).bytes
    val io = FakeIo("s.rcrec" to film, "blue.rc" to blue)
    assertEquals(0, io.render("-l", "-C", "out", "s.rcrec@0", "s.rcrec@1.5", "blue.rc"))
    val drawn = io.files.getValue("out/blue.png").toList()
    assertEquals(drawn, io.files.getValue("out/s.rcrec@1.5.png").toList())
    assertNotEquals(drawn, io.files.getValue("out/s.rcrec@0.png").toList())
  }

  test("-t is the time a document reads") {
    // A rectangle as wide as the seconds of the minute.
    val clock =
      document(
        """{"op":"FloatExpression","id":42,"expression":["@2",60,":mod"],"animation":null}""",
        """{"op":"PaintData","words":[4,-16711936]}""",
        """{"op":"DrawRect","first":0,"second":0,"third":"@42","fourth":50}""",
      )
    assertEquals(30, drawnWidth(clock, "-t", "2026-12-27T10:09:30"))
    assertEquals(33, drawnWidth(clock, "-t", "10:09:33"))
  }

  test("-a is how long animations have run") {
    // A rectangle that grows by 40 a second.
    val growing =
      document(
        """{"op":"FloatExpression","id":42,"expression":["@30",40,":mul"],"animation":null}""",
        """{"op":"PaintData","words":[4,-16711936]}""",
        """{"op":"DrawRect","first":0,"second":0,"third":"@42","fourth":50}""",
      )
    assertEquals(listOf(0, 100), listOf(drawnWidth(growing), drawnWidth(growing, "-a", "2.5")))
  }

  test("what is no document, or no size, is a mistake") {
    val io = FakeIo("card.rc" to CARD, "note.rc" to "hello".encodeToByteArray())
    assertEquals(2, io.render("-l", "note.rc"))
    assertEquals(2, io.render("-l", "-g", "wide", "card.rc"))
    assertEquals(2, io.render("-l", "-t", "noon", "card.rc"))
    assertEquals(2, io.render("-l", "card.rc", "card.rc"))
    assertContains(io.errors.value, "-C for a directory")
    assertEquals(2, io.render("-l", "-C", "out", "card.rc", "more/card.rc"))
    assertContains(io.errors.value, "more than one of them would be card.png")
    assertEquals(1, io.render("-l", "-g", "99999x99999", "card.rc"))
    assertContains(io.errors.value, "too large")
    assertEquals(0, io.output.size)
  }
}
