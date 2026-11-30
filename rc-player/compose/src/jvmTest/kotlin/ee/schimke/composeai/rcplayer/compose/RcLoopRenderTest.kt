package ee.schimke.composeai.rcplayer.compose

import androidx.compose.runtime.Composable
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
import org.jetbrains.skia.Color

/**
 * AndroidX's `RcPlayerLoopTest` on the Compose player; each test names its source. The countdown
 * cases follow remote-core's `LoopOperation.paint`, not the embedded player.
 *
 * Not ported: `loop_withBoundsRunningAwayFromUntil_drawsNothing`'s (0, -1, 5) and (0, 0, 5), which
 * never end under `i < until`. AndroidX throws past the frame budget and this player stops there,
 * as `RcPlayerStateEdgeValueTest.aLoopThatNeverEndsInJavaStopsAtTheFrameBudget` checks.
 */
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
        RcTextData(id = TEXT_ID, text = GLYPH),
        loop(from = 0f, step = 1f, until = LOOP_UNTIL),
        RcFontData(fontId = FONT_ID, type = FONT_TYPE_DEFAULT, data = DUMMY_FONT_BYTES),
        RcBitmapFontData(fontId = BITMAP_FONT_ID, glyphs = listOf(glyphOf(GLYPH_BITMAP_ID))),
        RC_CONTAINER_END,
        RcDrawBitmapFontTextRun(
          textId = TEXT_ID,
          bitmapFontId = BITMAP_FONT_ID,
          start = 0,
          end = WHOLE_TEXT,
          x = literal(GLYPH_RUN_X),
          y = literal(GLYPH_RUN_Y),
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
        RcSoundData(soundId = SOUND_ID, data = DUMMY_SOUND_BYTES),
        loopSquare(),
        RC_CONTAINER_END,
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
    assertEquals(RC_RED_ARGB, lastFrame.getColor(INSIDE_SQUARE, INSIDE_SQUARE))
  }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-player-compose/src/test/java/androidx/compose/remote/player/compose/embedded/RcPlayerLoopTest.kt (staticLoopDocument_noPerFrameStateWrites).
  @Test
  fun aStaticLoopDocumentAsksForNoFrames() {
    val document =
      canvasDocument(
        redTextPaint(),
        loop(from = 0f, step = 1f, until = STATIC_LOOP_UNTIL),
        RcTextData(id = TEXT_ID, text = LOOP_TEXT),
        drawText(),
        loopSquare(),
        RC_CONTAINER_END,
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
      assertEquals(RC_RED_ARGB, bitmap.getColor(INSIDE_SQUARE, INSIDE_SQUARE))
    } finally {
      scene.close()
    }
  }

  // Replaces
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-player-compose/src/test/java/androidx/compose/remote/player/compose/embedded/RcPlayerLoopTest.kt (countdownLoop_*):
  // these follow remote-core and the View player, whose `LoopOperation.paint` runs no pass under
  // `i < until`
  // (https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-core/src/main/java/androidx/compose/remote/core/operations/layout/LoopOperation.java#L125),
  // not the embedded player.
  @Test
  fun aLoopSteppingDownFromAboveItsEndDrawsNothing() {
    val countdowns =
      listOf(
        LoopBounds(from = COUNTDOWN_FROM, step = -1f, until = 0f),
        LoopBounds(from = 1f, step = FRACTIONAL_COUNTDOWN_STEP, until = 0f),
        LoopBounds(from = STUCK_COUNTDOWN_FROM, step = -1f, until = 0f),
      )

    for (bounds in countdowns) {
      val body =
        arrayOf(redPaint(), bounds.loop(), loopSquare(), RC_CONTAINER_END, squareAfterTheLoop())

      // Only the square after the loop.
      val topLevelInk = redPixels(render(document(*body)))
      val canvasInk = redPixels(render(canvasDocument(*body)))

      assertEquals(SQUARE_PIXELS, topLevelInk, "document level, $bounds")
      assertEquals(SQUARE_PIXELS, canvasInk, "canvas stream, $bounds")
    }
  }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-player-compose/src/test/java/androidx/compose/remote/player/compose/embedded/RcPlayerLoopTest.kt (loop_withBoundsRunningAwayFromUntil_drawsNothing), its (5, 1, 0) case.
  @Test
  fun aLoopCountingUpFromAboveItsEndDrawsNothing() {
    val document =
      document(
        RcFloatConstant(id = FROM_ID, value = literal(COUNTDOWN_FROM)),
        RcFloatConstant(id = STEP_ID, value = literal(1f)),
        RcFloatConstant(id = UNTIL_ID, value = literal(0f)),
        redPaint(),
        RcLoopOperation(
          indexVariableId = NO_INDEX_VARIABLE,
          from = rcFloatReference(FROM_ID),
          step = rcFloatReference(STEP_ID),
          until = rcFloatReference(UNTIL_ID),
        ),
        loopSquare(),
        RC_CONTAINER_END,
        squareAfterTheLoop(),
      )

    val ink = redPixels(render(document))

    // Only the square after the loop.
    assertEquals(SQUARE_PIXELS, ink)
  }

  /** A loop's literal bounds. */
  private data class LoopBounds(val from: Float, val step: Float, val until: Float) {
    fun loop() = loop(from, step, until)
  }

  /** A [SIDE]-square document drawing [operations] at the top level. */
  private fun document(vararg operations: RcOperation) =
    RcDocument(
      RcHeader(RcVersion(1, 0, 0), legacyWidth = SIDE, legacyHeight = SIDE, modern = false),
      operations = operations.toList(),
    )

  /** A [SIDE]-square document whose root canvas's draw stream holds [operations]. */
  private fun canvasDocument(vararg operations: RcOperation) =
    document(
      RcRootLayout(componentId = ROOT_ID),
      RcLayoutContent(componentId = CONTENT_ID),
      RcCanvasLayout(componentId = CANVAS_ID, animationId = RC_NO_ANIMATION_ID),
      RcWidthModifier(type = RcDimensionType.EXACT, value = literal(SIDE.toFloat())),
      RcHeightModifier(type = RcDimensionType.EXACT, value = literal(SIDE.toFloat())),
      RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
      *operations,
      // Closes the canvas operations, the canvas, the content and the root.
      RC_CONTAINER_END,
      RC_CONTAINER_END,
      RC_CONTAINER_END,
      RC_CONTAINER_END,
    )

  /** `RcPlayerLoopTest`'s text loop: three passes drawing [LOOP_TEXT], declared in the body. */
  private fun textLoop() =
    arrayOf(
      loop(from = 0f, step = 1f, until = LOOP_UNTIL),
      RcTextData(id = TEXT_ID, text = LOOP_TEXT),
      drawText(),
      RC_CONTAINER_END,
    )

  private fun drawText() =
    RcDrawTextAnchored(
      textId = TEXT_ID,
      x = literal(TEXT_X),
      y = literal(TEXT_Y),
      panX = literal(0f),
      panY = literal(0f),
      flags = 0,
    )

  private fun redPaint() = RcPaintData(listOf(RcPaintBundleTags.COLOR, RC_RED_ARGB))

  private fun redTextPaint() =
    RcPaintData(
      listOf(
        RcPaintBundleTags.COLOR,
        RC_RED_ARGB,
        RcPaintBundleTags.TEXT_SIZE,
        TEXT_SIZE.toRawBits(),
      ),
    )

  private fun redPixelBitmap(imageId: Int) =
    RcBitmapData(
      imageId = imageId,
      width = 1,
      height = 1,
      type = RcBitmapData.TYPE_RAW8888,
      encoding = RcBitmapData.ENCODING_INLINE,
      data = RED_RGBA_PIXEL,
    )

  /** A glyph drawing [GLYPH] as [bitmapId], [GLYPH_SIDE] pixels square, with no margins. */
  private fun glyphOf(bitmapId: Int) =
    RcBitmapFontGlyph(
      chars = GLYPH,
      bitmapId = bitmapId,
      marginLeft = 0,
      marginTop = 0,
      marginRight = 0,
      marginBottom = 0,
      bitmapWidth = GLYPH_SIDE,
      bitmapHeight = GLYPH_SIDE,
    )

  /** The square a loop body draws, at the top-left corner. */
  private fun loopSquare() = square(left = 0f, top = 0f)

  /** A square right of [loopSquare], drawn after the loop: it shows the document rendered. */
  private fun squareAfterTheLoop() = square(left = AFTER_LOOP_SQUARE_LEFT, top = 0f)

  /** A [SQUARE_SIDE] square whose top-left corner is ([left], [top]). */
  private fun square(left: Float, top: Float) =
    RcDraw4(
      opcode = RcOpcodes.DRAW_RECT,
      first = literal(left),
      second = literal(top),
      third = literal(left + SQUARE_SIDE),
      fourth = literal(top + SQUARE_SIDE),
    )

  private fun scene(content: @Composable () -> Unit) =
    ImageComposeScene(width = SIDE, height = SIDE, density = Density(1f), content = content)

  private fun render(document: RcDocument): Bitmap =
    renderFrames(document, frames = 1) {
      RcComposePlayer(document)
    }

  /** The last of [frames] frames of [content], [FRAME_NANOS] apart. */
  private fun renderFrames(
    document: RcDocument,
    frames: Int,
    content: @Composable () -> Unit,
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
        Color.getR(color) > MIN_RED &&
          Color.getG(color) < MAX_OTHER &&
          Color.getB(color) < MAX_OTHER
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

    /** The square the loops draw (`RcPlayerLoopTest`'s 10 px), a pixel inside it, and its area. */
    const val SQUARE_SIDE = 10f
    const val INSIDE_SQUARE = 5
    const val SQUARE_PIXELS = (SQUARE_SIDE * SQUARE_SIDE).toInt()

    /** Where the square after a loop starts: clear of the loop's own square. */
    const val AFTER_LOOP_SQUARE_LEFT = 2 * SQUARE_SIDE

    /** A loop index id of 0 writes no index (LoopOperation.java:124 at 66ea9cc4). */
    const val NO_INDEX_VARIABLE = 0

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

    /** One opaque red pixel, as `BitmapData`'s inline RGBA bytes. */
    val RED_RGBA_PIXEL = byteArrayOf(0xff.toByte(), 0, 0, 0xff.toByte())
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

    fun literal(value: Float) = RcFloatWord.literal(value)

    fun loop(from: Float, step: Float, until: Float) =
      RcLoopOperation(
        indexVariableId = NO_INDEX_VARIABLE,
        from = literal(from),
        step = literal(step),
        until = literal(until),
      )
  }
}
