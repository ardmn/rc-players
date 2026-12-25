package ee.schimke.composeai.rcplayer.compose

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcCoreText
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcDrawText
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeaderProperty
import ee.schimke.composeai.rcplayer.protocol.RcHeaderValue
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaintData
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextStyleProperty
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.runtime.RcFloatExpressionEvaluator
import kotlin.test.assertEquals

val RcNativeSnapshotTextValuesTest by testSuite {
  test("a computed NaN or infinite size and weight are normalised") {
    val cases =
      listOf(
        TextValueCase(COMPUTED_NAN, COMPUTED_NAN, ANDROID_DEFAULT_TEXT_SIZE_PX, NORMAL_WEIGHT),
        TextValueCase(
          COMPUTED_INFINITY,
          literal(NEGATIVE),
          ANDROID_DEFAULT_TEXT_SIZE_PX,
          MIN_WEIGHT,
        ),
        TextValueCase(
          literal(NEGATIVE),
          COMPUTED_INFINITY,
          ANDROID_DEFAULT_TEXT_SIZE_PX,
          MAX_WEIGHT,
        ),
        TextValueCase(literal(FINITE_SIZE), literal(BOLD_WEIGHT), FINITE_SIZE, BOLD_WEIGHT),
        TextValueCase(literal(HUGE_SIZE), literal(FRACTIONAL_WEIGHT), HUGE_SIZE, TRUNCATED_WEIGHT),
      )

    for (textValueCase in cases) {
      for ((kind, text) in textComponents(textValueCase.size, textValueCase.weight)) {
        val command = textCommand(text)

        assertEquals(
          textValueCase.expectedSize to textValueCase.expectedWeight,
          command.textSize to command.textWeight,
          "$kind with $textValueCase",
        )
      }
    }
  }

  test("a NaN size is androids default in pixels before the density") {
    val expectedPointsBySize =
      listOf(
        COMPUTED_NAN to ANDROID_DEFAULT_TEXT_SIZE_PX / DENSITY,
        literal(FINITE_SIZE * DENSITY) to FINITE_SIZE,
      )

    for ((size, expectedPoints) in expectedPointsBySize) {
      for ((kind, text) in textComponents(size, literal(NORMAL_WEIGHT))) {
        val points = textCommand(text, DENSITY).textSize

        assertEquals(expectedPoints, points, "$kind with size ${size.describe()}")
      }
    }
  }

  testSuite("a canvas paint keeps its previous size when an invalid one follows") {
    for (invalid in listOf(literal(NEGATIVE), COMPUTED_NAN)) {
      test("$invalid") {
        val paintAndText =
          listOf(
            RcPaintData(
              listOf(
                PAINT_TEXT_SIZE,
                literal(FINITE_SIZE).bits,
                PAINT_TEXT_SIZE,
                invalid.bits,
              ),
            ),
            RcDrawText(
              textId = TEXT_ID,
              start = 0,
              end = "hello".length,
              contextStart = 0,
              contextEnd = "hello".length,
              x = literal(0f),
              y = literal(FINITE_SIZE),
              rtl = false,
            ),
          )

        val command = textCommand(paintAndText, density = 1f)

        assertEquals(FINITE_SIZE, command.textSize, "after ${invalid.describe()}")
      }
    }
  }
}

/** A text of [size] and [weight], and the expected size and weight its command draws with. */
private class TextValueCase(
  val size: RcFloatWord,
  val weight: RcFloatWord,
  val expectedSize: Float,
  val expectedWeight: Float,
) {
  override fun toString() = "size ${size.describe()}, weight ${weight.describe()}"
}

/** Android's text size before any is set: `SkFont`'s 12 px (SkFont.cpp:47). */
private const val ANDROID_DEFAULT_TEXT_SIZE_PX = 12f

/** AndroidX `TextStyle`'s `P_ID`, `P_FONT_SIZE` and `P_FONT_WEIGHT` ids (TextStyle.java:48-54). */
private const val P_ID = 1

private const val P_FONT_SIZE = 5

private const val P_FONT_WEIGHT = 7

/** The bits AndroidX's `Utils.asNan(id)` ORs into an id to box it in a float (Utils.java:35). */
private const val NAN_BOXED_ID_BITS = -0x800000

/** AndroidX `AnimatedFloatExpression.DIV` (AnimatedFloatExpression.java:47). */
private val DIVIDE = RcFloatExpressionEvaluator.operatorWord(RcFloatExpressionEvaluator.OFFSET + 4)

/** `0 / 0` and `1 / 0` in a float expression's postfix words. */
private val RC_NAN_EXPRESSION = listOf(literal(0f), literal(0f), DIVIDE)

private val RC_INFINITY_EXPRESSION = listOf(literal(1f), literal(0f), DIVIDE)

private const val DENSITY = 3f

private const val DOCUMENT_WIDTH = 100

private const val DOCUMENT_HEIGHT = 60

private const val NAN_ID = 200

private const val INFINITY_ID = 201

private const val TEXT_ID = 101

private const val BOX_ANIMATION_ID = 30

/** The containers every document here opens before its content, each closed by a `ContainerEnd`. */
private const val CONTAINERS_BEFORE_CONTENT = 4

/** `PaintBundle.TEXT_SIZE` (PaintBundle.java). */
private const val PAINT_TEXT_SIZE = 1

private const val TEXT_COMPONENT_ID = 5

private const val TEXT_ANIMATION_ID = 50

private const val INK = 0xff000000.toInt()

/** CSS and Android's normal weight (`FontStyle.FONT_WEIGHT_NORMAL`). */
private const val NORMAL_WEIGHT = 400f

/** `FontStyle.FONT_WEIGHT_BOLD`: a finite weight, taken as written. */
private const val BOLD_WEIGHT = 700f

/** Android's weight range, `FontStyle.FONT_WEIGHT_MIN` to `FONT_WEIGHT_MAX`. */
private const val MIN_WEIGHT = 1f

private const val MAX_WEIGHT = 1000f

/** A finite size, taken as written. */
private const val FINITE_SIZE = 20f

/** Past any screen but finite: `Paint.setTextSize` has no cap (Paint.cpp:1001). */
private const val HUGE_SIZE = 1e30f

/** A fraction above .5, and the weight AndroidX's `(int)` makes of it (CoreText.java:517). */
private const val FRACTIONAL_WEIGHT = 450.7f

private const val TRUNCATED_WEIGHT = 450f

/** Below every size and weight Android takes. */
private const val NEGATIVE = -5f

private val COMPUTED_NAN = RcFloatWord(NAN_BOXED_ID_BITS or NAN_ID)

private val COMPUTED_INFINITY = RcFloatWord(NAN_BOXED_ID_BITS or INFINITY_ID)

private fun literal(value: Float) = RcFloatWord.literal(value)

private fun RcFloatWord.describe(): String =
  when (referencedId) {
    NAN_ID -> "0 / 0"
    INFINITY_ID -> "1 / 0"
    else -> "$value"
  }

/** The same text as a `TextLayout` and as a `CoreText`, by kind. */
private fun textComponents(
  size: RcFloatWord,
  weight: RcFloatWord,
): List<Pair<String, RcOperation>> =
  listOf("TextLayout" to textLayout(size, weight), "CoreText" to coreText(size, weight))

/** The draw command of [text], alone in a box, in a document generated at [density]. */
private fun textCommand(
  text: RcOperation,
  density: Float = 1f,
): RcNativeDrawCommand = textCommand(listOf(text), density)

private fun textCommand(
  content: List<RcOperation>,
  density: Float,
): RcNativeDrawCommand {
  val containerEnds =
    CONTAINERS_BEFORE_CONTENT + content.count { it is RcTextLayout || it is RcCoreText }
  val document =
    RcDocument(
      RcHeader(
        RcVersion(1, 0, 0),
        properties =
          listOf(
            RcHeaderProperty(RcHeader.DOC_WIDTH, RcHeaderValue.IntValue(DOCUMENT_WIDTH)),
            RcHeaderProperty(RcHeader.DOC_HEIGHT, RcHeaderValue.IntValue(DOCUMENT_HEIGHT)),
            RcHeaderProperty(
              RcHeader.DOC_DENSITY_AT_GENERATION,
              RcHeaderValue.FloatValue(literal(density)),
            ),
          ),
      ),
      listOf(
        RcFloatExpression(NAN_ID, RC_NAN_EXPRESSION, null),
        RcFloatExpression(INFINITY_ID, RC_INFINITY_EXPRESSION, null),
        RcTextData(TEXT_ID, "hello"),
        RcRootLayout(1),
        RcBoxLayout(3, BOX_ANIMATION_ID, 1, 1),
        RcLayoutContent(4),
      ) + content + RcLayoutContent(6) + List(containerEnds) { RcNoArg(RcOpcodes.CONTAINER_END) },
    )
  val snapshot = RcNativeSnapshotSession(RcDocumentCodec.encode(document)).snapshot()
  return snapshot.root.allDrawCommands().first { it.text != null }
}

private fun RcNativeNodeSnapshot.allDrawCommands(): List<RcNativeDrawCommand> =
  commands + children.flatMap { it.allDrawCommands() }

private fun textLayout(size: RcFloatWord, weight: RcFloatWord) =
  RcTextLayout(
    componentId = TEXT_COMPONENT_ID,
    animationId = TEXT_ANIMATION_ID,
    textId = TEXT_ID,
    color = INK,
    fontSize = size,
    fontStyle = 0,
    fontWeight = weight,
    fontFamilyId = -1,
    textAlignAndFlags = RcTextLayout.ALIGN_LEFT,
    overflow = RcTextLayout.OVERFLOW_CLIP,
    maxLines = Int.MAX_VALUE,
  )

private fun coreText(size: RcFloatWord, weight: RcFloatWord) =
  RcCoreText(
    textId = TEXT_ID,
    properties =
      listOf(
        RcTextStyleProperty.IntValue(P_ID, TEXT_COMPONENT_ID),
        RcTextStyleProperty.FloatValue(P_FONT_SIZE, size),
        RcTextStyleProperty.FloatValue(P_FONT_WEIGHT, weight),
      ),
  )
