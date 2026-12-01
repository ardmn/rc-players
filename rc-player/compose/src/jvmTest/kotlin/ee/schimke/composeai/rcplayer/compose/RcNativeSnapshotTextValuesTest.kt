package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcCoreText
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeaderProperty
import ee.schimke.composeai.rcplayer.protocol.RcHeaderValue
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextStyleProperty
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import kotlin.test.Test
import kotlin.test.assertEquals

/**
 * The native snapshot's text takes a computed font size and weight as the Compose player does: a
 * NaN weight is the normal 400, a NaN or negative size Android's default 12 px, and an infinite one
 * the players' cap.
 */
class RcNativeSnapshotTextValuesTest {
  @Test
  fun aComputedNaNOrInfiniteSizeAndWeightAreNormalised() {
    val cases =
      listOf(
        TextValueCase(COMPUTED_NAN, COMPUTED_NAN, ANDROID_DEFAULT_TEXT_SIZE_PX, NORMAL_WEIGHT),
        TextValueCase(COMPUTED_INFINITY, literal(NEGATIVE), TEXT_SIZE_CAP_PX, MIN_WEIGHT),
        TextValueCase(
          literal(NEGATIVE),
          COMPUTED_INFINITY,
          ANDROID_DEFAULT_TEXT_SIZE_PX,
          MAX_WEIGHT,
        ),
        TextValueCase(literal(FINITE_SIZE), literal(BOLD_WEIGHT), FINITE_SIZE, BOLD_WEIGHT),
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

  /**
   * Android's default and cap are in pixels (Paint.cpp:1001), so at [DENSITY] a NaN size is 12 px,
   * 4 points, and a size past the cap is the cap in px.
   */
  @Test
  fun aNaNOrHugeSizeIsNormalisedInPixelsBeforeTheDensity() {
    val expectedPointsBySize =
      listOf(
        COMPUTED_NAN to ANDROID_DEFAULT_TEXT_SIZE_PX / DENSITY,
        literal(TEXT_SIZE_CAP_PX * DENSITY) to TEXT_SIZE_CAP_PX / DENSITY,
        literal(FINITE_SIZE * DENSITY) to FINITE_SIZE,
      )

    for ((size, expectedPoints) in expectedPointsBySize) {
      for ((kind, text) in textComponents(size, literal(NORMAL_WEIGHT))) {
        val points = textCommand(text, DENSITY).textSize

        assertEquals(expectedPoints, points, "$kind with size ${size.describe()}")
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

  /** The same text as a `TextLayout` and as a `CoreText`, by kind. */
  private fun textComponents(
    size: RcFloatWord,
    weight: RcFloatWord,
  ): List<Pair<String, RcOperation>> =
    listOf("TextLayout" to textLayout(size, weight), "CoreText" to coreText(size, weight))

  /** The draw command of [text], alone in a box, in a document generated at [density]. */
  private fun textCommand(text: RcOperation, density: Float = 1f): RcNativeDrawCommand {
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
          RcBoxLayout(3, 30, 1, 1),
          RcLayoutContent(4),
          text,
          RcLayoutContent(6),
        ) + List(5) { RcNoArg(RcOpcodes.CONTAINER_END) },
      )
    val snapshot = RcNativeSnapshotSession(RcDocumentCodec.encode(document)).snapshot()
    return snapshot.root.allDrawCommands().first { it.text != null }
  }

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
          RcTextStyleProperty.IntValue(RcTextStylePropertyIds.P_ID, TEXT_COMPONENT_ID),
          RcTextStyleProperty.FloatValue(RcTextStylePropertyIds.P_FONT_SIZE, size),
          RcTextStyleProperty.FloatValue(RcTextStylePropertyIds.P_FONT_WEIGHT, weight),
        ),
    )

  private companion object {
    const val DENSITY = 3f
    const val DOCUMENT_WIDTH = 100
    const val DOCUMENT_HEIGHT = 60
    const val NAN_ID = 200
    const val INFINITY_ID = 201
    const val TEXT_ID = 101
    const val TEXT_COMPONENT_ID = 5
    const val TEXT_ANIMATION_ID = 50
    const val INK = 0xff000000.toInt()

    /** CSS and Android's normal weight (`FontStyle.FONT_WEIGHT_NORMAL`). */
    const val NORMAL_WEIGHT = 400f

    /** `FontStyle.FONT_WEIGHT_BOLD`: a finite weight, taken as written. */
    const val BOLD_WEIGHT = 700f

    /** Android's weight range, `FontStyle.FONT_WEIGHT_MIN` to `FONT_WEIGHT_MAX`. */
    const val MIN_WEIGHT = 1f
    const val MAX_WEIGHT = 1000f

    /** A finite size, taken as written. */
    const val FINITE_SIZE = 20f

    /** Below every size and weight Android takes. */
    const val NEGATIVE = -5f

    val COMPUTED_NAN = rcFloatReference(NAN_ID)
    val COMPUTED_INFINITY = rcFloatReference(INFINITY_ID)

    fun literal(value: Float) = RcFloatWord.literal(value)

    fun RcFloatWord.describe(): String =
      when (referencedId) {
        NAN_ID -> "0 / 0"
        INFINITY_ID -> "1 / 0"
        else -> "$value"
      }
  }
}
