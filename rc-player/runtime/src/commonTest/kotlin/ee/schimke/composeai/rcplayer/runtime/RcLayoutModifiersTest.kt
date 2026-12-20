package ee.schimke.composeai.rcplayer.runtime

import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcOffsetModifier
import ee.schimke.composeai.rcplayer.protocol.RcScrollModifier
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

/**
 * The deprecated `scroll` and `scrollPosition` arguments and the `scrolls` lists describe the same
 * thing: code that still passes only the single scroll, to the constructor or to `copy`, gets that
 * scroll in the lists the player reads.
 */
@Suppress("DEPRECATION")
class RcLayoutModifiersTest {
  private fun scroll(direction: Int) =
    RcScrollBlock(
      RcScrollModifier(
        direction,
        RcFloatWord.literal(0f),
        RcFloatWord.literal(0f),
        RcFloatWord.literal(0f),
      ),
      emptyList(),
    )

  private val vertical = scroll(RcScrollModifier.VERTICAL)
  private val horizontal = scroll(RcScrollModifier.HORIZONTAL)
  private val offset = RcOffsetModifier(RcFloatWord.literal(1f), RcFloatWord.literal(2f))

  @Test
  fun theDeprecatedConstructorArgumentsBecomeTheLists() {
    val modifiers =
      RcLayoutModifiers(ordered = listOf(offset), scroll = vertical, scrollPosition = 1)
    assertEquals(listOf(vertical), modifiers.scrolls)
    assertEquals(listOf(1), modifiers.scrollPositions)
    assertEquals(vertical, modifiers.scroll)
    assertEquals(1, modifiers.scrollPosition)
  }

  /** A scroll with no position has always been applied after every operation. */
  @Test
  fun aDeprecatedScrollWithoutAPositionGoesAfterEveryOperation() {
    val modifiers = RcLayoutModifiers(ordered = listOf(offset), scroll = vertical)
    assertEquals(listOf(1), modifiers.scrollPositions)
  }

  @Test
  fun theListsNameTheDeprecatedFields() {
    val modifiers =
      RcLayoutModifiers(scrolls = listOf(vertical, horizontal), scrollPositions = listOf(0, 1))
    assertEquals(horizontal, modifiers.scroll)
    assertEquals(1, modifiers.scrollPosition)
  }

  @Test
  fun copyingWithTheDeprecatedScrollReplacesTheLists() {
    val modifiers =
      RcLayoutModifiers(scrolls = listOf(vertical, horizontal), scrollPositions = listOf(0, 0))
    val copied = modifiers.copy(scroll = vertical, scrollPosition = 0)
    assertEquals(listOf(vertical), copied.scrolls)
    assertEquals(listOf(0), copied.scrollPositions)

    val removed = modifiers.copy(scroll = null)
    assertEquals(emptyList(), removed.scrolls)
    assertNull(removed.scroll)
  }

  /** The new API removes scrolling with empty lists; the deprecated defaults must not undo it. */
  @Test
  fun copyingWithEmptyListsRemovesEveryScroll() {
    for (modifiers in
      listOf(
        RcLayoutModifiers(scrolls = listOf(vertical, horizontal), scrollPositions = listOf(0, 0)),
        RcLayoutModifiers(scroll = vertical, scrollPosition = 0),
      )) {
      val copied = modifiers.copy(scrolls = emptyList(), scrollPositions = emptyList())
      assertEquals(emptyList(), copied.scrolls)
      assertEquals(emptyList(), copied.scrollPositions)
      assertNull(copied.scroll)
      assertNull(copied.scrollPosition)
    }
  }

  @Test
  fun copyingAnythingElseKeepsEveryScroll() {
    val modifiers =
      RcLayoutModifiers(scrolls = listOf(vertical, horizontal), scrollPositions = listOf(0, 0))
    val copied = modifiers.copy(ordered = listOf(offset))
    assertEquals(listOf(vertical, horizontal), copied.scrolls)
    assertEquals(listOf(0, 0), copied.scrollPositions)
    assertEquals(modifiers.copy(), modifiers)
    assertEquals(modifiers.copy().hashCode(), modifiers.hashCode())
  }

  @Test
  fun destructuringStillReadsEveryField() {
    val modifiers =
      RcLayoutModifiers(scrolls = listOf(vertical, horizontal), scrollPositions = listOf(0, 1))
    assertEquals(horizontal, modifiers.component15())
    assertEquals(listOf(vertical, horizontal), modifiers.component21())
    assertEquals(listOf(0, 1), modifiers.component22())
  }
}
