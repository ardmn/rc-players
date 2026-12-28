package ee.schimke.composeai.rcplayer.runtime

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcIntegerConstant
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcValueFloatChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcValueIntegerChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcValueStringChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import kotlin.test.assertEquals

/** [RcPlayerState.carryFrom]: what a document's actions changed outlives the version it ran in. */
val RcPlayerStateCarryTest by testSuite {
  test("an actions values carry into the next version") {
    val before = stateOf(*first).apply { act() }
    // The next version adds a value and changes one no action touched.
    val after = stateOf(*first, RcIntegerConstant(90, 3)).apply { carryFrom(before) { it } }
    assertEquals(4, after.integer(50))
    assertEquals(9f, after.float(60))
    assertEquals(9, after.integer(60), "the view of the float an integer expression reads")
    assertEquals("on", after.text(70))
    assertEquals(3, after.integer(90))
  }

  test("values follow their renumbered ids") {
    val before = stateOf(*first).apply { act() }
    val moved =
      arrayOf<RcOperation>(
        RcIntegerConstant(51, 1),
        RcFloatConstant(61, RcFloatWord.literal(2f)),
        RcTextData(71, "off"),
        RcTextData(72, "on"),
      )
    val after = stateOf(*moved).apply { carryFrom(before) { it + 1 } }
    assertEquals(4, after.integer(51))
    assertEquals(9f, after.float(61))
    assertEquals("on", after.text(71))
  }

  test("a changed declaration starts from the new value") {
    val before = stateOf(*first).apply { act() }
    val changed =
      arrayOf<RcOperation>(
        RcIntegerConstant(50, 2),
        RcFloatConstant(60, RcFloatWord.literal(2f)),
        RcTextData(70, "idle"),
        RcTextData(71, "on"),
      )
    val after = stateOf(*changed).apply { carryFrom(before) { it } }
    assertEquals(2, after.integer(50), "the document changed it")
    assertEquals(9f, after.float(60), "the action's value")
    assertEquals("idle", after.text(70), "the document changed it")
  }

  test("a value no action changed is the new documents") {
    val before = stateOf(*first)
    val after =
      stateOf(RcIntegerConstant(50, 1), RcIntegerConstant(80, 8)).apply {
        carryFrom(before) { it }
      }
    assertEquals(8, after.integer(80))
  }

  test("ids outside the document range never carry") {
    val before =
      stateOf(RcIntegerConstant(10, 1)).apply { click(RcValueIntegerChangeAction(10, 4)) }
    val after = stateOf(RcIntegerConstant(10, 1)).apply { carryFrom(before) { it } }
    assertEquals(1, after.integer(10), "a system variable's id is the player's, not the document's")
  }
}

private fun stateOf(vararg operations: RcOperation) =
  RcPlayerState(RcPlayerStateSeed(RcDocument(RcHeader(RcVersion(1, 0, 0)), operations.toList())))

private fun RcPlayerState.click(vararg actions: RcOperation) =
  executeClick(RcClickActionBlock(actions.map { RcLinkedNode.Operation(it) }))

private val first =
  arrayOf<RcOperation>(
    RcIntegerConstant(50, 1),
    RcFloatConstant(60, RcFloatWord.literal(2f)),
    RcTextData(70, "off"),
    RcTextData(71, "on"),
    RcIntegerConstant(80, 7),
  )

private fun RcPlayerState.act() =
  click(
    RcValueIntegerChangeAction(50, 4),
    RcValueFloatChangeAction(60, RcFloatWord.literal(9f)),
    RcValueStringChangeAction(70, 71),
  )
