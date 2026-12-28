package ee.schimke.composeai.rcplayer.runtime

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcComponentValue
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcExtendedOpcode
import ee.schimke.composeai.rcplayer.protocol.RcExtensionBody
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextMerge
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import kotlin.test.assertEquals

/** A container that plays its body twice. */
private data object Twice : RcExtensionOperation {
  override val extensionId = "com.example.twice"
  override val opcode = RcExtendedOpcode.of(0x5A5B, 1)
  override val opensContainer = true

  override fun expand(body: RcExtensionBody) {
    repeat(2) { body.repeat() }
  }
}

/** What two copies of [body] are, once linked. */
private fun copies(vararg body: RcOperation): List<RcOperation> =
  RcDocumentLinker.link(
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 20, legacyHeight = 20, modern = false),
        listOf(Twice) + body + RcNoArg(RcOpcodes.CONTAINER_END),
      ),
    )
    .operations
    .map { (it as RcLinkedNode.Operation).operation }

val RcExtensionContainerLinkTest by testSuite {
  test("a copy can name an id ahead of its declaration") {
    val made = copies(RcTextMerge(44, 45, 45), RcTextData(45, "later"))
    val declared = made.filterIsInstance<RcTextData>().map { it.id }
    assertEquals(2, declared.toSet().size)
    assertEquals(declared, made.filterIsInstance<RcTextMerge>().map { it.leftId })
  }

  test("each copy that measures itself has a value of its own") {
    val made = copies(RcComponentValue(RcComponentValue.WIDTH, 60, 61))
    assertEquals(2, made.filterIsInstance<RcComponentValue>().map { it.valueId }.toSet().size)
  }
}
