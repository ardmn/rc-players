package ee.schimke.composeai.rcplayer.editstream

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcDrawText
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWireIdField
import ee.schimke.composeai.rcplayer.protocol.RcWireLimits
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNotSame
import kotlin.test.assertSame
import kotlin.test.assertTrue

/**
 * The index both ends of a stream hold, and a changeset replayed onto it, on every platform the
 * players run on: the scan finds each operation and its ids, a renumbering is a remap, and a
 * changeset for another document, or one that claims more than it carries, fails.
 */
val RcWireIndexTest by testSuite {
  test("a scan finds each operation and the ids it names") {
    val index = RcWireIndex.of(before)
    assertEquals(7, index.operationCount)
    for (i in 1 until index.operationCount) assertEquals(index.end(i - 1), index.start(i))
    // TextData declares its id; DrawTextRun names it.
    assertEquals(listOf(42), (0 until index.idFieldCount(1)).map { index.idFieldValue(1, it) })
    assertEquals(listOf(42), (0 until index.idFieldCount(2)).map { index.idFieldValue(2, it) })
    assertEquals(RcWireIdField.FULL, index.idFieldKind(2, 0))
    assertEquals(RcDocumentCodec.decode(before), index.document())
  }

  test("a changeset keeps every operation it left alone") {
    val after = bytes((label(42, "Wi-Fi", 10f) + label(44, "10:42", 30f)))
    val previous = RcWireIndex.of(before)
    val replayed = replay(previous, RcChangeset.derive(previous, RcWireIndex.of(after)))
    assertContentEquals(after, replayed.bytes)
    // What was kept is the same decoded instance; what was rewritten is decoded afresh.
    assertSame(previous.operation(1), replayed.operation(1))
    assertNotSame(previous.operation(5), replayed.operation(3))
    assertEquals(RcDocumentCodec.decode(after), replayed.document())
  }

  test("a remap moves every id an insertion renumbered") {
    // A label declared first renumbers the three after it.
    val after =
      bytes(
        (label(42, "Airplane", 5f) +
          label(43, "Wi-Fi", 10f) +
          label(44, "Bluetooth", 20f) +
          label(45, "10:41", 30f)),
      )
    val previous = RcWireIndex.of(before)
    val changeset = RcChangeset.derive(previous, RcWireIndex.of(after))
    assertEquals("RcIdRemap(42+1)", RcChangeset.remapOf(changeset).toString())
    // The new label and the framing: nothing for the six renumbered operations.
    assertTrue(changeset.size <= 47 + 20, "${changeset.size} bytes")
    val replayed = replay(previous, changeset)
    assertContentEquals(after, replayed.bytes)
    assertEquals(RcDocumentCodec.decode(after), replayed.document())
  }

  test("a changeset for another document fails rather than make a different one") {
    val after = bytes(label(42, "Wi-Fi", 10f))
    val previous = RcWireIndex.of(before)
    val changeset = RcChangeset.derive(previous, RcWireIndex.of(after))
    assertContentEquals(after, replay(previous, changeset).bytes)
    // The same shape, one letter different: what the changeset keeps is the wrong bytes, and the
    // hash says so.
    val other =
      RcWireIndex.of(
        bytes((label(42, "Wi-Fo", 10f) + label(43, "Bluetooth", 20f) + label(44, "10:41", 30f))),
      )
    assertFailsWith<IllegalArgumentException> { replay(other, changeset) }
  }

  /** A remap step count read off the packet must fit the bytes left, before it sizes arrays. */
  test("a remap step count past the packet fails before allocating") {
    val previous = RcWireIndex.of(before)
    val changeset =
      byteArrayOf(RcChangeset.CHANGESET.toByte()) +
        varint(previous.operationCount) +
        byteArrayOf(0, 0, 0, 0) +
        varint(before.size) +
        varint(0x0fffffff)
    val failure = assertFailsWith<IllegalArgumentException> { replay(previous, changeset) }
    assertTrue(failure.message!!.contains("remap steps"), failure.message)
  }

  /** Runs that each fit the limit are still held to it together, copied and scanned alike. */
  test("the operation limit covers every run together") {
    val previous = RcWireIndex.of(before)
    val builder =
      RcWireIndex.Builder(ByteArray(0), 4, RcWireLimits(maxDocumentBytes = 1, maxOperations = 10))
    builder.copyRun(previous, 0, 7, 0)
    val failure = assertFailsWith<IllegalArgumentException> { builder.copyRun(previous, 0, 7, 0) }
    assertTrue(failure.message!!.contains("More than 10 operations"), failure.message)
  }

  /** A host's own limits hold for the versions after the first scan. */
  test("an index keeps the limits it was scanned under") {
    // A string past the default 4,000 bytes, allowed by the host, still decodes later. Its ids
    // moved, so the replay decodes it again: under the host's limits, not the defaults.
    val long = "x".repeat(5_000)
    val wide = RcWireLimits(maxStringBytes = 10_000)
    val first = bytes(label(42, long, 10f))
    val moved = bytes(label(43, long, 10f))
    val index = RcWireIndex.of(first, wide)
    val replayed = replay(index, RcChangeset.derive(index, RcWireIndex.of(moved, wide)))
    assertContentEquals(moved, replayed.bytes)
    assertEquals(RcTextData(43, long), replayed.operation(1))
  }
}

private fun bytes(operations: List<RcOperation>): ByteArray =
  RcDocumentCodec.encode(RcDocument(RcHeader(RcVersion(1, 1, 0)), operations))

private fun label(id: Int, text: String, y: Float): List<RcOperation> =
  listOf(
    RcTextData(id, text),
    RcDrawText(id, 0, text.length, 0, text.length, word(0f), word(y), false),
  )

private fun word(value: Float) = RcFloatWord.literal(value)

private val before =
  bytes((label(42, "Wi-Fi", 10f) + label(43, "Bluetooth", 20f) + label(44, "10:41", 30f)))

private fun replay(previous: RcWireIndex, changeset: ByteArray): RcWireIndex =
  RcSlotTable.of(previous).also { it.apply(changeset) }.index()

private fun varint(value: Int): ByteArray {
  val out = ArrayList<Byte>()
  var v = value
  while (v ushr 7 != 0) {
    out += ((v and 0x7f) or 0x80).toByte()
    v = v ushr 7
  }
  out += v.toByte()
  return out.toByteArray()
}
