package ee.schimke.composeai.rcplayer.edit

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.editstream.RcChangeset
import ee.schimke.composeai.rcplayer.editstream.RcSlotTable
import ee.schimke.composeai.rcplayer.editstream.RcWireIndex
import java.util.Collections
import java.util.IdentityHashMap
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * Changesets (docs/design/RC_CHANGESETS.md) on the stream's scenarios: every changeset makes the
 * next frame byte for byte on one table, and the table's index of it decodes as the frame does
 * while decoding only what the changeset wrote. Each scenario's total size, operations decoded and
 * replay time (to an index a player can read, its hash checked) are printed.
 */
val RcChangesetScenarioTest by testSuite {
  test("changesets replay every scenario exactly") {
    println(
      "%-10s %9s %9s %9s %9s %10s"
        .format("scenario", "frames B", "chset B", "ops", "decoded", "us"),
    )
    for ((name, frames) in RcEditStreamScenarios.all) {
      val changesets = (1 until frames.size).map { RcChangeset.derive(frames[it - 1], frames[it]) }
      val table = RcSlotTable.of(frames[0])
      var previous = RcWireIndex.of(frames[0])
      val indexed = RcSlotTable.of(previous)
      var operations = 0
      var decoded = 0
      for (k in changesets.indices) {
        table.apply(changesets[k])
        assertContentEquals(frames[k + 1], table.bytes(), "$name frame ${k + 1}")
        indexed.apply(changesets[k])
        val index = indexed.index()
        assertContentEquals(frames[k + 1], index.bytes, "$name frame ${k + 1}")
        assertEquals(
          RcWireIndex.of(frames[k + 1]).document(),
          index.document(),
          "$name frame ${k + 1} decodes as the frame does",
        )
        operations += index.operationCount
        decoded += decodedAfresh(previous, index)
        previous = index
      }
      // A changeset decodes what it inserts or rewrites, not the document: a small part of it
      // unless the frames have nothing in common.
      if (name != "unrelated") {
        assertTrue(decoded * 5 <= operations, "$name: decoded $decoded of $operations operations")
      }
      val micros = median {
        val t = RcSlotTable.of(RcWireIndex.of(frames[0]))
        for (c in changesets) {
          t.apply(c)
          t.index().contentHash64
        }
      }
      println(
        "%-10s %9d %9d %9d %9d %10.0f"
          .format(
            name,
            frames.drop(1).sumOf { it.size },
            changesets.sumOf { it.size },
            operations,
            decoded,
            micros,
          ),
      )
    }
  }
}

/** Operations of [next] that are not [previous]'s decoded instances: decoded for [next]. */
private fun decodedAfresh(previous: RcWireIndex, next: RcWireIndex): Int {
  next.document()
  val kept = Collections.newSetFromMap(IdentityHashMap<Any, Boolean>())
  for (i in 0 until previous.operationCount) kept += previous.operation(i)
  return (0 until next.operationCount).count { next.operation(it) !in kept }
}

/** The median wall time of [block] in microseconds, after warming up. */
private fun median(block: () -> Unit): Double {
  repeat(20) { block() }
  val times = List(31) { kotlin.system.measureNanoTime(block) / 1000.0 }.sorted()
  return times[times.size / 2]
}
