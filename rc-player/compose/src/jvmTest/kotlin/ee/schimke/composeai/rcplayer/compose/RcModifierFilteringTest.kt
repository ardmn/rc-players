package ee.schimke.composeai.rcplayer.compose

import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcOffsetModifier
import ee.schimke.composeai.rcplayer.protocol.RcPaddingModifier
import ee.schimke.composeai.rcplayer.protocol.RcScrollModifier
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import ee.schimke.composeai.rcplayer.runtime.RcLayoutModifiers
import ee.schimke.composeai.rcplayer.runtime.RcScrollBlock
import kotlin.test.Test
import kotlin.test.assertEquals

/**
 * The ordered list and the scroll positions have to move together.
 *
 * Each of `scrollPositions` counts the operations that precede the scroll in wire order, so it is
 * an index into `ordered`. A filter that drops an operation from in front of it leaves the index
 * pointing at the wrong place — `padding -> scroll -> offset` became `[offset]` with the position
 * still at 1, and the scroll was then appended after the offset, reversing the two.
 */
class RcModifierFilteringTest {
  private val padding =
    RcPaddingModifier(
      RcFloatWord.literal(4f),
      RcFloatWord.literal(4f),
      RcFloatWord.literal(4f),
      RcFloatWord.literal(4f),
    )
  private val offset = RcOffsetModifier(RcFloatWord.literal(1f), RcFloatWord.literal(2f))
  private val fill = RcWidthModifier(RcDimensionType.FILL, RcFloatWord.literal(1f))

  @Test
  fun droppingPaddingMovesTheScrollPositionWithIt() {
    val modifiers =
      RcLayoutModifiers(
        ordered = listOf(padding, offset),
        padding = listOf(padding),
        scrollPositions = listOf(1),
      )
    val filtered = modifiers.withoutPadding()
    assertEquals(listOf(offset), filtered.ordered)
    assertEquals(
      listOf(0),
      filtered.scrollPositions,
      "the scroll position did not follow the removed padding",
    )
  }

  @Test
  fun droppingDimensionsMovesTheScrollPositionWithIt() {
    val modifiers =
      RcLayoutModifiers(ordered = listOf(fill, offset), width = fill, scrollPositions = listOf(1))
    val filtered = modifiers.withoutDimensions()
    assertEquals(listOf(offset), filtered.ordered)
    assertEquals(listOf(0), filtered.scrollPositions)
  }

  @Test
  fun anOperationRemovedAfterTheScrollLeavesThePositionAlone() {
    val modifiers =
      RcLayoutModifiers(
        ordered = listOf(offset, padding),
        padding = listOf(padding),
        scrollPositions = listOf(0),
      )
    val filtered = modifiers.withoutPadding()
    assertEquals(listOf(offset), filtered.ordered)
    assertEquals(listOf(0), filtered.scrollPositions)
  }

  @Test
  fun droppingPaddingMovesThePressHandlerPositionWithIt() {
    val modifiers =
      RcLayoutModifiers(
        ordered = listOf(padding, offset),
        padding = listOf(padding),
        pressHandlerPosition = 1,
      )
    val filtered = modifiers.withoutPadding()
    assertEquals(listOf(offset), filtered.ordered)
    assertEquals(
      0,
      filtered.pressHandlerPosition,
      "the handler would otherwise move after the offset written behind it",
    )
    assertEquals(
      null,
      RcLayoutModifiers(ordered = listOf(padding)).withoutPadding().pressHandlerPosition,
    )
  }

  @Test
  fun aDocumentWithoutScrollKeepsANullPosition() {
    val modifiers = RcLayoutModifiers(ordered = listOf(padding, offset), padding = listOf(padding))
    assertEquals(emptyList(), modifiers.withoutPadding().scrollPositions)
    assertEquals(listOf(offset), modifiers.withoutPadding().ordered)
  }

  /** `padding -> verticalScroll -> padding -> horizontalScroll -> offset`: each scroll moves. */
  @Test
  fun droppingPaddingMovesEveryScrollPosition() {
    val modifiers =
      RcLayoutModifiers(
        ordered = listOf(padding, padding, offset),
        padding = listOf(padding, padding),
        scrollPositions = listOf(1, 2),
      )
    val filtered = modifiers.withoutPadding()
    assertEquals(listOf(offset), filtered.ordered)
    assertEquals(listOf(0, 0), filtered.scrollPositions)
  }

  /** The deprecated single position still follows, for readers that have not moved to the list. */
  @Suppress("DEPRECATION")
  @Test
  fun theDeprecatedPositionStillMoves() {
    val scroll =
      RcScrollBlock(
        RcScrollModifier(
          RcScrollModifier.VERTICAL,
          RcFloatWord.literal(0f),
          RcFloatWord.literal(0f),
          RcFloatWord.literal(0f),
        ),
        emptyList(),
      )
    val modifiers =
      RcLayoutModifiers(
        ordered = listOf(padding, offset),
        padding = listOf(padding),
        scroll = scroll,
        scrollPosition = 1,
      )
    val filtered = modifiers.withoutPadding()
    assertEquals(0, filtered.scrollPosition)
    assertEquals(listOf(scroll), filtered.scrolls)
  }
}
