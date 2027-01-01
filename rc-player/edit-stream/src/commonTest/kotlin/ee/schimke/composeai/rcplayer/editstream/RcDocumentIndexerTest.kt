package ee.schimke.composeai.rcplayer.editstream

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcExtendedOpcode
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcOperationCodec
import ee.schimke.composeai.rcplayer.protocol.RcOperationSpec
import ee.schimke.composeai.rcplayer.protocol.RcSkip
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextMerge
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWireException
import ee.schimke.composeai.rcplayer.protocol.RcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcWireExtensions
import ee.schimke.composeai.rcplayer.protocol.RcWireLimits
import ee.schimke.composeai.rcplayer.protocol.RcWireReader
import ee.schimke.composeai.rcplayer.protocol.RcWireWriter
import kotlin.random.Random
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNotSame
import kotlin.test.assertSame

val RcDocumentIndexerTest by testSuite {
  test("what didn't change is the same decoded operation, wherever it moved") {
    val rows = (0 until 4).map(::row)
    val indexer = RcDocumentIndexer()
    val before = indexer.indexed(rows.flatten())
    val changed = listOf(rows[3], rows[0], row(9), rows[2]).flatten()
    val after = indexer.indexed(changed)
    assertSame(before.operation(10), after.operation(1))
    assertSame(before.operation(1), after.operation(4))
    assertSame(before.operation(8), after.operation(11))
    assertNotSame(before.operation(4), after.operation(7))
  }

  test("the same operations are the same index") {
    val indexer = RcDocumentIndexer()
    val rows = (0 until 4).flatMap(::row)
    assertSame(indexer.indexed(rows), indexer.indexed(rows.toList()))
    assertNotSame(indexer.indexed(rows), indexer.indexed(rows.dropLast(3)))
  }

  for (seed in 0 until 40) {
    test("a run of edits is indexed as each document is on its own, seed $seed") {
      val random = Random(seed)
      val indexer = RcDocumentIndexer()
      var rows = List(random.nextInt(12)) { row(it) }
      repeat(25) { step ->
        rows =
          rows.toMutableList().apply {
            when (random.nextInt(6)) {
              0 -> add(random.nextInt(size + 1), row(100 + step))
              1 -> if (isNotEmpty()) removeAt(random.nextInt(size))
              2 -> if (isNotEmpty()) add(random.nextInt(size), removeAt(random.nextInt(size)))
              3 -> if (isNotEmpty()) set(random.nextInt(size), row(200 + step))
              // The same instances twice, and equal ones that are others.
              4 -> if (isNotEmpty()) add(get(random.nextInt(size)))
              else ->
                if (isNotEmpty()) set(0, get(0).map { if (it is RcTextData) it.copy() else it })
            }
          }
        indexer.indexed(rows.flatten())
      }
    }
  }

  test("another header is written") {
    val indexer = RcDocumentIndexer()
    indexer.indexed(row(1))
    indexer.check(RcDocument(RcHeader(RcVersion(1, 0, 0)), row(1)))
  }

  test("a document with a skip is indexed on its own, as is the one after it") {
    val indexer = RcDocumentIndexer()
    val rows = (0 until 3).flatMap(::row)
    val length =
      RcWireWriter().also { RcDocumentCodec.encodeOperation(it, rows[0]) }.toByteArray().size
    indexer.indexed(rows)
    indexer.indexed(listOf(RcSkip(RcSkip.IF_API_GREATER_THAN, 1, length)) + rows)
    indexer.indexed(rows)
  }

  test("an operation is written again when its codec is another") {
    val note = Note(7)
    val indexer = RcDocumentIndexer(RcWireExtensions(NoteExtension(Plain)))
    val before = indexer.index(RcDocument(header, listOf(note)))
    assertSame(before, indexer.index(RcDocument(header, listOf(note))))
    // Its codec is now the one an operation in the document brings.
    val other = RcDocumentIndexer()
    val plain = other.index(RcDocument(header, listOf(Carried(1, Plain), note)))
    val negated = other.index(RcDocument(header, listOf(Carried(1, Negated), note)))
    assertEquals(7, plain.word(plain.payload(2)))
    assertEquals(-7, negated.word(negated.payload(2)))
  }

  test("a document of as many operations as the limit is indexed") {
    val indexer = RcDocumentIndexer(limits = RcWireLimits(maxOperations = 10))
    val rows = (0 until 2).flatMap(::row)
    indexer.index(RcDocument(header, rows))
    assertEquals(10, indexer.index(RcDocument(header, rows + row(2))).operationCount)
  }

  test("a document of more operations than the limit is refused as its bytes would be") {
    val limits = RcWireLimits(maxOperations = 9)
    val indexer = RcDocumentIndexer(limits = limits)
    val rows = (0 until 2).flatMap(::row)
    indexer.index(RcDocument(header, rows))
    val document = RcDocument(header, rows + row(2))
    assertFailsWith<RcWireException> {
      RcWireIndex.of(RcDocumentCodec.encode(document), RcWireExtensions.None, limits)
    }
    assertFailsWith<RcWireException> { indexer.index(document) }
  }

  test("the limit on a document's bytes holds when all of it is reused") {
    val text = RcTextData(1000, "x".repeat(100))
    val once = RcDocument(header, listOf(text))
    val size = RcDocumentCodec.encode(once).size
    val indexer = RcDocumentIndexer(limits = RcWireLimits(maxDocumentBytes = size + 50))
    indexer.index(once)
    assertFailsWith<RcWireException> { indexer.index(RcDocument(header, listOf(text, text))) }
  }
}

private val header = RcHeader(RcVersion(1, 1, 0))

private fun row(n: Int): List<RcOperation> =
  listOf(
    RcTextData(1000 + 2 * n, "row $n"),
    RcTextMerge(1001 + 2 * n, 1000 + 2 * n, 1000 + 2 * n),
    // The same instance in every row.
    End,
  )

private val End = RcNoArg(RcOpcodes.CONTAINER_END)

private fun RcDocumentIndexer.indexed(operations: List<RcOperation>): RcWireIndex =
  check(RcDocument(header, operations))

/** The index of [document], which says what one made of its bytes alone does. */
private fun RcDocumentIndexer.check(document: RcDocument): RcWireIndex {
  val index = index(document)
  val alone = RcWireIndex.of(RcDocumentCodec.encode(document))
  assertContentEquals(alone.bytes, index.bytes)
  assertEquals(alone.contentHash64, index.contentHash64)
  assertEquals(alone.operationCount, index.operationCount)
  for (i in 0 until alone.operationCount) {
    assertEquals(alone.start(i), index.start(i))
    assertEquals(alone.end(i), index.end(i))
    assertEquals(alone.shapeHash(i), index.shapeHash(i))
    assertEquals(
      (0 until alone.idFieldCount(i)).map {
        alone.idFieldOffset(i, it) to alone.idFieldKind(i, it)
      },
      (0 until index.idFieldCount(i)).map {
        index.idFieldOffset(i, it) to index.idFieldKind(i, it)
      },
    )
  }
  assertEquals(alone.document(), index.document())
  return index
}

private val NoteOpcode = RcExtendedOpcode.of(0x5A5D, 1)

/** An operation that leaves its codec to its extension. */
private data class Note(val value: Int) : RcExtensionOperation {
  override val extensionId
    get() = "com.example.note"

  override val opcode
    get() = NoteOpcode
}

/** One that has a codec. */
private data class Carried(
  val value: Int,
  override val codec: RcOperationCodec<out RcExtensionOperation>,
) : RcExtensionOperation {
  override val extensionId
    get() = "com.example.note"

  override val opcode
    get() = NoteOpcode
}

private open class NoteCodec(private val sign: Int) : RcOperationCodec<RcExtensionOperation> {
  override val spec = RcOperationSpec(NoteOpcode, "Note")

  override fun decode(input: RcWireReader) = Note(sign * input.readInt("value"))

  override fun encode(output: RcWireWriter, value: RcExtensionOperation) =
    output.writeInt(sign * if (value is Note) value.value else (value as Carried).value)
}

private object Plain : NoteCodec(1)

private object Negated : NoteCodec(-1)

private class NoteExtension(codec: RcOperationCodec<out RcExtensionOperation>) : RcWireExtension {
  override val id = "com.example.note"
  override val codecs = listOf(codec)
}
