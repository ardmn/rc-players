package ee.schimke.composeai.rctools

import de.infix.testBalloon.framework.core.TestSuiteScope
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import java.io.File
import kotlin.test.assertContentEquals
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
}
