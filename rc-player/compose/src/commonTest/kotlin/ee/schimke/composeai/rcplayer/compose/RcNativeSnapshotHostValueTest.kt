package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.protocol.RcBitmapData
import ee.schimke.composeai.rcplayer.protocol.RcCanvasLayout
import ee.schimke.composeai.rcplayer.protocol.RcComponentValue
import ee.schimke.composeai.rcplayer.protocol.RcCoreText
import ee.schimke.composeai.rcplayer.protocol.RcCustomLayout
import ee.schimke.composeai.rcplayer.protocol.RcCustomProperty
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcDraw4
import ee.schimke.composeai.rcplayer.protocol.RcDrawBitmap
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcHostNames
import ee.schimke.composeai.rcplayer.protocol.RcImageLayout
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcRowLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextStyleProperty
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import ee.schimke.composeai.rcplayer.runtime.RcStateData
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * The native snapshot takes every float a host may write, as AndroidX's `overrideFloat` does
 * (RemoteComposeState.java:314), and draws a non-finite one as Android and Skia draw it.
 */
class RcNativeSnapshotHostValueTest {
  @Test
  fun aRetainedSessionTakesANonFiniteHostFloat() {
    val session = hostValueSession(rect(left = HOST))

    val accepted = NON_FINITE_FLOATS.associateWith { session.setFloat(HOST_NAME, it).accepted }

    assertEquals(NON_FINITE_FLOATS.associateWith { true }, accepted)
  }

  /** Skia draws nothing for a non-finite destination (`SkCanvas::quickReject`). */
  @Test
  fun aNonFiniteHostBitmapEdgeDropsTheBitmapDraw() {
    val session =
      hostValueSession(
        RcDrawBitmap(
          imageId = BITMAP_ID,
          left = literal(0f),
          top = literal(0f),
          // The right edge: at +inf the rect still has area, so only finiteness drops it.
          right = HOST,
          bottom = literal(SIDE),
          contentDescriptionId = 0,
        ),
      )

    for (hostValue in listOf(Float.NaN, Float.POSITIVE_INFINITY)) {
      val update = session.setFloat(HOST_NAME, hostValue)

      assertTrue(update.accepted, "$hostValue")
      assertTrue(update.snapshot.root.allDrawCommands().none { it.image != null }, "$hostValue")
    }
  }

  /** AndroidX packs a NaN image alpha with `(int) (a * 255)`, which is 0 (ImageLayout.java:185). */
  @Test
  fun aNaNHostImageAlphaDrawsTheImageTransparent() {
    val session =
      hostValueSession(
        RcImageLayout(CHILD_COMPONENT_ID, 0, BITMAP_ID, scaleType = 0, alpha = HOST),
        RC_CONTAINER_END,
      )

    val image =
      session.setFloat(HOST_NAME, Float.NaN).snapshot.root.allDrawCommands().single {
        it.image != null
      }

    assertEquals(0f, image.alpha)
  }

  /**
   * Skia pins each gradient stop to [previous, 1] and a NaN one to the previous
   * (SkGradientBaseShader).
   */
  @Test
  fun aNonFiniteHostGradientStopIsPinnedAsSkiaPinsIt() {
    val session =
      hostValueSession(
        linearGradientPaint(
          colors = listOf(RED, BLUE),
          stops = listOf(HOST, literal(SECOND_STOP)),
          start = literal(0f) to literal(0f),
          end = literal(SIDE) to literal(0f),
        ),
        rect(),
      )
    fun stopsWith(hostValue: Float) =
      session
        .setFloat(HOST_NAME, hostValue)
        .snapshot
        .root
        .allDrawCommands()
        .single()
        .gradient
        ?.stops

    val stopsByHostValue = NON_FINITE_FLOATS.associateWith(::stopsWith)

    val pinnedToZero = listOf(0f, SECOND_STOP)
    val pinnedToOne = listOf(1f, 1f)
    assertEquals(
      mapOf(
        Float.NaN to pinnedToZero,
        Float.POSITIVE_INFINITY to pinnedToOne,
        Float.NEGATIVE_INFINITY to pinnedToZero,
      ),
      stopsByHostValue,
    )
  }

  /** Skia makes no shader for a non-finite gradient point (SkLinearGradient): the colour paints. */
  @Test
  fun aNonFiniteHostGradientPointPaintsThePlainColour() {
    val session =
      hostValueSession(
        linearGradientPaint(
          colors = listOf(RED, BLUE),
          stops = emptyList(),
          start = HOST to literal(0f),
          end = literal(SIDE) to literal(0f),
          leading = listOf(RcPaintBundleTags.COLOR, PLAIN_COLOUR),
        ),
        rect(),
      )

    val drawnRect = session.setFloat(HOST_NAME, Float.NaN).snapshot.root.allDrawCommands().single()

    assertNull(drawnRect.gradient)
    assertEquals(PLAIN_COLOUR, drawnRect.color)
  }

  /**
   * A non-finite letter spacing or line height reads as unset, as the Compose renderer and
   * AndroidX's embedded player (androidx-main `300a543b2`) draw it.
   */
  @Test
  fun aNonFiniteHostCoreTextSpacingReadsAsUnset() {
    val unsetSpacing = RcNativeTextStyle()
    val spacingProperties =
      listOf(
        RcTextStylePropertyIds.P_LETTER_SPACING,
        RcTextStylePropertyIds.P_LINE_HEIGHT_ADD,
        RcTextStylePropertyIds.P_LINE_HEIGHT_MULTIPLIER,
      )
    val spacingWrites = spacingProperties.flatMap { property ->
      NON_FINITE_FLOATS.map { property to it }
    }
    for ((property, hostValue) in spacingWrites) {
      val session = hostValueSession(coreTextWithHost(property), RC_CONTAINER_END)

      val update = session.setFloat(HOST_NAME, hostValue)

      val drawnStyle = update.snapshot.root.allDrawCommands().single { it.text != null }.textStyle
      assertTrue(update.accepted, "property $property at $hostValue")
      assertEquals(
        listOf(
          unsetSpacing.letterSpacing,
          unsetSpacing.lineHeightAdd,
          unsetSpacing.lineHeightMultiplier,
        ),
        listOf(
          drawnStyle?.letterSpacing,
          drawnStyle?.lineHeightAdd,
          drawnStyle?.lineHeightMultiplier,
        ),
        "property $property at $hostValue",
      )
    }
  }

  /** A custom component's return channel takes any float, as `setFloat` does. */
  @Test
  fun aCustomFloatReturnTakesANonFiniteFloat() {
    val session =
      hostValueSession(
        RcLayoutContent(CHILD_COMPONENT_ID),
        RcCustomLayout(
          componentId = CUSTOM_COMPONENT_ID,
          animationId = 0,
          configId = TITLE_ID,
          properties = listOf(RcCustomProperty.floatReturn(CUSTOM_RETURN_TYPE, HOST)),
        ),
        RC_CONTAINER_END,
        RC_CONTAINER_END,
      )

    val accepted = NON_FINITE_FLOATS.associateWith {
      session.returnCustomFloat(CUSTOM_COMPONENT_ID, CUSTOM_RETURN_TYPE, it).accepted
    }

    assertEquals(NON_FINITE_FLOATS.associateWith { true }, accepted)
  }

  /** A negative line-height multiplier spaces lines as 0 does, as the UIKit renderer reads it. */
  @Test
  fun aNegativeHostLineHeightMultiplierIsZero() {
    val session =
      hostValueSession(
        coreTextWithHost(RcTextStylePropertyIds.P_LINE_HEIGHT_MULTIPLIER),
        RC_CONTAINER_END,
      )

    val update = session.setFloat(HOST_NAME, -1f)

    assertTrue(update.accepted)
    val text = update.snapshot.root.allDrawCommands().single { it.text != null }
    assertEquals(0f, checkNotNull(text.textStyle).lineHeightMultiplier)
  }

  /**
   * A NaN font size measures as Android's default 12 px (Paint.cpp:1001 keeps the previous one).
   */
  @Test
  fun aNaNTextSizeWeighsTheWrappedSiblingAsTheDefaultSize() {
    val session = RcNativeSnapshotSession(RcDocumentCodec.encode(weightedSiblingDocument()))
    fun weightedWidthWith(textSize: Float) =
      session
        .setFloat(HOST_NAME, textSize)
        .snapshot
        .root
        .allDrawCommands()
        .single { it.text == null }
        .third

    val atNaN = weightedWidthWith(Float.NaN)
    val atDefault = weightedWidthWith(ANDROID_DEFAULT_TEXT_SIZE_PX)

    assertTrue(atNaN.isFinite(), "$atNaN")
    assertEquals(atDefault, atNaN)
  }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-core/src/test/java/androidx/compose/remote/core/RemoteComposeStateTest.java (testBoundsChecking).
  @Test
  fun aHostFloatOutsideTheStateDataIdsIsRefused() {
    for (variableId in IDS_OUTSIDE_STATE_DATA) {
      val session = namedOnlySession(variableId)

      val update = session.setFloat(HOST_NAME, 1f)

      assertFalse(update.accepted, "id $variableId")
    }
  }

  /** A session whose document declares only the host float, at [id], and an empty root. */
  private fun namedOnlySession(id: Int): RcNativeSnapshotSession =
    RcNativeSnapshotSession(
      RcDocumentCodec.encode(
        RcDocument(
          HEADER,
          listOf(
            RcNamedVariable(
              id = id,
              type = RcNamedVariable.FLOAT_TYPE,
              name = RcHostNames.userName(HOST_NAME),
            ),
            RcRootLayout(componentId = ROOT_COMPONENT_ID),
            RC_CONTAINER_END,
          ),
        ),
      ),
    )

  /** A session whose host float [HOST_NAME] feeds [operations] under a root layout. */
  private fun hostValueSession(vararg operations: RcOperation): RcNativeSnapshotSession =
    RcNativeSnapshotSession(
      RcDocumentCodec.encode(
        RcDocument(
          HEADER,
          listOf(
            RcFloatConstant(HOST_ID, literal(1f)),
            RcNamedVariable(HOST_ID, RcNamedVariable.FLOAT_TYPE, RcHostNames.userName(HOST_NAME)),
            RcBitmapData(
              imageId = BITMAP_ID,
              width = 1,
              height = 1,
              type = RcBitmapData.TYPE_RAW8888,
              encoding = RcBitmapData.ENCODING_INLINE,
              data = OPAQUE_RED_PIXEL,
            ),
            RcTextData(TITLE_ID, "Title"),
            RcRootLayout(ROOT_COMPONENT_ID),
          ) + operations + RC_CONTAINER_END,
        ),
      ),
    )

  /** A `CoreText` of the title whose [property] reads the host float. */
  private fun coreTextWithHost(property: Int) =
    RcCoreText(
      TITLE_ID,
      listOf(
        RcTextStyleProperty.IntValue(RcTextStylePropertyIds.P_ID, CHILD_COMPONENT_ID),
        RcTextStyleProperty.FloatValue(RcTextStylePropertyIds.P_FONT_SIZE, literal(TEXT_SIZE)),
        RcTextStyleProperty.FloatValue(property, HOST),
      ),
    )

  /**
   * A fixed-width row of a one-line text sized by the host float and a weighted canvas drawing a
   * rect as wide as itself.
   */
  private fun weightedSiblingDocument(): RcDocument {
    val canvasWidthId = HOST_ID + 1
    return RcDocument(
      HEADER,
      listOf(
        RcFloatConstant(HOST_ID, literal(INITIAL_TEXT_SIZE)),
        RcNamedVariable(HOST_ID, RcNamedVariable.FLOAT_TYPE, RcHostNames.userName(HOST_NAME)),
        RcTextData(TITLE_ID, "ab"),
        RcRootLayout(ROOT_COMPONENT_ID),
        RcLayoutContent(-3),
        RcRowLayout(-4, 0, LAYOUT_START, LAYOUT_TOP, spacedBy = literal(0f)),
        RcWidthModifier(RcDimensionType.EXACT, literal(HEADER.legacyWidth.toFloat())),
        RcHeightModifier(RcDimensionType.EXACT, literal(HEADER.legacyHeight.toFloat())),
        RcLayoutContent(-5),
        RcTextLayout(
          componentId = -6,
          animationId = 0,
          textId = TITLE_ID,
          color = INK,
          fontSize = HOST,
          fontStyle = 0,
          fontWeight = literal(NORMAL_WEIGHT),
          fontFamilyId = 0,
          textAlignAndFlags = 1,
          overflow = 1,
          maxLines = 1,
        ),
        RC_CONTAINER_END,
        RcCanvasLayout(-7, 0),
        RcWidthModifier(RcDimensionType.WEIGHT, literal(1f)),
        RcLayoutContent(-8),
        RcComponentValue(RcComponentValue.WIDTH, componentId = -7, valueId = canvasWidthId),
        rect(right = rcFloatReference(canvasWidthId)),
      ) + List(6) { RC_CONTAINER_END },
    )
  }

  private fun rect(left: RcFloatWord = literal(0f), right: RcFloatWord = literal(SIDE)) =
    RcDraw4(RcOpcodes.DRAW_RECT, left, literal(0f), right, literal(SIDE))

  private companion object {
    val HEADER = RcHeader(RcVersion(1, 0, 0), legacyWidth = 100, legacyHeight = 40, modern = false)

    /** The host float's unqualified name, as a host passes it to `setFloat`. */
    const val HOST_NAME = "v"
    const val HOST_ID = 20

    /** The ids `testBoundsChecking` writes: the first past `Limits.MAX_STATE_DATA`, and -1. */
    val IDS_OUTSIDE_STATE_DATA = listOf(RcStateData.MAX_STATE_DATA, -1)
    val HOST = rcFloatReference(HOST_ID)
    const val BITMAP_ID = 40
    const val TITLE_ID = 60
    const val ROOT_COMPONENT_ID = -2
    const val CHILD_COMPONENT_ID = -3
    const val CUSTOM_COMPONENT_ID = 3
    const val CUSTOM_RETURN_TYPE = 2

    /** A side for rects and gradients that fits the 100 x 40 document. */
    const val SIDE = 20f
    const val SECOND_STOP = 0.5f
    const val TEXT_SIZE = 12f
    const val NORMAL_WEIGHT = 400f

    /** Unlike the default size, so a NaN that kept the previous size would show. */
    const val INITIAL_TEXT_SIZE = 30f

    const val RED = 0xffff0000.toInt()
    const val BLUE = 0xff0000ff.toInt()
    const val INK = 0xff000000.toInt()
    const val PLAIN_COLOUR = 0xff336699.toInt()

    /** One RGBA8888 pixel: red, opaque. */
    val OPAQUE_RED_PIXEL = byteArrayOf(-1, 0, 0, -1)
  }

  private fun literal(value: Float) = RcFloatWord.literal(value)
}
