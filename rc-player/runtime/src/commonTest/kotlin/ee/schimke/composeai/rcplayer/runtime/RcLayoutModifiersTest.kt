package ee.schimke.composeai.rcplayer.runtime

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcOffsetModifier
import ee.schimke.composeai.rcplayer.protocol.RcScrollModifier
import kotlin.test.assertEquals
import kotlin.test.assertNull

/**
 * The deprecated `scroll` and `scrollPosition` arguments and the `scrolls` lists describe the same
 * thing: code that still passes only the single scroll, to the constructor or to `copy`, gets that
 * scroll in the lists the player reads.
 */
@Suppress("DEPRECATION")
val RcLayoutModifiersTest by testSuite {
  test("the deprecated constructor arguments become the lists") {
    val modifiers =
      RcLayoutModifiers(ordered = listOf(offset), scroll = vertical, scrollPosition = 1)
    assertEquals(listOf(vertical), modifiers.scrolls)
    assertEquals(listOf(1), modifiers.scrollPositions)
    assertEquals(vertical, modifiers.scroll)
    assertEquals(1, modifiers.scrollPosition)
  }

  /** A scroll with no position has always been applied after every operation. */
  test("a deprecated scroll without a position goes after every operation") {
    val modifiers = RcLayoutModifiers(ordered = listOf(offset), scroll = vertical)
    assertEquals(listOf(1), modifiers.scrollPositions)
  }

  test("the lists name the deprecated fields") {
    val modifiers =
      RcLayoutModifiers(scrolls = listOf(vertical, horizontal), scrollPositions = listOf(0, 1))
    assertEquals(horizontal, modifiers.scroll)
    assertEquals(1, modifiers.scrollPosition)
  }

  test("copying with the deprecated scroll replaces the lists") {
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
  testSuite("copying with empty lists removes every scroll") {
    for (modifiers in
      listOf(
        RcLayoutModifiers(scrolls = listOf(vertical, horizontal), scrollPositions = listOf(0, 0)),
        RcLayoutModifiers(scroll = vertical, scrollPosition = 0),
      )) {
      test("$modifiers") {
        val copied = modifiers.copy(scrolls = emptyList(), scrollPositions = emptyList())
        assertEquals(emptyList(), copied.scrolls)
        assertEquals(emptyList(), copied.scrollPositions)
        assertNull(copied.scroll)
        assertNull(copied.scrollPosition)
      }
    }
  }

  test("copying anything else keeps every scroll") {
    val modifiers =
      RcLayoutModifiers(scrolls = listOf(vertical, horizontal), scrollPositions = listOf(0, 0))
    val copied = modifiers.copy(ordered = listOf(offset))
    assertEquals(listOf(vertical, horizontal), copied.scrolls)
    assertEquals(listOf(0, 0), copied.scrollPositions)
    assertEquals(modifiers.copy(), modifiers)
    assertEquals(modifiers.copy().hashCode(), modifiers.hashCode())
  }

  test("destructuring still reads every field") {
    val modifiers =
      RcLayoutModifiers(scrolls = listOf(vertical, horizontal), scrollPositions = listOf(0, 1))
    assertEquals(horizontal, modifiers.component15())
    assertEquals(listOf(vertical, horizontal), modifiers.component21())
    assertEquals(listOf(0, 1), modifiers.component22())
  }
}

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
