package ee.schimke.composeai.rccreation.bridge

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.common.RcPlatformProfiles
import ee.schimke.composeai.rcplayer.protocol.RcCoreText
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcHostAction
import ee.schimke.composeai.rcplayer.protocol.RcHostMetadataAction
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcSkip
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextStyleProperty
import ee.schimke.composeai.rcplayer.protocol.RcWireWriter
import kotlin.test.assertContentEquals
import kotlin.test.assertFalse

private const val ONE_ID = 100
private const val OTHER_ID = 200
private const val HOST_ID = 7

/** The highest level the wire scan reads, so it skips nothing. */
private const val API_LEVEL = 8

/** Two documents are the same when only the numbers of their own ids differ. */
val DocumentIdsTest by testSuite {
  test("other numbers for the same ids make the same document") {
    val expected = document(namesFirstText(firstId = ONE_ID, secondId = OTHER_ID))

    val renumbered = document(namesFirstText(firstId = OTHER_ID, secondId = ONE_ID))

    assertContentEquals(withIdsByOrder(expected), withIdsByOrder(renumbered))
  }

  test("a reference to another id makes another document") {
    val namesFirst = namesFirstText(firstId = ONE_ID, secondId = OTHER_ID)
    val namesSecond = namesFirst.dropLast(1) + RcHostMetadataAction(HOST_ID, OTHER_ID)

    assertDiffer(namesFirst, namesSecond)
  }

  test("an action id is the host's, so another one makes another document") {
    assertDiffer(listOf(RcHostAction(ONE_ID)), listOf(RcHostAction(OTHER_ID)))
  }

  test("another number in a text makes another document") {
    assertDiffer(listOf(RcTextData(ONE_ID, "id=300")), listOf(RcTextData(ONE_ID, "id=400")))
  }

  test("a text that spells its own id keeps it") {
    val spellsItsId = document(listOf(RcTextData(ONE_ID, "$ONE_ID")))

    val renumbered = document(listOf(RcTextData(OTHER_ID, "$ONE_ID")))

    assertContentEquals(withIdsByOrder(spellsItsId), withIdsByOrder(renumbered))
  }

  test("a font axis names a text, whatever its number") {
    val expected = document(textWithFontAxis(axisNameId = ONE_ID, textId = OTHER_ID))

    val renumbered = document(textWithFontAxis(axisNameId = OTHER_ID, textId = ONE_ID))

    assertContentEquals(withIdsByOrder(expected), withIdsByOrder(renumbered))
  }

  test("a font axis that names another text makes another document") {
    val namesAxis = textWithFontAxis(axisNameId = ONE_ID, textId = OTHER_ID)
    val namesText = namesAxis.dropLast(1) + coreText(axisNameId = OTHER_ID, textId = OTHER_ID)

    assertDiffer(namesAxis, namesText)
  }

  test("a condition on the player's version makes another document") {
    val text = RcTextData(ONE_ID, "text")

    assertDiffer(
      listOf(RcSkip(RcSkip.IF_API_LESS_THAN, API_LEVEL, sizeOf(text)), text),
      listOf(text),
    )
  }
}

private fun namesFirstText(firstId: Int, secondId: Int) =
  listOf(
    RcTextData(firstId, "first"),
    RcTextData(secondId, "second"),
    RcHostMetadataAction(HOST_ID, firstId),
  )

private fun textWithFontAxis(axisNameId: Int, textId: Int) =
  listOf(
    RcTextData(axisNameId, "wght"),
    RcTextData(textId, "text"),
    coreText(axisNameId = axisNameId, textId = textId),
  )

private fun coreText(axisNameId: Int, textId: Int) =
  RcCoreText(textId, listOf(RcTextStyleProperty.IntArrayValue(FONT_AXES, listOf(axisNameId))))

private fun sizeOf(operation: RcOperation): Int =
  RcWireWriter().also { RcDocumentCodec.encodeOperation(it, operation) }.size

private fun assertDiffer(some: List<RcOperation>, others: List<RcOperation>) =
  assertFalse(withIdsByOrder(document(some)).contentEquals(withIdsByOrder(document(others))))

private fun document(operations: List<RcOperation>): ByteArray {
  val empty = newDocumentWriter(RcPlatformProfiles.ANDROIDX).encodeToByteArray()
  return RcDocumentCodec.encode(RcDocumentCodec.decode(empty).copy(operations = operations))
}
