package ee.schimke.composeai.rccreation.bridge

import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.common.RcRenderJournal
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue

private const val MANY_RENDERS = 1000

/** The least that one object takes on a 64-bit JVM. */
private const val OBJECT_BYTES = 16

/** Not one of the tables that the writer, the state and the canvas have. */
private const val OWN_TABLE = 1000

val RcRenderJournalOwnersTest by
  testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    test("a journal answers for a table of any number, also after it released its owners") {
      val journal = RcRenderJournal()
      val idInTable = 42

      for (render in 1..2) {
        journal.register(OwnerOf(idInTable), OWN_TABLE)
        assertEquals(idInTable, journal.currentValue(OWN_TABLE, key = null), "render $render")

        journal.releaseOwners()
        assertFailsWith<IllegalStateException> { journal.currentValue(OWN_TABLE, key = null) }
      }
    }

    test("a journal kept for the next render makes no object for each table again") {
      val owner = OwnerOf(heldValue = null)
      val tables =
        (RcRenderJournal.WRITER_NEXT_DATA_ID..RcRenderJournal.CANVAS_PAINT_FLAGS)
          .toList()
          .toIntArray()
      val journal = RcRenderJournal()
      journal.register(owner, *tables)

      val allocated = allocatedBytes {
        repeat(MANY_RENDERS) {
          journal.releaseOwners()
          journal.register(owner, *tables)
        }
      }

      assertTrue(allocated < MANY_RENDERS * tables.size * OBJECT_BYTES, "$allocated bytes")
    }
  }

private class OwnerOf(private val heldValue: Any?) : RcRenderJournal.Owner {
  override fun current(table: Int, key: Any?): Any? = heldValue

  override fun apply(table: Int, key: Any?, value: Any?) = Unit
}
