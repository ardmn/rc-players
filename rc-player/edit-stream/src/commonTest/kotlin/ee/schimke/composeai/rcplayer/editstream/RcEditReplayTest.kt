package ee.schimke.composeai.rcplayer.editstream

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
import kotlin.test.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertSame
import kotlin.test.assertTrue

/**
 * Replay of hand-written edit lists, on every platform the players run on: the scan finds each
 * operation and its ids, and each instruction makes exactly the bytes it says.
 */
class RcEditReplayTest {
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

  @Test
  fun aScanFindsEachOperationAndTheIdsItNames() {
    val index = RcWireIndex.of(before)
    assertEquals(7, index.operationCount)
    for (i in 1 until index.operationCount) assertEquals(index.end(i - 1), index.start(i))
    // TextData declares its id; DrawTextRun names it.
    assertEquals(listOf(42), (0 until index.idFieldCount(1)).map { index.idFieldValue(1, it) })
    assertEquals(listOf(42), (0 until index.idFieldCount(2)).map { index.idFieldValue(2, it) })
    assertEquals(RcWireIdField.FULL, index.idFieldKind(2, 0))
    assertEquals(RcDocumentCodec.decode(before), index.document())
  }

  @Test
  fun copiesSkipsAndInsertsMakeExactlyTheNextBytes() {
    val after = bytes((label(42, "Wi-Fi", 10f) + label(44, "10:42", 30f)))
    val previous = RcWireIndex.of(before)
    val next = RcWireIndex.of(after)
    val edits =
      RcEditListWriter(previous.operationCount, next.contentHash, after.size, RcIdRemap.Identity)
        .apply {
          copy(3)
          skip(4)
          insert(after, next.start(3), after.size)
        }
        .toByteArray()
    val replayed = previous.applyEdits(edits)
    assertContentEquals(after, replayed.bytes)
    // What was copied is the same decoded instance.
    assertSame(previous.operation(1), replayed.operation(1))
    assertEquals(RcDocumentCodec.decode(after), replayed.document())
  }

  @Test
  fun aRemapMovesEveryIdAnInsertionRenumbered() {
    // A label declared first renumbers the three after it.
    val after =
      bytes(
        (label(42, "Airplane", 5f) +
          label(43, "Wi-Fi", 10f) +
          label(44, "Bluetooth", 20f) +
          label(45, "10:41", 30f)),
      )
    val previous = RcWireIndex.of(before)
    val next = RcWireIndex.of(after)
    val remap = RcIdRemap.of(intArrayOf(42, 43, 44), intArrayOf(43, 44, 45))
    val edits =
      RcEditListWriter(previous.operationCount, next.contentHash, after.size, remap)
        .apply {
          copy(1)
          insert(after, next.start(1), next.end(2))
          copyRemapped(6)
        }
        .toByteArray()
    // The new label's 47 bytes and 15 of framing: nothing for the six renumbered operations.
    assertTrue(edits.size <= 47 + 16, "${edits.size} bytes")
    val replayed = previous.applyEdits(edits)
    assertContentEquals(after, replayed.bytes)
    assertEquals(RcDocumentCodec.decode(after), replayed.document())
    assertEquals(RcEdits.summarize(edits).remappedOperations, 6)
  }

  @Test
  fun aPatchKeepsTheOperationsPrefixAndSuffix() {
    val after =
      bytes((label(42, "Wi-Fi", 10f) + label(43, "Bluetooth", 20f) + label(44, "10:42", 30f)))
    val previous = RcWireIndex.of(before)
    val next = RcWireIndex.of(after)
    val old = previous.operationBytes(5)
    val new = after.copyOfRange(next.start(5), next.end(5))
    val prefix = old.indices.first { old[it] != new[it] }
    val edits =
      RcEditListWriter(previous.operationCount, next.contentHash, after.size, RcIdRemap.Identity)
        .apply {
          copy(5)
          patch(
            false,
            prefix,
            old.size - prefix - 1,
            after,
            next.start(5) + prefix,
            next.start(5) + prefix + 1,
          )
          copy(1)
        }
        .toByteArray()
    assertContentEquals(after, previous.applyEdits(edits).bytes)
  }

  @Test
  fun editsForAnotherDocumentFailRatherThanMakeADifferentOne() {
    val after = bytes(label(42, "Wi-Fi", 10f))
    val next = RcWireIndex.of(after)
    val previous = RcWireIndex.of(before)
    val edits =
      RcEditListWriter(previous.operationCount, next.contentHash, after.size, RcIdRemap.Identity)
        .apply { copy(3) }
        .toByteArray()
    assertContentEquals(after, previous.applyEdits(edits).bytes)
    // The same shape, one letter different: the copy is the wrong bytes, and the hash says so.
    val other =
      RcWireIndex.of(
        bytes((label(42, "Wi-Fo", 10f) + label(43, "Bluetooth", 20f) + label(44, "10:41", 30f))),
      )
    assertFailsWith<IllegalStateException> { other.applyEdits(edits) }
  }

  /** A length read off the packet is bounded as a decoded document is, before it is allocated. */
  @Test
  fun anAdvertisedLengthPastTheLimitFailsBeforeAllocating() {
    val previous = RcWireIndex.of(before)
    val edits =
      RcEditListWriter(previous.operationCount, 0, Int.MAX_VALUE, RcIdRemap.Identity)
        .apply { copy(1) }
        .toByteArray()
    val failure = assertFailsWith<IllegalArgumentException> { previous.applyEdits(edits) }
    assertTrue(failure.message!!.contains("${Int.MAX_VALUE} bytes"), failure.message)
  }

  /** A remap step count read off the packet must fit the bytes left, before it sizes arrays. */
  @Test
  fun aRemapStepCountPastThePacketFailsBeforeAllocating() {
    val previous = RcWireIndex.of(before)
    val edits =
      byteArrayOf(RcEdits.EDITS.toByte()) +
        varint(previous.operationCount) +
        byteArrayOf(0, 0, 0, 0) +
        varint(before.size) +
        varint(0x0fffffff)
    val failure = assertFailsWith<IllegalArgumentException> { previous.applyEdits(edits) }
    assertTrue(failure.message!!.contains("remap steps"), failure.message)
  }

  /** Runs that each fit the limit are still held to it together, copied and scanned alike. */
  @Test
  fun theOperationLimitCoversEveryRunTogether() {
    val previous = RcWireIndex.of(before)
    val builder =
      RcWireIndex.Builder(ByteArray(0), 4, RcWireLimits(maxDocumentBytes = 1, maxOperations = 10))
    builder.copyRun(previous, 0, 7, 0)
    val failure = assertFailsWith<IllegalArgumentException> { builder.copyRun(previous, 0, 7, 0) }
    assertTrue(failure.message!!.contains("More than 10 operations"), failure.message)
  }

  /** A host's own limits hold for the edits after the first scan, stricter or looser. */
  @Test
  fun anIndexKeepsTheLimitsItWasScannedUnder() {
    // Stricter: edits naming a document past the host's bound fail as one decoded whole would.
    val strict = RcWireIndex.of(before, RcWireLimits(maxDocumentBytes = before.size))
    val after =
      bytes(label(42, "Wi-Fi", 10f) + label(43, "Bluetooth", 20f) + label(44, "10:41:30", 30f))
    val edits =
      RcEditListWriter(strict.operationCount, 0, after.size, RcIdRemap.Identity)
        .apply { copy(1) }
        .toByteArray()
    assertFailsWith<IllegalArgumentException> { strict.applyEdits(edits) }

    // Looser: a string past the default 4,000 bytes, allowed by the host, still decodes later.
    // Its ids moved, so replay decodes it again: under the host's limits, not the defaults.
    val long = "x".repeat(5_000)
    val wide = RcWireLimits(maxStringBytes = 10_000)
    val first = bytes(label(42, long, 10f))
    val moved = bytes(label(43, long, 10f))
    val index = RcWireIndex.of(first, wide)
    val remap = RcIdRemap.of(intArrayOf(42), intArrayOf(43))
    val next = RcWireIndex.of(moved, wide)
    val remapped =
      RcEditListWriter(index.operationCount, next.contentHash, moved.size, remap)
        .apply { copyRemapped(index.operationCount) }
        .toByteArray()
    val replayed = index.applyEdits(remapped)
    assertContentEquals(moved, replayed.bytes)
    assertEquals(RcTextData(43, long), replayed.operation(1))
  }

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

  @Test
  fun aWholeDocumentIsOneByteMore() {
    val whole = RcEdits.whole(before)
    assertEquals(before.size + 1, whole.size)
    assertTrue(RcEdits.isWhole(whole))
    assertContentEquals(before, RcWireIndex.of(before).applyEdits(whole).bytes)
  }
}
