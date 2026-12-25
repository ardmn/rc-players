package ee.schimke.composeai.rcplayer.edit

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcAccessibilitySemantics
import ee.schimke.composeai.rcplayer.protocol.RcBitmapData
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcCanvasLayout
import ee.schimke.composeai.rcplayer.protocol.RcColorConstant
import ee.schimke.composeai.rcplayer.protocol.RcCoreText
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDrawBitmap
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcImageLayout
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaddingModifier
import ee.schimke.composeai.rcplayer.protocol.RcPaintData
import ee.schimke.composeai.rcplayer.protocol.RcSystemVariables
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextStyle
import ee.schimke.composeai.rcplayer.protocol.RcTextStyleProperty
import ee.schimke.composeai.rcplayer.protocol.RcTextStyleProperty.FloatValue
import ee.schimke.composeai.rcplayer.protocol.RcTextStyleProperty.IntValue
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import ee.schimke.composeai.rcplayer.runtime.RcRasterizedText
import ee.schimke.composeai.rcplayer.runtime.RcStyledText
import ee.schimke.composeai.rcplayer.runtime.RcTextRasterizer
import kotlin.test.assertEquals
import kotlin.test.assertTrue

val RcTextImagesTest by testSuite {
  testFixture {
    object {
      val asked = mutableListOf<RcStyledText>()

      /**
       * Draws every text as a 10px-per-character, 20px-high image, remembering what it was asked.
       */
      val rasterizer = RcTextRasterizer { text ->
        asked += text
        RcRasterizedText(byteArrayOf(1, 2, 3), text.text.length * 10, 20)
      }
    }
  } asContextForEach
    {
      test("named family alone is enough to rasterize a whole label") {
        val label = screen(RcTextData(50, "Space Mono"), text = text(IntValue(8, 50)))
        val target = RcTargetProfiles.WEAR_WIDGETS
        assertEquals(label, label.coreTextAsImages(target, rasterizer).document)
        val result =
          label.styledTextAsImages(target, rasterizer, RcDisplay(2f), wrapWidth = { 90f })
        assertEquals("Space Mono", asked.single().fontFamily)
        assertEquals(180f, asked.single().maxWidth)
        assertEquals(setOf("fontFamily"), result.images.single().kept)
        val ops = assertRoundTrips(result.document).operations
        assertEquals(1, ops.filterIsInstance<RcImageLayout>().size)
        assertTrue(ops.any { it is RcAccessibilitySemantics })
        assertTrue(ops.none { it is RcCoreText })
      }

      test("generic faces stay as text unless selected by the caller") {
        val target = RcTargetProfiles.WEAR_WIDGETS
        for (family in listOf("default", "sans-serif", "Serif", "monospace")) {
          val doc = screen(RcTextData(50, family), text = text(IntValue(8, 50)))
          assertEquals(doc, doc.styledTextAsImages(target, rasterizer).document)
        }
        assertTrue(asked.isEmpty())
        assertEquals(spaced, spaced.styledTextAsImages(target, rasterizer).document)
        val features =
          screen(
            RcTextData(50, "tnum"),
            text =
              text(
                RcTextStyleProperty.IntArrayValue(20, listOf(50)),
                RcTextStyleProperty.FloatArrayValue(21, listOf(f(1f))),
              ),
          )
        val selected =
          features.styledTextAsImages(target, rasterizer) { style ->
            style.hasCustomFamily() || style.fontAxes.any { it.first == "tnum" }
          }
        assertEquals(1, selected.images.size)
        assertEquals(listOf("tnum" to 1f), asked.last().fontAxes)
      }

      test("caller can replace default selection using resolved style") {
        val target = RcTargetProfiles.WEAR_WIDGETS
        val rejected = spaced.styledTextAsImages(target, rasterizer) { it.letterSpacing > 0.2f }
        assertEquals(spaced, rejected.document)
        assertTrue(rejected.skipped.isEmpty())
        assertTrue(asked.isEmpty())
        val inherited = RcTextStyle(listOf(IntValue(1, 51), FloatValue(7, f(650f))))
        val plain = screen(inherited, text = text(IntValue(24, 51)))
        val result =
          plain.styledTextAsImages(target, rasterizer) {
            it.fontSize == 28f && it.fontWeight == 650
          }
        assertEquals(1, result.images.size)
      }

      test("legacy layout keeps its original wire form until it can be drawn") {
        val layout =
          RcTextLayout(
            componentId = -7,
            animationId = 11,
            textId = 42,
            color = -1,
            fontSize = f(28f),
            fontStyle = 0,
            fontWeight = f(700f),
            fontFamilyId = 50,
            textAlignAndFlags = 1,
            overflow = 1,
            maxLines = 2,
          )
        val label = listOf(layout) + text().drop(1)
        val face = RcTextData(50, "Poppins")
        val target = RcTargetProfiles.WEAR_WIDGETS
        val live =
          screen(
            face,
            RcNamedVariable(42, RcNamedVariable.STRING_TYPE, "USER:greeting"),
            text = label,
          )
        val skipped = live.styledTextAsImages(target, rasterizer)
        assertEquals(listOf(-7), skipped.skipped)
        assertEquals(live, skipped.document)
        assertTrue(asked.isEmpty())
        val bound = screen(face, text = label)
        assertEquals(bound, bound.styledTextAsImages(target, { null }).document)
        val result = bound.styledTextAsImages(target, rasterizer)
        val ops = assertRoundTrips(result.document).operations
        assertEquals(700, asked.single().fontWeight)
        assertEquals(2, asked.single().maxLines)
        assertEquals(
          11,
          ops.filterIsInstance<RcBoxLayout>().single { it.componentId == -7 }.animationId,
        )
        assertTrue(ops.none { it is RcTextLayout || it is RcCoreText })
      }

      test("a spaced text becomes an image in a box that keeps its id and modifiers") {
        val result = spaced.coreTextAsImages(WearWithoutCoreText, rasterizer, RcDisplay(2f))
        val operations = assertRoundTrips(result.document).operations

        assertTrue(operations.none { it is RcCoreText })
        val box = operations.filterIsInstance<RcBoxLayout>().single { it.componentId == -7 }
        val at = operations.indexOf(box)
        assertEquals(RcPaddingModifier(f(4f), f(0f), f(4f), f(0f)), operations[at + 1])
        assertEquals(
          RcAccessibilitySemantics(0, -1, 42, 0, 0, true, false),
          operations[at + 2],
          "the image is still read out as the text",
        )
        val bitmap = operations.filterIsInstance<RcBitmapData>().single()
        assertEquals(50 to 20, bitmap.width to bitmap.height)
        assertEquals(bitmap.imageId, operations.filterIsInstance<RcImageLayout>().single().bitmapId)
        assertEquals(
          RcTextImage(-7, 42, setOf("letterSpacing"), width = 25f, height = 10f),
          result.images.single(),
        )
        assertEquals(0.1f, asked.single().letterSpacing)
        assertEquals(28f, asked.single().fontSize)
      }

      test("on wear the image is sized in dp so it scales with the device") {
        val operations =
          spaced
            .coreTextAsImages(WearWithoutCoreText, rasterizer, RcDisplay(2f))
            .document
            .operations
        val width = operations.filterIsInstance<RcWidthModifier>().single().value
        val expression =
          operations.filterIsInstance<RcFloatExpression>().single { it.id == width.referencedId }
        assertEquals(25f, expression.expression[0].value)
        assertEquals(RcSystemVariables.DENSITY, expression.expression[1].referencedId)
        assertTrue(
          spaced
            .coreTextAsImages(WearWithoutCoreText, rasterizer)
            .document
            .validateFor(WearWithoutCoreText)
            .none { it.opcode == RcOpcodes.CORE_TEXT },
        )
      }

      test("on an android16 launcher the image is sized in that displays pixels") {
        val operations =
          spaced
            .coreTextAsImages(RcTargetProfiles.WIDGETS_V6, rasterizer, RcDisplay(2f))
            .document
            .operations
        assertEquals(f(50f), operations.filterIsInstance<RcWidthModifier>().single().value)
      }

      test("a text the older layout can say stays text") {
        val plain = screen(text = text())
        val result = plain.coreTextAsImages(WearWithoutCoreText, rasterizer)
        assertEquals(plain, result.document)
        assertTrue(asked.isEmpty())
      }

      test("a text a host recolors is a mask the live colour tints") {
        val themed =
          screen(
            RcColorConstant(60, 0xff00ff00.toInt()),
            RcNamedVariable(60, RcNamedVariable.COLOR_TYPE, "USER:accent"),
            text = text(FloatValue(12, f(0.1f)), IntValue(4, 60)),
          )
        val operations =
          assertRoundTrips(themed.coreTextAsImages(WearWithoutCoreText, rasterizer).document)
            .operations
        assertEquals(0xffffffff.toInt(), asked.single().color, "drawn as a white mask")
        assertTrue(RcNamedVariable(60, RcNamedVariable.COLOR_TYPE, "USER:accent") in operations)
        assertTrue(operations.any { it is RcCanvasLayout })
        assertEquals(
          RcPaintData(listOf(20 or (5 shl 16), 60)),
          operations.filterIsInstance<RcPaintData>().single(),
        )
        val draw = operations.filterIsInstance<RcDrawBitmap>().single()
        assertEquals(operations.filterIsInstance<RcBitmapData>().single().imageId, draw.imageId)
      }

      test("a text a host can rewrite is left and reported") {
        val named =
          document(
            RcTextData(42, "Hello"),
            RcNamedVariable(42, RcNamedVariable.STRING_TYPE, "USER:greeting"),
            *rootLayout(*text(FloatValue(12, f(0.1f))).toTypedArray()).toTypedArray(),
          )
        val result = named.coreTextAsImages(WearWithoutCoreText, rasterizer)
        assertEquals(named, result.document)
        assertEquals(listOf(-7), result.skipped)
      }

      test("a text the rasterizer declines is left and reported") {
        val result = spaced.coreTextAsImages(WearWithoutCoreText, { null })
        assertEquals(spaced, result.document)
        assertEquals(listOf(-7), result.skipped)
      }

      test("a text wraps at the width given for it or else the documents") {
        spaced.coreTextAsImages(WearWithoutCoreText, rasterizer, RcDisplay(2f)) { 100f }
        spaced.coreTextAsImages(WearWithoutCoreText, rasterizer, RcDisplay(2f))
        assertEquals(listOf(200f, 256f * 2f), asked.map { it.maxWidth })
      }

      test("a fractional weight is baked truncated as the player draws it") {
        val weighted =
          screen(
            text = text(spacingTextLayoutCannotSay, FloatValue(FONT_WEIGHT, f(WEIGHT_PAST_A_HALF))),
          )

        weighted.coreTextAsImages(WearWithoutCoreText, rasterizer, RcDisplay(2f))

        assertEquals(WEIGHT_TRUNCATED, asked.single().fontWeight)
      }

      test("a target with core text keeps it") {
        assertEquals(
          spaced,
          spaced.coreTextAsImages(RcTargetProfiles.ANDROIDX, rasterizer).document,
        )
      }
    }
}

/** `CoreText`'s letter spacing property id, `P_LETTER_SPACING`. */
private const val LETTER_SPACING = 12

/** Any spacing other than the default 0. */
private const val TENTH_OF_A_PIXEL = 0.1f

/** `CoreText`'s font weight property id, `P_FONT_WEIGHT`. */
private const val FONT_WEIGHT = 7

/** Past a half, where rounding would carry the weight up to 451. */
private const val WEIGHT_PAST_A_HALF = 450.7f

/** [WEIGHT_PAST_A_HALF] as AndroidX's `(int) mFontWeightValue` takes it (CoreText.java:517). */
private const val WEIGHT_TRUNCATED = 450

private fun f(value: Float) = RcFloatWord.literal(value)

private fun text(vararg properties: RcTextStyleProperty) =
  listOf(
    RcCoreText(42, listOf(IntValue(1, -7), FloatValue(5, f(28f)), *properties)),
    RcPaddingModifier(f(4f), f(0f), f(4f), f(0f)),
    RcLayoutContent(-8),
    END,
    END,
  )

private fun screen(vararg before: RcOperation, text: List<RcOperation>): RcDocument =
  document(RcTextData(42, "Hello"), *before, *rootLayout(*text.toTypedArray()).toTypedArray())

/** A letter spacing, which `TextLayout` cannot say, so the text becomes an image. */
private val spacingTextLayoutCannotSay = FloatValue(LETTER_SPACING, f(TENTH_OF_A_PIXEL))

private val spaced = screen(text = text(spacingTextLayoutCannotSay))
