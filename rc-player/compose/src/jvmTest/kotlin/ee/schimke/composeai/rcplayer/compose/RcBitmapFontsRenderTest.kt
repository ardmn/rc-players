package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.unit.Density
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.edit.RcDisplay
import ee.schimke.composeai.rcplayer.edit.RcTargetProfiles
import ee.schimke.composeai.rcplayer.edit.adaptTo
import ee.schimke.composeai.rcplayer.edit.coreTextAsBitmapFonts
import ee.schimke.composeai.rcplayer.protocol.RcCanvasLayout
import ee.schimke.composeai.rcplayer.protocol.RcCoreText
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcDrawTextOnPath
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcPaintData
import ee.schimke.composeai.rcplayer.protocol.RcPathCommands
import ee.schimke.composeai.rcplayer.protocol.RcPathData
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextStyleProperty
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import java.io.File
import kotlin.math.abs
import kotlin.test.assertTrue
import kotlinx.coroutines.runBlocking
import org.jetbrains.skia.Bitmap
import org.jetbrains.skia.Color
import org.jetbrains.skia.EncodedImageFormat
import org.jetbrains.skia.Image
import org.jetbrains.skia.Surface

/**
 * `rc-player-edit`'s `coreTextAsBitmapFonts` held to what the text looked like as `CoreText`: the
 * typeface specimen, its texts in each requested face drawn from glyphs [RcComposeTextRasterizer]
 * drew, played by this player beside the original.
 *
 * With `-Prc.bitmapFonts.out=<dir>` it also writes the pair as a strip over a dark backdrop, the
 * evidence under `renders/rc-bitmap-fonts/`.
 */
val RcBitmapFontsRenderTest by testSuite {
  test("text drawn from a bitmap font looks as it did as core text") {
    val out = System.getProperty("rc.bitmapFonts.out")?.let(::File)?.apply { mkdirs() }
    val original = RcDocumentCodec.decode(File("$CORPUS/$SAMPLE.rc").readBytes())
    val converted =
      original.coreTextAsBitmapFonts(
        RcTargetProfiles.WEAR_WIDGETS,
        FAMILIES,
        rasterizer,
        RcDisplay(DENSITY),
      )
    assertTrue(converted.texts.isNotEmpty(), "no text was converted; skipped ${converted.skipped}")
    // What a player without the faces shows instead: the same texts in the default family. A face
    // the host lacks, not `sans-serif`, which a host may draw in a face of its own.
    val fallback =
      original.copy(
        operations =
          original.operations.map {
            if (it is RcTextData && it.text.startsWith("google:")) it.copy(text = MISSING_FACE)
            else it
          },
      )
    val before = render(original)
    val after = render(converted.document)
    val fellBack = render(fallback)
    val diff = (-SHIFT..SHIFT).minOf { differing(before, after, it) }
    val fallbackDiff = (-SHIFT..SHIFT).minOf { differing(before, fellBack, it) }
    out?.let { File(it, "$SAMPLE.png").writeBytes(strip(original, before, after, fellBack)) }
    // Glyphs on whole pixels move each edge up to half a pixel from where `CoreText` lays it out,
    // so the faces match by shape, not pixel for pixel: far closer than the default family.
    assertTrue(
      diff < MAX_DIFF && diff < fallbackDiff / 3,
      "bitmap-font texts differ from CoreText in $diff of pixels, the default family in $fallbackDiff",
    )
  }

  /**
   * The same specimen as the Android 16 launcher lays it out: its texts adapted to `TextLayout`,
   * then drawn from bitmap fonts, still look as they did, and none is left a `CoreText`.
   */
  test("a launcher text layout drawn from a bitmap font looks as it did") {
    val out = System.getProperty("rc.bitmapFonts.out")?.let(::File)?.apply { mkdirs() }
    val original = RcDocumentCodec.decode(File("$CORPUS/$SAMPLE.rc").readBytes())
    val launcher = original.adaptTo(RcTargetProfiles.WIDGETS_V6, approximateText = true).document
    assertTrue(launcher.operations.any { it is RcTextLayout }, "the launcher's text component")
    val converted =
      launcher.coreTextAsBitmapFonts(
        RcTargetProfiles.WIDGETS_V6,
        FAMILIES,
        rasterizer,
        RcDisplay(DENSITY),
      )
    assertTrue(converted.texts.isNotEmpty(), "no text was converted; skipped ${converted.skipped}")
    assertTrue(converted.document.operations.none { it is RcCoreText }, "a launcher reads none")
    val fallback =
      launcher.copy(
        operations =
          launcher.operations.map {
            if (it is RcTextData && it.text.startsWith("google:")) it.copy(text = MISSING_FACE)
            else it
          },
      )
    val before = render(launcher)
    val after = render(converted.document)
    val fellBack = render(fallback)
    val diff = (-SHIFT..SHIFT).minOf { differing(before, after, it) }
    val fallbackDiff = (-SHIFT..SHIFT).minOf { differing(before, fellBack, it) }
    out?.let {
      File(it, "$SAMPLE-launcher.png").writeBytes(strip(launcher, before, after, fellBack))
    }
    assertTrue(
      diff < MAX_DIFF && diff < fallbackDiff / 3,
      "bitmap-font texts differ from TextLayout in $diff of pixels, the default family in $fallbackDiff",
    )
  }

  /**
   * A face whose glyphs stand above its line (Roboto Flex's `Ǻ`, its acute over the ring) keeps
   * them whole from a bitmap font: the glyphs are drawn taller and set on one baseline, and the
   * text's slot is as tall as its ink, rather than cut at the line's top. The player clips the same
   * text laid out as `CoreText` to its line, so this draws more of it than the text did.
   */
  test("glyphs taller than their line are drawn whole") {
    val out = System.getProperty("rc.bitmapFonts.out")?.let(::File)?.apply { mkdirs() }
    fun word(family: String) =
      RcDocument(
        RcHeader(RcVersion(1, 1, 0)),
        listOf(
          RcTextData(50, family),
          RcTextData(42, "Ǻ Å A"),
          RcRootLayout(-1),
          RcLayoutContent(-2),
          RcCoreText(
            42,
            listOf(
              RcTextStyleProperty.IntValue(1, -7),
              RcTextStyleProperty.IntValue(3, 0xffffffff.toInt()),
              RcTextStyleProperty.FloatValue(5, f(64f)),
              RcTextStyleProperty.IntValue(8, 50),
            ),
          ),
          RcLayoutContent(-107),
        ) + List(4) { RcNoArg(RcOpcodes.CONTAINER_END) },
      )
    val original = word("Roboto Flex")
    val converted =
      original.coreTextAsBitmapFonts(
        RcTargetProfiles.ANDROIDX,
        setOf("Roboto Flex"),
        rasterizer,
        RcDisplay(DENSITY),
      )
    assertTrue(converted.texts.isNotEmpty(), "skipped ${converted.skipped}")
    val before = render(original)
    val after = render(converted.document)
    val fellBack = render(word("serif"))
    out?.let { File(it, "tall-glyphs.png").writeBytes(strip(original, before, after, fellBack)) }
    // Cut at the line, the accent and ring are missing: the glyphs' ink is that much shorter.
    assertTrue(
      inkHeight(after) >= inkHeight(before) + MIN_OVERFLOW,
      "ink ${inkHeight(after)} rows tall from a bitmap font, ${inkHeight(before)} as CoreText",
    )
  }

  test("text on a path drawn from a bitmap font looks as it did as text") {
    val out = System.getProperty("rc.bitmapFonts.out")?.let(::File)?.apply { mkdirs() }
    fun bezel(family: String) =
      RcDocument(
        RcHeader(RcVersion(1, 1, 0)),
        listOf(
          RcTextData(50, family),
          RcTextData(42, "ORBITRON 12:30"),
          RcPathData(
            70,
            listOf(
              command(RcPathCommands.MOVE),
              f(24f),
              f(200f),
              command(RcPathCommands.CUBIC),
              f(24f),
              f(200f),
              f(24f),
              f(40f),
              f(232f),
              f(40f),
              f(232f),
              f(200f),
            ),
          ),
          // In a canvas, as a watch face's bezel lettering would be.
          RcRootLayout(-1),
          RcLayoutContent(-2),
          RcCanvasLayout(-3, -1),
          RcWidthModifier(RcDimensionType.FILL, f(0f)),
          RcHeightModifier(RcDimensionType.FILL, f(0f)),
          RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
          RcPaintData(listOf(16, 50, 1, f(22f).bits, 4, 0xffffffff.toInt())),
          RcDrawTextOnPath(42, 70, f(30f), f(0f)),
        ) + List(4) { RcNoArg(RcOpcodes.CONTAINER_END) },
      )
    val original = bezel("google:Orbitron")
    val converted =
      original.coreTextAsBitmapFonts(RcTargetProfiles.ANDROIDX, setOf("Orbitron"), rasterizer)
    assertTrue(converted.texts.singleOrNull()?.onPath == true, "skipped ${converted.skippedOnPath}")
    val before = render(original)
    val after = render(converted.document)
    val fellBack = render(bezel("sans-serif"))
    out?.let { File(it, "bezel.png").writeBytes(strip(original, before, after, fellBack)) }
    // Glyphs turned along a curve put every edge pixel somewhere else at a fraction of a pixel's
    // offset, so compare where the ink falls: where the run starts and ends, and its middle. This
    // player rounds each glyph's advance on a path up to a pixel where AndroidX doesn't, which the
    // conversion follows, so a run of 14 may end a few pixels apart.
    val ink = Ink(before)
    val drawn = Ink(after)
    val fallback = Ink(fellBack)
    assertTrue(
      ink.near(drawn, RUN_TOLERANCE) && !ink.near(fallback, RUN_TOLERANCE),
      "ink $ink, from a bitmap font $drawn, in the default family $fallback",
    )
  }
}

/** Where a frame's bright ink is: its horizontal extent and its centre. */
private data class Ink(val left: Int, val right: Int, val x: Float, val y: Float) {
  fun near(other: Ink, tolerance: Float): Boolean =
    abs(left - other.left) <= tolerance &&
      abs(right - other.right) <= tolerance &&
      abs(x - other.x) <= tolerance / 2 &&
      abs(y - other.y) <= tolerance / 2

  companion object {
    operator fun invoke(bitmap: Bitmap): Ink {
      var left = Int.MAX_VALUE
      var right = Int.MIN_VALUE
      var sumX = 0L
      var sumY = 0L
      var count = 0
      for (y in 0 until bitmap.height) {
        for (x in 0 until bitmap.width) {
          val c = bitmap.getColor(x, y)
          if ((c ushr 24 and 0xff) > 150 && (c and 0xff) > 150) {
            left = minOf(left, x)
            right = maxOf(right, x)
            sumX += x
            sumY += y
            count++
          }
        }
      }
      return Ink(left, right, sumX.toFloat() / count, sumY.toFloat() / count)
    }
  }
}

private const val DENSITY = 2f

private const val GAP = 12

private const val TOLERANCE = 16

/** Pixels a run's ends may lie apart, and half that for its middle. */
private const val RUN_TOLERANCE = 8f

private const val SHIFT = 3

/** Rows of `Ǻ` above Roboto Flex's line at 64px, density 2, less a margin. */
private const val MIN_OVERFLOW = 10

private const val MAX_DIFF = 0.06

private const val CORPUS = "../../scripts/rc-catalog-corpus/corpus"

private const val FONTS = "../../rc-player/wasm/dist-assets/fonts"

private const val SAMPLE = "typeface-specimen__ideal__default__compact"

/**
 * The specimen's faces but its script, Lobster Two: a joined face loses its joins and swashes drawn
 * a glyph at a time, as [coreTextAsBitmapFonts] says.
 */
private val FAMILIES = setOf("Orbitron", "Space Grotesk", "JetBrains Mono")

/** A face no host supplies, so the player draws it in Compose's default family. */
private const val MISSING_FACE = "google:Not A Face"

private val typefaces = runBlocking {
  RcManifestTypefaceLoader { url -> File(url).readBytes() }.load(FONTS)
}

private val rasterizer = RcComposeTextRasterizer(typefaces)

/** How many rows [bitmap]'s bright ink spans, top to bottom. */
private fun inkHeight(bitmap: Bitmap): Int {
  val rows =
    (0 until bitmap.height).filter { y ->
      (0 until bitmap.width).any { x -> Color.getR(bitmap.getColor(x, y)) > 128 }
    }
  return if (rows.isEmpty()) 0 else rows.last() - rows.first() + 1
}

private fun f(value: Float) = RcFloatWord.literal(value)

private fun command(id: Int) = RcFloatWord(0xff800000.toInt() or id)

/**
 * The share of pixels whose channels differ by more than [TOLERANCE], with [b] read [dx] pixels
 * along: glyphs a bitmap font places on whole pixels, where `CoreText` lays the line out from its
 * own origin, which this player puts a few pixels apart.
 */
private fun differing(a: Bitmap, b: Bitmap, dx: Int): Double {
  var count = 0
  for (y in 0 until a.height) {
    for (x in maxOf(0, -dx) until minOf(a.width, a.width - dx)) {
      val p = a.getColor(x, y)
      val q = b.getColor(x + dx, y)
      if ((0..24 step 8).any { abs((p ushr it and 0xff) - (q ushr it and 0xff)) > TOLERANCE }) {
        count++
      }
    }
  }
  return count.toDouble() / (a.width * a.height)
}

private fun render(document: RcDocument): Bitmap {
  val width = document.header.width
  val height = document.header.height
  val scene =
    ImageComposeScene(width, height, density = Density(DENSITY)) {
      RcComposePlayer(document, typefaces = typefaces)
    }
  return try {
    Bitmap().apply {
      allocN32Pixels(width, height)
      assertTrue(scene.render(0L).readPixels(this))
    }
  } finally {
    scene.close()
  }
}

private fun strip(document: RcDocument, vararg frames: Bitmap): ByteArray {
  val width = document.header.width
  val surface =
    Surface.makeRasterN32Premul(
      width * frames.size + GAP * (frames.size - 1),
      document.header.height,
    )
  surface.canvas.clear(Color.makeRGB(40, 40, 48))
  frames.forEachIndexed { index, frame ->
    surface.canvas.drawImage(Image.makeFromBitmap(frame), (index * (width + GAP)).toFloat(), 0f)
  }
  return surface.makeImageSnapshot().encodeToData(EncodedImageFormat.PNG)!!.bytes
}
