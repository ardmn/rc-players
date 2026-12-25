package ee.schimke.composeai.rcplayer.editstream

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcColumnLayout
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextLayout
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue

/**
 * [RcChangeset]'s reconciliation, Compose's: each next child takes the first previous child left
 * with its key, a run of children that keep their order moves as one, and every changeset replays
 * to the next document.
 */
val RcChangesetTest by testSuite {
  /** What a creator saw change, when right, makes the changeset comparing would have. */
  test("a captured change makes the changeset comparing makes") {
    val rows = (0 until 8).toList()
    val a = RcWireIndex.of(column(rows))
    val b = RcWireIndex.of(column(rows, sizeOf = { if (it == 3) 20f else 12f }))
    val captured = RcCapturedChanges(components, changedComponents = setOf(3, 103))
    val changeset = RcChangeset.derive(a, b, remap = true, captured)
    assertContentEquals(RcChangeset.derive(a, b, remap = false), changeset)
    assertContentEquals(b.bytes, RcChangeset.apply(a.bytes, changeset))
  }

  /** What a creator saw change, when wrong, makes a changeset the player rejects, never applies. */
  test("a wrong captured change fails the players check") {
    val rows = (0 until 8).toList()
    val a = RcWireIndex.of(column(rows))
    val b = RcWireIndex.of(column(rows, sizeOf = { if (it == 3) 20f else 12f }))
    // Says row 3 did not change.
    val captured = RcCapturedChanges(components, changedComponents = setOf(3))
    val changeset = RcChangeset.derive(a, b, remap = true, captured)
    assertFailsWith<IllegalArgumentException> { RcChangeset.apply(a.bytes, changeset) }
  }

  /** A source uses what the creator saw change only from the version it published just before. */
  test("a source uses a captured change only from the version before") {
    val rows = (0 until 8).toList()
    val a = RcWireIndex.of(column(rows))
    val b = RcWireIndex.of(column(rows, sizeOf = { if (it == 3) 20f else 12f }))
    val c = RcWireIndex.of(column(rows, sizeOf = { if (it == 3 || it == 5) 20f else 12f }))
    val source = RcStreamSource()
    source.publish(a)
    source.publish(b, RcCapturedChanges(components, setOf(3, 103)))
    // Wrong from b, but only row 5 changed since b: from a, comparing finds row 3 too.
    source.publish(c, RcCapturedChanges(components, setOf(3, 105)))
    assertContentEquals(c.bytes, RcChangeset.apply(b.bytes, source.changeset(b, c, true)!!))
    assertContentEquals(c.bytes, RcChangeset.apply(a.bytes, source.changeset(a, c, true)!!))
  }

  /** A source never sends a changeset what the creator wrongly saw makes: it compares instead. */
  test("a source compares when a captured change is wrong") {
    val rows = (0 until 8).toList()
    val a = RcWireIndex.of(column(rows))
    val b = RcWireIndex.of(column(rows, sizeOf = { if (it == 3) 20f else 12f }))
    val source = RcStreamSource()
    source.publish(a)
    // Says row 3 did not change.
    source.publish(b, RcCapturedChanges(components, setOf(3)))
    assertContentEquals(b.bytes, RcChangeset.apply(a.bytes, source.changeset(a, b, true)!!))
  }

  /** A long stream of rewrites keeps the table's bytes near the document's size. */
  test("rewrites do not grow the table without bound") {
    val rows = (0 until 50).toList()
    val labels = listOf("Row", "Now")
    val documents = labels.map { column(rows, it) }
    val table = RcSlotTable.of(documents[0])
    for (step in 1..400) {
      val previous = documents[(step - 1) % 2]
      val next = documents[step % 2]
      table.apply(RcChangeset.derive(RcWireIndex.of(previous), RcWireIndex.of(next), remap = false))
      assertContentEquals(next, table.bytes())
    }
    assertContentEquals(documents[0], table.index().bytes)
    assertTrue(table.arenaBytes <= 3 * documents[0].size + 4096, "${table.arenaBytes}")
  }

  test("a run of rows moves as one") {
    // Rows 5 to 7 to the top: one move of three rows in the column, and of their three texts.
    val moved = changes((0 until 8).toList(), listOf(5, 6, 7, 0, 1, 2, 3, 4))
    assertEquals(2, moved.moves, "$moved")
    assertEquals(0, moved.inserts + moved.updates + moved.removes, "$moved")
  }

  test("a row moved later is the rows after it moved earlier") {
    // Compose's reconciliation brings what comes next to the cursor: row 0 to the end moves rows 1
    // to 7, which run together, once.
    val moved = changes((0 until 8).toList(), (1 until 8).toList() + 0)
    assertEquals(2, moved.moves, "$moved")
  }

  test("inserts removes and moves together") {
    val summary = changes((0 until 6).toList(), listOf(9, 4, 0, 1, 3, 8))
    // Row 4 moves to the top; a removed row's text declaration is rewritten into an inserted one's
    // in place, as a recomposition updates a node of the same kind.
    assertEquals(2, summary.moves, "$summary")
    assertEquals(1, summary.updates, "$summary")
    // Every changeset is checked against the next document; reversing is many moves.
    changes((0 until 6).toList(), (0 until 6).reversed().toList())
    changes(emptyList(), listOf(1, 2))
    changes(listOf(1, 2), emptyList())
  }
}

/** A column of keyed rows: each a text component, its id the row, with a text of its own. */
private fun column(
  rows: List<Int>,
  label: String = "Row",
  sizeOf: (Int) -> Float = { 12f },
): ByteArray {
  val end = RcNoArg(RcOpcodes.CONTAINER_END)
  val operations = ArrayList<RcOperation>()
  for (row in rows) operations += RcTextData(1000 + row, "$label $row")
  operations += RcRootLayout(1)
  operations += RcLayoutContent(2)
  operations += RcColumnLayout(3, -1, 1, 1, RcFloatWord.literal(0f))
  operations += RcLayoutContent(4)
  for (row in rows) {
    operations +=
      RcTextLayout(
        componentId = 100 + row,
        animationId = -1,
        textId = 1000 + row,
        color = 0xff000000.toInt(),
        fontSize = RcFloatWord.literal(sizeOf(row)),
        fontStyle = 0,
        fontWeight = RcFloatWord.literal(400f),
        fontFamilyId = -1,
        textAlignAndFlags = RcTextLayout.ALIGN_LEFT,
        overflow = 1,
        maxLines = 1,
      )
    operations += end
  }
  repeat(4) { operations += end }
  return RcDocumentCodec.encode(RcDocument(RcHeader(RcVersion(1, 1, 0)), operations))
}

private fun changes(previous: List<Int>, next: List<Int>): RcChangesetSummary {
  val a = column(previous)
  val b = column(next)
  // Without a remap: a keyed creator's ids do not move (its rows keep theirs), so a reorder is
  // moves, not the renumbering a byte diff could take it for.
  val changeset = RcChangeset.derive(RcWireIndex.of(a), RcWireIndex.of(b), remap = false)
  assertContentEquals(b, RcChangeset.apply(a, changeset), RcChangeset.describe(changeset))
  val table = RcSlotTable.of(a)
  table.apply(changeset)
  assertContentEquals(b, table.index().bytes)
  return RcChangeset.summarize(changeset)
}

/** The components' ids in [column]: the column's and each row's. */
private val components = setOf(3) + (0 until 8).map { 100 + it }
