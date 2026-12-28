package ee.schimke.composeai.rccreation.bridge

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.common.RcPlatformProfiles
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcHostAction
import ee.schimke.composeai.rcplayer.protocol.RcHostMetadataAction
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import kotlin.test.assertContentEquals
import kotlin.test.assertFalse

private const val ONE_ID = 100
private const val OTHER_ID = 200
private const val HOST_ID = 7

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

  test("a number in a text is not an id") {
    assertDiffer(listOf(RcTextData(ONE_ID, "id=100")), listOf(RcTextData(ONE_ID, "id=200")))
  }
}

private fun namesFirstText(firstId: Int, secondId: Int) =
  listOf(
    RcTextData(firstId, "first"),
    RcTextData(secondId, "second"),
    RcHostMetadataAction(HOST_ID, firstId),
  )

private fun assertDiffer(some: List<RcOperation>, others: List<RcOperation>) =
  assertFalse(withIdsByOrder(document(some)).contentEquals(withIdsByOrder(document(others))))

private fun document(operations: List<RcOperation>): ByteArray {
  val empty = newDocumentWriter(RcPlatformProfiles.ANDROIDX).encodeToByteArray()
  return RcDocumentCodec.encode(RcDocumentCodec.decode(empty).copy(operations = operations))
}
