package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.layout.size
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.DpRect
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.height
import androidx.compose.ui.unit.width
import ee.schimke.composeai.rcplayer.compose.RcDescribedBoxDocuments.box
import ee.schimke.composeai.rcplayer.compose.RcDescribedBoxDocuments.describedAs
import ee.schimke.composeai.rcplayer.compose.RcDescribedBoxDocuments.description
import ee.schimke.composeai.rcplayer.compose.RcDescribedBoxDocuments.document
import ee.schimke.composeai.rcplayer.compose.RcDescribedBoxDocuments.exactSize
import ee.schimke.composeai.rcplayer.compose.RcDescribedBoxDocuments.fillMaxSize
import ee.schimke.composeai.rcplayer.compose.RcDescribedBoxDocuments.height
import ee.schimke.composeai.rcplayer.compose.RcDescribedBoxDocuments.hostFloat
import ee.schimke.composeai.rcplayer.compose.RcDescribedBoxDocuments.literal
import ee.schimke.composeai.rcplayer.compose.RcDescribedBoxDocuments.width
import ee.schimke.composeai.rcplayer.protocol.RcDimensionConstraintsModifier
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcHeightInModifier
import ee.schimke.composeai.rcplayer.protocol.RcHostNames
import ee.schimke.composeai.rcplayer.protocol.RcOffsetModifier
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaddingModifier
import ee.schimke.composeai.rcplayer.protocol.RcWidthInModifier
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import kotlin.test.Test
import kotlin.test.assertEquals

/**
 * AndroidX's `LayoutDimensionBehaviorTest`, ported with its expected values; each test names its
 * source.
 */
@OptIn(ExperimentalTestApi::class)
class RcLayoutDimensionBehaviorTest {
  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-player-compose/src/test/java/androidx/compose/remote/player/compose/embedded/LayoutDimensionBehaviorTest.kt (requiredMinimumCanOverrideTheIncomingParentConstraint).
  @Test
  fun requiredMinimumCanOverrideTheIncomingParentConstraint() {
    val required =
      RcDimensionConstraintsModifier(
        type = RcDimensionConstraintsModifier.REQUIRED_HORIZONTAL,
        minimum = literal(REQUIRED_MINIMUM),
        maximum = literal(UNSET),
      )

    val width = measuredTargetWidth(required)

    assertEquals(REQUIRED_MINIMUM.dp, width)
  }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-player-compose/src/test/java/androidx/compose/remote/player/compose/embedded/LayoutDimensionBehaviorTest.kt (requiredVerticalMinimumCanOverrideTheIncomingParentConstraint).
  @Test
  fun requiredVerticalMinimumCanOverrideTheIncomingParentConstraint() {
    val required =
      RcDimensionConstraintsModifier(
        type = RcDimensionConstraintsModifier.REQUIRED_VERTICAL,
        minimum = literal(REQUIRED_MINIMUM),
        maximum = literal(UNSET),
      )

    val height = measuredTargetHeight(required)

    assertEquals(REQUIRED_MINIMUM.dp, height)
  }

  // AndroidX's embedded player: `requiredWidthIn(min, max)` (WidthModifier.kt:116-117, 4cd983e9).
  @Test
  fun requiredRangeCanOverrideTheIncomingParentConstraint() {
    val required =
      RcDimensionConstraintsModifier(
        type = RcDimensionConstraintsModifier.REQUIRED_HORIZONTAL,
        minimum = literal(RANGE_PAST_PLAYER_MINIMUM),
        maximum = literal(RANGE_PAST_PLAYER_MAXIMUM),
      )

    val width = measuredTargetWidth(required)

    assertEquals(RANGE_PAST_PLAYER_MINIMUM.dp, width)
  }

  // AndroidX's embedded player: `requiredHeightIn(min, max)` (WidthModifier.kt:119-120, 4cd983e9).
  @Test
  fun requiredVerticalRangeCanOverrideTheIncomingParentConstraint() {
    val required =
      RcDimensionConstraintsModifier(
        type = RcDimensionConstraintsModifier.REQUIRED_VERTICAL,
        minimum = literal(RANGE_PAST_PLAYER_MINIMUM),
        maximum = literal(RANGE_PAST_PLAYER_MAXIMUM),
      )

    val height = measuredTargetHeight(required)

    assertEquals(RANGE_PAST_PLAYER_MINIMUM.dp, height)
  }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-player-compose/src/test/java/androidx/compose/remote/player/compose/embedded/LayoutDimensionBehaviorTest.kt (fillParentMaxWidthUsesTheAvailableWidth).
  @Test
  fun fillParentMaxWidthUsesTheAvailableWidth() {
    val width = measuredTargetWidth(width(RcDimensionType.FILL_PARENT_MAX_WIDTH, 1f))

    assertEquals(PLAYER_LONG_SIDE.dp, width)
  }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-player-compose/src/test/java/androidx/compose/remote/player/compose/embedded/LayoutDimensionBehaviorTest.kt (fillMaxWidthPreservesItsFraction).
  @Test
  fun fillMaxWidthPreservesItsFraction() {
    val width = measuredTargetWidth(width(RcDimensionType.FILL, HALF))

    assertEquals((PLAYER_LONG_SIDE * HALF).dp, width)
  }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-player-compose/src/test/java/androidx/compose/remote/player/compose/embedded/LayoutDimensionBehaviorTest.kt (fillParentMaxHeightUsesTheAvailableHeight).
  @Test
  fun fillParentMaxHeightUsesTheAvailableHeight() {
    val height = measuredTargetHeight(height(RcDimensionType.FILL_PARENT_MAX_HEIGHT, 1f))

    assertEquals(PLAYER_LONG_SIDE.dp, height)
  }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-player-compose/src/test/java/androidx/compose/remote/player/compose/embedded/LayoutDimensionBehaviorTest.kt (fillMaxHeightPreservesItsFraction).
  @Test
  fun fillMaxHeightPreservesItsFraction() {
    val height = measuredTargetHeight(height(RcDimensionType.FILL, HALF))

    assertEquals((PLAYER_LONG_SIDE * HALF).dp, height)
  }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-player-compose/src/test/java/androidx/compose/remote/player/compose/embedded/LayoutDimensionBehaviorTest.kt (dynamicWidthInRespondsToVariableUpdates).
  @Test
  fun dynamicWidthInRespondsToVariableUpdates() {
    val widthIn =
      RcWidthInModifier(minimum = literal(0f), maximum = rcFloatReference(HOST_FLOAT_ID))
    val document =
      hostDrivenTarget(
        initial = WIDTH_IN_INITIAL_MAXIMUM,
        modifiers = listOf(describedAs(TARGET_TEXT_ID), widthIn) + exactSize(BIG_SIZE, BIG_SIZE),
      )

    val widths =
      measureBeforeAndAfterAHostWrite(document, DYNAMIC_PLAYER_SIDE, WIDTH_IN_WRITTEN_MAXIMUM) {
        boundsOf(TARGET).width
      }

    assertEquals(WIDTH_IN_INITIAL_MAXIMUM.dp to WIDTH_IN_WRITTEN_MAXIMUM.dp, widths)
  }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-player-compose/src/test/java/androidx/compose/remote/player/compose/embedded/LayoutDimensionBehaviorTest.kt (dynamicHeightInRespondsToVariableUpdates).
  @Test
  fun dynamicHeightInRespondsToVariableUpdates() {
    val heightIn =
      RcHeightInModifier(minimum = literal(0f), maximum = rcFloatReference(HOST_FLOAT_ID))
    val document =
      hostDrivenTarget(
        initial = HEIGHT_IN_INITIAL_MAXIMUM,
        modifiers = listOf(describedAs(TARGET_TEXT_ID), heightIn) + exactSize(BIG_SIZE, BIG_SIZE),
      )

    val heights =
      measureBeforeAndAfterAHostWrite(document, DYNAMIC_PLAYER_SIDE, HEIGHT_IN_WRITTEN_MAXIMUM) {
        boundsOf(TARGET).height
      }

    assertEquals(HEIGHT_IN_INITIAL_MAXIMUM.dp to HEIGHT_IN_WRITTEN_MAXIMUM.dp, heights)
  }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-player-compose/src/test/java/androidx/compose/remote/player/compose/embedded/LayoutDimensionBehaviorTest.kt (dynamicOffsetRespondsToVariableUpdates).
  @Test
  fun dynamicOffsetRespondsToVariableUpdates() {
    val offset = RcOffsetModifier(rcFloatReference(HOST_FLOAT_ID), literal(0f))
    val document =
      hostDrivenTarget(
        initial = OFFSET_INITIAL,
        modifiers =
          listOf(offset) +
            exactSize(OFFSET_BOX_SIZE, OFFSET_BOX_SIZE) +
            describedAs(TARGET_TEXT_ID),
      )

    val lefts =
      measureBeforeAndAfterAHostWrite(document, OFFSET_PLAYER_SIDE, OFFSET_WRITTEN) {
        boundsOf(TARGET).left
      }

    assertEquals(OFFSET_INITIAL.dp to OFFSET_WRITTEN.dp, lefts)
  }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-player-compose/src/test/java/androidx/compose/remote/player/compose/embedded/LayoutDimensionBehaviorTest.kt (dynamicPaddingRespondsToVariableUpdates).
  @Test
  fun dynamicPaddingRespondsToVariableUpdates() {
    val padding =
      RcPaddingModifier(
        left = rcFloatReference(HOST_FLOAT_ID),
        top = literal(0f),
        right = literal(0f),
        bottom = literal(0f),
      )
    val child =
      box(CHILD_ID, exactSize(PADDED_CHILD_SIZE, PADDED_CHILD_SIZE) + describedAs(TARGET_TEXT_ID))
    val document =
      document(
        box(TARGET_ID, listOf(padding), child),
        constants =
          hostFloat(HOST_FLOAT_ID, HOST_FLOAT_NAME, PADDING_INITIAL) +
            description(TARGET_TEXT_ID, TARGET),
      )

    val lefts =
      measureBeforeAndAfterAHostWrite(document, OFFSET_PLAYER_SIDE, PADDING_WRITTEN) {
        boundsOf(TARGET).left
      }

    assertEquals(PADDING_INITIAL.dp to PADDING_WRITTEN.dp, lefts)
  }

  /** The source's `assertMeasuredWidth`: the target's width in a 100 x 50 player. */
  private fun measuredTargetWidth(modifier: RcOperation): Dp =
    measuredTarget(modifier, Size(PLAYER_LONG_SIDE, PLAYER_SHORT_SIDE)).width

  /** The source's `assertMeasuredHeight`: the target's height in a 50 x 100 player. */
  private fun measuredTargetHeight(modifier: RcOperation): Dp =
    measuredTarget(modifier, Size(PLAYER_SHORT_SIDE, PLAYER_LONG_SIDE)).height

  /** A 10 x 10 target after [modifier], in a box filling a player of [playerSize]. */
  private fun measuredTarget(modifier: RcOperation, playerSize: Size): DpRect {
    var bounds: DpRect? = null
    runSkikoComposeUiTest(size = playerSize, density = UNIT_DENSITY) {
      val target =
        box(
          TARGET_ID,
          listOf(describedAs(TARGET_TEXT_ID), modifier) + exactSize(SMALL_SIZE, SMALL_SIZE),
        )
      val document =
        document(
          box(OUTER_ID, fillMaxSize, target),
          constants = listOf(description(TARGET_TEXT_ID, TARGET)),
        )
      setContent {
        RcComposePlayer(
          document,
          modifier = Modifier.size(width = playerSize.width.dp, height = playerSize.height.dp),
        )
      }

      bounds = boundsOf(TARGET)
    }
    return requireNotNull(bounds)
  }

  /** A target box with [modifiers], reading the host float that starts at [initial]. */
  private fun hostDrivenTarget(initial: Float, modifiers: List<RcOperation>): RcDocument =
    document(
      box(TARGET_ID, modifiers),
      constants =
        hostFloat(HOST_FLOAT_ID, HOST_FLOAT_NAME, initial) + description(TARGET_TEXT_ID, TARGET),
    )

  /** [measure] in a [playerSide] square player, before and after the host writes [written]. */
  private fun <T> measureBeforeAndAfterAHostWrite(
    document: RcDocument,
    playerSide: Float,
    written: Float,
    measure: ComposeUiTest.() -> T,
  ): Pair<T, T> {
    var measured: Pair<T, T>? = null
    runSkikoComposeUiTest(size = Size(playerSide, playerSide), density = UNIT_DENSITY) {
      val namedValues = mutableStateMapOf<String, RcNamedValue>()
      setContent {
        RcComposePlayer(
          document,
          modifier = Modifier.size(playerSide.dp),
          namedValues = namedValues,
        )
      }
      val before = measure()

      namedValues[RcHostNames.userName(HOST_FLOAT_NAME)] = RcNamedValue.FloatValue(written)
      waitForIdle()

      measured = before to measure()
    }
    return requireNotNull(measured)
  }

  private companion object {
    /** The source runs at mdpi: a dp is a pixel. */
    val UNIT_DENSITY = Density(1f)

    const val TARGET = "target"
    const val TARGET_TEXT_ID = 40
    const val OUTER_ID = 10
    const val TARGET_ID = 20
    const val CHILD_ID = 30
    const val HOST_FLOAT_ID = 50
    const val HOST_FLOAT_NAME = "size"

    /** AndroidX's "no bound" for a dimension constraint. */
    const val UNSET = -1f

    /** The source's `assertMeasured*` players: `Modifier.size(100.dp, 50.dp)` and its turn. */
    const val PLAYER_LONG_SIDE = 100f
    const val PLAYER_SHORT_SIDE = 50f

    /** The source's exact size after the modifier under test, and its required minimum. */
    const val SMALL_SIZE = 10f
    const val REQUIRED_MINIMUM = 80f

    /** A required range wider than the player's long side, so only a required one exceeds it. */
    const val RANGE_PAST_PLAYER_MINIMUM = 120f
    const val RANGE_PAST_PLAYER_MAXIMUM = 140f
    const val HALF = 0.5f

    /** The source's dynamic `widthIn` / `heightIn` case: a 200 px box in a 300 px player. */
    const val DYNAMIC_PLAYER_SIDE = 300f
    const val BIG_SIZE = 200f
    const val WIDTH_IN_INITIAL_MAXIMUM = 100f
    const val WIDTH_IN_WRITTEN_MAXIMUM = 60f
    const val HEIGHT_IN_INITIAL_MAXIMUM = 120f
    const val HEIGHT_IN_WRITTEN_MAXIMUM = 75f

    /** The source's offset and padding cases: a 200 px player. */
    const val OFFSET_PLAYER_SIDE = 200f
    const val OFFSET_BOX_SIZE = 50f
    const val OFFSET_INITIAL = 15f
    const val OFFSET_WRITTEN = 30f
    const val PADDED_CHILD_SIZE = 40f
    const val PADDING_INITIAL = 10f
    const val PADDING_WRITTEN = 25f
  }
}
