package ee.schimke.composeai.rcplayer.compose

import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.unit.Density
import ee.schimke.composeai.rcplayer.protocol.RcBitmapData
import ee.schimke.composeai.rcplayer.protocol.RcBitmapFontData
import ee.schimke.composeai.rcplayer.protocol.RcBitmapFontGlyph
import ee.schimke.composeai.rcplayer.protocol.RcCanvasLayout
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDraw4
import ee.schimke.composeai.rcplayer.protocol.RcDrawBitmapFontTextRun
import ee.schimke.composeai.rcplayer.protocol.RcDrawTextAnchored
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcFontData
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcLoopOperation
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaintData
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcSoundData
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import org.jetbrains.skia.Bitmap

// AndroidX's embedded-player loop tests on the Compose player; each test names its source.
class RcLoopRenderTest {
  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-player-compose/src/test/java/androidx/compose/remote/player/compose/embedded/RcPlayerLoopTest.kt (setup_registersTextDataInDocumentLevelLoop).
  @Test
  fun aTextDeclaredInADocumentLevelLoopIsRegisteredAndDrawn() {
    val document = document(redTextPaint(), *textLoop())

    val registered = RcPlayerState(document).text(TEXT_ID)
    val ink = redPixels(render(document))

    assertEquals(LOOP_TEXT, registered)
    assertTrue(ink > MIN_TEXT_INK, "red text pixels drawn by the loop: $ink")
  }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-player-compose/src/test/java/androidx/compose/remote/player/compose/embedded/RcPlayerLoopTest.kt (setup_registersTextDataInCanvasStreamLoop).
  @Test
  fun aTextDeclaredInACanvasStreamLoopIsRegisteredAndDrawn() {
    val document = canvasDocument(redTextPaint(), *textLoop())

    val registered = RcPlayerState(document).text(TEXT_ID)
    val ink = redPixels(render(document))

    assertEquals(LOOP_TEXT, registered)
    assertTrue(ink > MIN_TEXT_INK, "red text pixels drawn by the loop: $ink")
  }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-player-compose/src/test/java/androidx/compose/remote/player/compose/embedded/RcPlayerLoopTest.kt (setup_registersFontAndBitmapFontInLoops).
  @Test
  fun aFontAndABitmapFontDeclaredInALoopAreRegistered() {
    val document =
      document(
        redPixelBitmap(GLYPH_BITMAP_ID),
        RcTextData(TEXT_ID, GLYPH),
        loop(from = 0f, step = 1f, until = LOOP_UNTIL),
        RcFontData(FONT_ID, FONT_TYPE_DEFAULT, DUMMY_FONT_BYTES),
        RcBitmapFontData(BITMAP_FONT_ID, listOf(glyphOf(GLYPH_BITMAP_ID))),
        END,
        RcDrawBitmapFontTextRun(
          TEXT_ID,
          BITMAP_FONT_ID,
          start = 0,
          end = WHOLE_TEXT,
          literal(GLYPH_RUN_X),
          literal(GLYPH_RUN_Y),
        ),
      )

    val fonts = RcDocumentFonts.of(document)
    val glyphInk = redPixels(render(document))

    assertTrue(FONT_ID in fonts, "font registered from a loop body")
    assertTrue(glyphInk > 0, "bitmap font registered from a loop body")
  }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-player-compose/src/test/java/androidx/compose/remote/player/compose/embedded/RcPlayerLoopTest.kt (setup_loadsSoundInLoopOnce_notPerIterationOrFrame).
  @Test
  fun aSoundInALoopLoadsOnceNotPerPassOrFrame() {
    val document =
      canvasDocument(
        redPaint(),
        loop(from = 0f, step = 1f, until = SOUND_LOOP_UNTIL),
        RcSoundData(SOUND_ID, DUMMY_SOUND_BYTES),
        rect(0f, 0f, SQUARE_SIDE, SQUARE_SIDE),
        END,
      )
    val loaded = mutableListOf<Int>()
    val host =
      object : RcSoundHost {
        override fun loadSound(soundId: Int, data: ByteArray) {
          loaded += soundId
        }

        override fun playSound(soundId: Int) {}
      }

    val lastFrame =
      renderFrames(document, FRAMES) {
        CompositionLocalProvider(LocalRcSoundHost provides host) { RcComposePlayer(document) }
      }

    assertEquals(listOf(SOUND_ID), loaded)
    assertEquals(RED, lastFrame.getColor(INSIDE_SQUARE, INSIDE_SQUARE))
  }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-player-compose/src/test/java/androidx/compose/remote/player/compose/embedded/RcPlayerLoopTest.kt (staticLoopDocument_noPerFrameStateWrites).
  @Test
  fun aStaticLoopDocumentAsksForNoFrames() {
    val document =
      canvasDocument(
        redTextPaint(),
        loop(from = 0f, step = 1f, until = STATIC_LOOP_UNTIL),
        RcTextData(TEXT_ID, LOOP_TEXT),
        drawText(),
        rect(0f, 0f, SQUARE_SIDE, SQUARE_SIDE),
        END,
      )
    val scene = scene { RcComposePlayer(document) }

    try {
      var time = 0L
      scene.render(time).close()
      val invalidatedFrames =
        (1..FRAMES).count {
          time += FRAME_NANOS
          scene.render(time).close()
          scene.hasInvalidations()
        }
      val bitmap = Bitmap().apply { allocN32Pixels(SIDE, SIDE) }
      check(scene.render(time).readPixels(bitmap))

      assertEquals(0, invalidatedFrames)
      assertEquals(RED, bitmap.getColor(INSIDE_SQUARE, INSIDE_SQUARE))
    } finally {
      scene.close()
    }
  }

  // Replaces
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-player-compose/src/test/java/androidx/compose/remote/player/compose/embedded/RcPlayerLoopTest.kt (countdownLoop_*): LoopOperation.paint's
  // `i < until` (LoopOperation.java:125) runs no pass for any of them.
  @Test
  fun aLoopSteppingDownFromAboveItsEndDrawsNothing() {
    val countdowns =
      listOf(
        LoopBounds(from = COUNTDOWN_FROM, step = -1f, until = 0f),
        LoopBounds(from = 1f, step = FRACTIONAL_COUNTDOWN_STEP, until = 0f),
        LoopBounds(from = STUCK_COUNTDOWN_FROM, step = -1f, until = 0f),
      )

    for (bounds in countdowns) {
      val body = arrayOf(redPaint(), bounds.loop(), rect(0f, 0f, SQUARE_SIDE, SQUARE_SIDE), END)

      assertEquals(0, redPixels(render(document(*body))), "document level, $bounds")
      assertEquals(0, redPixels(render(canvasDocument(*body))), "canvas stream, $bounds")
    }
  }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-player-compose/src/test/java/androidx/compose/remote/player/compose/embedded/RcPlayerLoopTest.kt (loop_withBoundsRunningAwayFromUntil_drawsNothing), its (5, 1, 0) case.
  @Test
  fun aLoopCountingUpFromAboveItsEndDrawsNothing() {
    val document =
      document(
        RcFloatConstant(FROM_ID, literal(COUNTDOWN_FROM)),
        RcFloatConstant(STEP_ID, literal(1f)),
        RcFloatConstant(UNTIL_ID, literal(0f)),
        redPaint(),
        RcLoopOperation(
          0,
          rcFloatReference(FROM_ID),
          rcFloatReference(STEP_ID),
          rcFloatReference(UNTIL_ID),
        ),
        rect(0f, 0f, SQUARE_SIDE, SQUARE_SIDE),
        END,
      )

    val ink = redPixels(render(document))

    assertEquals(0, ink)
  }

  /** A loop's literal bounds. */
  private data class LoopBounds(val from: Float, val step: Float, val until: Float) {
    fun loop() = loop(from, step, until)
  }

  /** A [SIDE]-square document drawing [operations] at the top level. */
  private fun document(vararg operations: RcOperation) =
    RcDocument(
      RcHeader(RcVersion(1, 0, 0), legacyWidth = SIDE, legacyHeight = SIDE, modern = false),
      operations.toList(),
    )

  /** A [SIDE]-square document whose root canvas's draw stream holds [operations]. */
  private fun canvasDocument(vararg operations: RcOperation) =
    document(
      RcRootLayout(ROOT_ID),
      RcLayoutContent(CONTENT_ID),
      RcCanvasLayout(CANVAS_ID, NO_ANIMATION),
      RcWidthModifier(RcDimensionType.EXACT, literal(SIDE.toFloat())),
      RcHeightModifier(RcDimensionType.EXACT, literal(SIDE.toFloat())),
      RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
      *operations,
      END,
      END,
      END,
      END,
    )

  /** `RcPlayerLoopTest`'s text loop: three passes drawing [LOOP_TEXT], declared in the body. */
  private fun textLoop() =
    arrayOf(
      loop(from = 0f, step = 1f, until = LOOP_UNTIL),
      RcTextData(TEXT_ID, LOOP_TEXT),
      drawText(),
      END,
    )

  private fun drawText() =
    RcDrawTextAnchored(TEXT_ID, literal(TEXT_X), literal(TEXT_Y), literal(0f), literal(0f), 0)

  private fun redPaint() = RcPaintData(listOf(RcPaintBundleTags.COLOR, RED))

  private fun redTextPaint() =
    RcPaintData(
      listOf(RcPaintBundleTags.COLOR, RED, RcPaintBundleTags.TEXT_SIZE, TEXT_SIZE.toRawBits()),
    )

  private fun redPixelBitmap(imageId: Int) =
    RcBitmapData(
      imageId,
      width = 1,
      height = 1,
      type = RcBitmapData.TYPE_RAW8888,
      encoding = RcBitmapData.ENCODING_INLINE,
      data = byteArrayOf(0xff.toByte(), 0, 0, 0xff.toByte()),
    )

  /** A glyph drawing [GLYPH] as [bitmapId], [GLYPH_SIDE] pixels square, with no margins. */
  private fun glyphOf(bitmapId: Int) =
    RcBitmapFontGlyph(GLYPH, bitmapId, 0, 0, 0, 0, GLYPH_SIDE, GLYPH_SIDE)

  private fun rect(left: Float, top: Float, right: Float, bottom: Float) =
    RcDraw4(RcOpcodes.DRAW_RECT, literal(left), literal(top), literal(right), literal(bottom))

  private fun scene(content: @androidx.compose.runtime.Composable () -> Unit) =
    ImageComposeScene(width = SIDE, height = SIDE, density = Density(1f), content = content)

  private fun render(document: RcDocument): Bitmap =
    renderFrames(document, 1) {
      RcComposePlayer(document)
    }

  /** The last of [frames] frames of [content], [FRAME_NANOS] apart. */
  private fun renderFrames(
    document: RcDocument,
    frames: Int,
    content: @androidx.compose.runtime.Composable () -> Unit,
  ): Bitmap {
    val scene = scene(content)
    try {
      val bitmap = Bitmap().apply { allocN32Pixels(SIDE, SIDE) }
      repeat(frames) { frame -> scene.render(frame * FRAME_NANOS).close() }
      check(scene.render(frames * FRAME_NANOS).readPixels(bitmap)) { "no pixels for $document" }
      return bitmap
    } finally {
      scene.close()
    }
  }

  /** The pixels `RcPlayerLoopTest.countRed` counts as red. */
  private fun redPixels(bitmap: Bitmap): Int =
    (0 until bitmap.height).sumOf { y ->
      (0 until bitmap.width).count { x ->
        val color = bitmap.getColor(x, y)
        (color shr RED_SHIFT and CHANNEL) > MIN_RED &&
          (color shr GREEN_SHIFT and CHANNEL) < MAX_OTHER &&
          (color and CHANNEL) < MAX_OTHER
      }
    }

  private companion object {
    /** `RcPlayerLoopTest`'s document side, text and text size. */
    const val SIDE = 100
    const val LOOP_TEXT = "Loop only"
    const val TEXT_SIZE = 30f
    const val TEXT_X = 50f
    const val TEXT_Y = 50f

    /** `RcPlayerLoopTest.countRed`'s thresholds and the ink a drawn text exceeds. */
    const val MIN_TEXT_INK = 20
    const val MIN_RED = 200
    const val MAX_OTHER = 60
    const val CHANNEL = 0xff
    const val RED_SHIFT = 16
    const val GREEN_SHIFT = 8
    const val RED = 0xffff0000.toInt()

    /** `RcPlayerLoopTest`'s loop lengths. */
    const val LOOP_UNTIL = 3f
    const val SOUND_LOOP_UNTIL = 5f
    const val STATIC_LOOP_UNTIL = 20f
    const val FRAMES = 5
    const val FRAME_NANOS = 16_000_000L

    /** `RcPlayerLoopTest`'s countdown starts and fractional step. */
    const val COUNTDOWN_FROM = 5f
    const val FRACTIONAL_COUNTDOWN_STEP = -0.25f

    /** `1e9f - 1f == 1e9f`: the countdown that never moves (`countdownLoop_stuckIndex_...`). */
    const val STUCK_COUNTDOWN_FROM = 1e9f

    /** The square the sound and static loops draw, and a pixel inside it. */
    const val SQUARE_SIDE = 10f
    const val INSIDE_SQUARE = 5

    const val GLYPH = "a"
    const val GLYPH_SIDE: Short = 10
    const val GLYPH_RUN_X = 20f
    const val GLYPH_RUN_Y = 20f

    /** `DrawBitmapFontTextRun`'s end for the whole text. */
    const val WHOLE_TEXT = -1

    /** `FontData`'s type for a plain font file. */
    const val FONT_TYPE_DEFAULT = 0
    val DUMMY_FONT_BYTES = byteArrayOf(1, 2, 3, 4)
    val DUMMY_SOUND_BYTES = byteArrayOf(1, 2, 3, 4)

    const val NO_ANIMATION = -1
    const val ROOT_ID = 1
    const val CONTENT_ID = 2
    const val CANVAS_ID = 3
    const val TEXT_ID = 40
    const val FONT_ID = 41
    const val BITMAP_FONT_ID = 42
    const val GLYPH_BITMAP_ID = 43
    const val SOUND_ID = 44
    const val FROM_ID = 50
    const val STEP_ID = 51
    const val UNTIL_ID = 52

    val END = RcNoArg(RcOpcodes.CONTAINER_END)

    fun literal(value: Float) = RcFloatWord.literal(value)

    fun loop(from: Float, step: Float, until: Float) =
      RcLoopOperation(0, literal(from), literal(step), literal(until))
  }
}
