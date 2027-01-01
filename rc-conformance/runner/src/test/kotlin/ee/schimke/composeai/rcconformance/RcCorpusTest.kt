package ee.schimke.composeai.rcconformance

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcconformance.corpus.CorpusLock
import ee.schimke.composeai.rcconformance.corpus.RcCorpus
import java.io.File
import java.net.URLClassLoader
import kotlin.io.path.createTempDirectory
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNull

val RcCorpusTest by testSuite {
  testFixture { CorpusFiles() } closeWith
    {
      root.deleteRecursively()
    } asContextForEach
    {
      test("lists a checkout by category and name") {
        val golds = RcCorpus.directory(spec).golds.map { "${it.category}/${it.name}" }
        assertEquals(listOf("canvas/circle", "layout/box", "layout/row"), golds)
      }

      test("reads the same golds from a jar's resources as from a checkout") {
        val jar =
          URLClassLoader(arrayOf(root.toURI().toURL()), null).use { loader ->
            checkNotNull(RcCorpus.classpath(loader, "spec")).golds.map { it.load() }
          }
        assertEquals(RcCorpus.directory(spec).golds.map { it.load() }, jar)
      }

      test("a filter matches a category or part of a name, and still knows the other golds") {
        val corpus = RcCorpus.directory(spec)
        assertEquals(listOf("box", "row"), corpus.matching("layout").golds.map { it.name })
        assertEquals(listOf("circle"), corpus.matching("irc").golds.map { it.name })
        assertEquals(setOf("box", "circle", "row"), corpus.matching("irc").allNames)
      }

      test("a filter that matches nothing is an error, not an empty run") {
        assertFailsWith<IllegalStateException> { RcCorpus.directory(spec).matching("nope") }
      }

      test("a missing checkout is an error, not an empty corpus") {
        assertFailsWith<IllegalStateException> { RcCorpus.directory(File(root, "elsewhere")) }
      }

      test("no corpus jar is null") {
        URLClassLoader(emptyArray(), null).use { assertNull(RcCorpus.classpath(it)) }
      }

      test("two corpora are read as one, each from its own files") {
        val own = CorpusFiles(listOf("taps/nested"))
        try {
          val both = RcCorpus.directory(spec) + RcCorpus.directory(own.spec)
          assertEquals(listOf("circle", "box", "row", "nested"), both.golds.map { it.load().name })
          assertFailsWith<IllegalStateException> { both + RcCorpus.directory(own.spec) }
        } finally {
          own.root.deleteRecursively()
        }
      }

      test("a lock tells a gold upstream added or changed from one it didn't") {
        fun corpus() = RcCorpus.directory(spec)
        val before = CorpusLock(emptyMap()).updated(corpus().golds, corpus().allNames)
        val lock = CorpusLock.parse(before.render())
        write("layout/new", name = "new")
        write("layout/row", name = "row", description = "revised")
        val changes = corpus().golds.associate { it.name to lock.compare(it) }
        assertEquals(
          mapOf(
            "circle" to CorpusLock.Change.Unchanged,
            "box" to CorpusLock.Change.Unchanged,
            "new" to CorpusLock.Change.New,
            "row" to CorpusLock.Change.Changed,
          ),
          changes,
        )
      }

      test("a gold filed under another name is an error") {
        write("layout/renamed", name = "box")
        val renamed = RcCorpus.directory(spec).golds.single { it.name == "renamed" }
        assertFailsWith<IllegalStateException> { renamed.load() }
      }
    }
}

private class CorpusFiles(
  golds: List<String> = listOf("layout/box", "layout/row", "canvas/circle"),
) {
  val root: File = createTempDirectory("rc-corpus").toFile()
  val spec = File(root, "spec")

  init {
    golds.forEach { write(it, it.substringAfter('/')) }
    File(spec, RcCorpus.INDEX).writeText(golds.joinToString("\n") { "gold/$it.gold.json" })
  }

  fun write(path: String, name: String, description: String = "") {
    val file = File(spec, "gold/$path.gold.json")
    file.parentFile.mkdirs()
    file.writeText(
      """{"name":"$name","description":"$description","document_base64":"","format_version":2}""",
    )
  }
}
