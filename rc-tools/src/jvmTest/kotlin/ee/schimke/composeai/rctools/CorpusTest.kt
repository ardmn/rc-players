package ee.schimke.composeai.rctools

import de.infix.testBalloon.framework.core.TestSuiteScope
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import java.io.File
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/** The catalog's 700 documents, which hold nearly every operation there is. */
private val CORPUS: List<File> by lazy {
  File("../scripts/rc-catalog-corpus/corpus")
    .listFiles { file -> file.extension == "rc" }!!
    .sorted()
}

/** A test for each document, by its name. */
private fun TestSuiteScope.everyDocument(what: String, check: (ByteArray) -> Unit) {
  testSuite(what) { for (file in CORPUS) test(file.name) { check(file.readBytes()) } }
}

val CorpusTest by testSuite {
  test("the catalog is there") { assertTrue(CORPUS.size > 500, "${CORPUS.size} documents") }

  everyDocument("the fields an edit works on lose nothing") {
    val document = RcDocumentCodec.decode(it)
    assertContentEquals(it, encode(documentOf(fieldsOf(document))))
  }

  everyDocument("rccat's text makes the same document again") { bytes ->
    val text = ok("rccat", "-qa", input = bytes).bytes
    assertContentEquals(bytes, ok("rccat", "-r", input = text).bytes)
  }

  everyDocument("nothing is damaged, or reads an id that is not defined") {
    ok("rclint", "-p", "experimental", input = it)
  }

  everyDocument("rcinfo has something to say") {
    assertTrue(ok("rcinfo", input = it).lines.size > 10)
  }

  everyDocument("what rcedit's optimize leaves is a document the player takes, and no larger") {
    val smaller = ok("rcedit", "optimize", input = it).bytes
    ok("rclint", input = smaller)
    assertTrue(smaller.size <= it.size)
  }

  everyDocument("rc2json leaves out no operation") {
    val io = FakeIo("card.rc" to it)
    assertEquals(0, run("rc2json", listOf("card.rc"), io, listOf(RC2JSON)))
    assertEquals("", io.errors.value)
  }

  // Not all of them can be made safe, so what is reported has to be the reason.
  for (place in listOf("appwidget36", "appwidget37", "wear")) {
    everyDocument("what rcedit makes for $place passes its check, or says why not") {
      val made = tool("rcedit", place, input = it)
      val check = tool("rclint", "-p", place, input = made.bytes)
      if (made.status == 0) {
        assertEquals("", check.text)
        // Made safe again it still is, and has not grown.
        val again = tool("rcedit", place, input = made.bytes)
        assertEquals(0, again.status, again.error)
        assertTrue(again.bytes.size <= made.bytes.size)
      } else {
        assertEquals(1, made.status)
        assertTrue(made.error.lines().any { line -> PROBLEM.containsMatchIn(line) }, made.error)
      }
    }

    test("rcedit makes most of the catalog safe for $place") {
      val sample = CORPUS.filterIndexed { i, _ -> i % 10 == 0 }
      val safe = sample.count { tool("rcedit", place, input = it.readBytes()).status == 0 }
      assertTrue(safe > sample.size * 8 / 10, "$safe safe of ${sample.size}")
    }
  }
}

/** A line of a report: the operation, the kind of problem, and what it is. */
private val PROBLEM = Regex("""^-:\d+: [a-z-]+: """)
