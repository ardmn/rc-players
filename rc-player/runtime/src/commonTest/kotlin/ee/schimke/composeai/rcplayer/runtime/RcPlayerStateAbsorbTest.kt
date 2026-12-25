package ee.schimke.composeai.rcplayer.runtime

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcColorConstant
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcIntegerConstant
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcValueIntegerChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertSame
import kotlin.test.assertTrue

/**
 * [RcPlayerState.absorb]: a state takes a later version that changed only plain values (and layout,
 * which it holds nothing of) in place, keeping what the document's actions changed.
 */
val RcPlayerStateAbsorbTest by testSuite {
  test("a version that adds changes and removes values is taken in place") {
    val state = RcPlayerState(seedOf(*first))
    val next =
      seedOf(
        RcIntegerConstant(50, 1),
        RcFloatConstant(60, RcFloatWord.literal(3f)),
        RcTextData(70, "Bread"),
        RcTextData(71, "Cheese"),
      )
    assertTrue(state.absorb(next))
    state.beginFrame()
    assertSame(next.document, state.document)
    assertEquals(1, state.integer(50))
    assertEquals(3f, state.float(60))
    assertEquals("Bread", state.text(70))
    assertEquals("Cheese", state.text(71))
    assertNull(state.storedColor(80), "a value the version no longer declares is forgotten")
  }

  test("what an action set is kept unless the version changed its declaration") {
    val state = RcPlayerState(seedOf(*first, RcIntegerConstant(51, 5)))
    state.executeClick(
      RcClickActionBlock(
        listOf(
          RcLinkedNode.Operation(RcValueIntegerChangeAction(50, 4)),
          RcLinkedNode.Operation(RcValueIntegerChangeAction(51, 6)),
        ),
      ),
    )
    // The version changes 51's declaration, and adds a text: 50 keeps the action's value.
    assertTrue(state.absorb(seedOf(*first, RcIntegerConstant(51, 8), RcTextData(72, "Dates"))))
    assertEquals(4, state.integer(50))
    assertEquals(8, state.integer(51), "the document changed it")
  }

  test("anything else the state indexes needs a state of its own") {
    val expression = RcFloatExpression(90, listOf(RcFloatWord.literal(1f)), null)
    val state = RcPlayerState(seedOf(*first, expression))
    val changed = RcFloatExpression(90, listOf(RcFloatWord.literal(2f)), null)
    assertFalse(state.absorb(seedOf(*first, changed)), "a changed expression")
    assertFalse(state.absorb(seedOf(*first)), "a removed expression")
    assertSame(state.document.operations.last(), expression, "nothing changed")
  }

  test("a named variables value is the hosts and needs a state of its own") {
    val named = RcNamedVariable(70, RcNamedVariable.STRING_TYPE, "label")
    val seed = seedOf(*first, named)
    val next =
      seedOf(
        RcIntegerConstant(50, 1),
        RcFloatConstant(60, RcFloatWord.literal(2f)),
        RcTextData(70, "Bread"),
        RcColorConstant(80, 0xFF0000FF.toInt()),
        named,
      )
    assertFalse(seed.continuesInPlace(next))
    assertFalse(RcPlayerState(seed).absorb(next))
  }
}

private fun seedOf(vararg operations: RcOperation) =
  RcPlayerStateSeed(RcDocument(RcHeader(RcVersion(1, 0, 0)), operations.toList()))

private val first =
  arrayOf<RcOperation>(
    RcIntegerConstant(50, 1),
    RcFloatConstant(60, RcFloatWord.literal(2f)),
    RcTextData(70, "Apples"),
    RcColorConstant(80, 0xFF0000FF.toInt()),
  )
