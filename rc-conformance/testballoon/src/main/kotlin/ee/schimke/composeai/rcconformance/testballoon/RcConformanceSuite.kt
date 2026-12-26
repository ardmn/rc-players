package ee.schimke.composeai.rcconformance.testballoon

import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.TestFixture
import de.infix.testBalloon.framework.core.TestSuite
import de.infix.testBalloon.framework.core.TestSuiteScope
import de.infix.testBalloon.framework.core.disable
import de.infix.testBalloon.framework.core.invocation
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import de.infix.testBalloon.framework.shared.TestElementName
import de.infix.testBalloon.framework.shared.TestRegistering
import de.infix.testBalloon.framework.shared.TestSuitePropertyName
import ee.schimke.composeai.rcconformance.KnownFailures
import ee.schimke.composeai.rcconformance.Reports
import ee.schimke.composeai.rcconformance.corpus.CorpusLock
import ee.schimke.composeai.rcconformance.corpus.Gold
import ee.schimke.composeai.rcconformance.corpus.RcCorpus
import ee.schimke.composeai.rcconformance.runner.ConformanceEngine
import ee.schimke.composeai.rcconformance.runner.ConformanceRunner
import ee.schimke.composeai.rcconformance.runner.GoldResult
import java.io.File
import java.util.concurrent.ConcurrentHashMap
import org.opentest4j.TestAbortedException

/** What happens to a check that differs from the record. */
public enum class OnChange {
  /** Fail its test. */
  Fail,
  /** Report it as skipped, for a run that measures a player without gating on it. */
  Report,
  /** Pass, and rewrite the record when the suite ends. */
  Record,
}

/**
 * The Remote Compose conformance corpus as a test suite: category, then gold, then a test for each
 * of the gold's checks.
 *
 * ```kotlin
 * val MyPlayerConformance by rcConformanceSuite(
 *   corpus = RcCorpus.classpath(),
 *   record = File("src/test/conformance"),
 * ) { MyPlayerEngine(it) }
 * ```
 *
 * The tests are read from the golds as upstream publishes them: nothing is generated or converted,
 * so a new corpus brings its own tests. A gold is played once, when its first test runs.
 *
 * A test fails when its check does something the record doesn't say: see [KnownFailures]. A
 * recorded failure is reported as skipped, with its reason (accepted, disputed or a gap), and so is
 * an advisory check that disagrees.
 *
 * @param corpus the golds to play. The suite is disabled when null, so a build without the corpus
 *   shows it as not run.
 * @param record a directory to commit, holding what the last [OnChange.Record] run saw:
 *   `known-failures.txt`, and `corpus.lock` with each gold's hash, so a failure can say whether
 *   upstream changed the gold or the player changed. A missing directory accepts no failure.
 * @param onChange what a check that differs from the record does.
 * @param concurrent play golds in parallel. Only for an engine whose sessions share nothing.
 * @param report where to write `conformance-results.json` and `scorecard.md`, covering the golds
 *   that ran, and the pictures of failed picture checks. Null writes none.
 * @param engine builds the player's adapter. Called once, before the first gold.
 */
@TestRegistering
public fun rcConformanceSuite(
  corpus: RcCorpus?,
  record: File? = null,
  onChange: OnChange = OnChange.Fail,
  concurrent: Boolean = false,
  report: File? = null,
  @TestElementName name: String? = null,
  testConfig: TestConfig = TestConfig,
  @TestSuitePropertyName qualifiedPropertyName: String = "",
  engine: (RcCorpus) -> ConformanceEngine,
): Lazy<TestSuite> =
  testSuite(
    name = name,
    testConfig =
      (if (corpus == null) TestConfig.disable() else testConfig)
        // Golds run in real time: their clock is the player adapter's to drive.
        .testScope(isEnabled = false)
        .invocation(
          if (concurrent) TestConfig.Invocation.Concurrent else TestConfig.Invocation.Sequential,
        ),
    qualifiedPropertyName = qualifiedPropertyName,
  ) {
    if (corpus == null) {
      // A suite must have a test, or it stops every other suite in the module at discovery.
      test("no corpus to run") {}
    } else {
      val run =
        testFixture {
          ConformanceRun(corpus, engine(corpus), record, onChange, report)
        } closeWith
          {
            finish()
          }
      conformanceTests(corpus, run)
    }
  }

private fun TestSuiteScope.conformanceTests(
  corpus: RcCorpus,
  run: TestFixture<ConformanceRun>,
) {
  corpus.golds
    .groupBy { it.category }
    .forEach { (category, entries) ->
      testSuite(category) {
        entries.forEach { entry ->
          val gold = entry.load()
          // Its checks only read what the gold's one playback saw, so they stay in timeline order.
          val inOrder = TestConfig.invocation(TestConfig.Invocation.Sequential)
          testSuite(gold.name, testConfig = inOrder) {
            val result = testFixture { run().play(gold) }
            test(KnownFailures.PLAYS) { run().verify(result(), KnownFailures.PLAYS) }
            gold.checks.forEach { check ->
              test(check.id) { run().verify(result(), check.id, check.advisory) }
            }
          }
        }
      }
    }
  test("the known failures name checks the corpus has") { run().verifyRecord() }
}

/** One suite's engine, and what it has seen so far. */
private class ConformanceRun(
  private val corpus: RcCorpus,
  private val engine: ConformanceEngine,
  private val record: File?,
  private val onChange: OnChange,
  private val report: File?,
) {
  private val runner = ConformanceRunner(engine)
  private val known = KnownFailures.parse(recorded(KNOWN_FAILURES).orEmpty())
  private val lock = CorpusLock.parse(recorded(CORPUS_LOCK).orEmpty())
  private val results = ConcurrentHashMap<String, GoldResult>()

  private fun recorded(name: String) =
    record?.let { File(it, name) }?.takeIf(File::isFile)?.readText()

  fun play(gold: Gold): GoldResult = runner.run(gold).also { results[gold.name] = it }

  fun verify(result: GoldResult, checkId: String, advisory: Boolean = false) {
    if (result.rawStatus == "SKIP") throw TestAbortedException(result.error ?: "skipped")
    val gold = result.gold
    val passed =
      if (checkId == KnownFailures.PLAYS) result.error == null else checkId !in result.diffsByCheck
    val recorded = gold.name to checkId in known
    when {
      passed && !recorded -> Unit
      passed ->
        changed(
          "${gold.name}: $checkId passes now, so take it off the known failures${since(gold)}",
        )
      advisory -> throw TestAbortedException("advisory\n${Reports.describe(result, checkId)}")
      recorded -> throw TestAbortedException("${known.reason(gold.name, checkId)}")
      gold.isSuspicious -> throw TestAbortedException("disputed gold: ${gold.suspiciousReason}")
      else -> {
        val images = report?.let { File(it, "images") }
        changed(
          "${gold.name}: $checkId${since(gold)}\n${Reports.describe(result, checkId, images)}",
        )
      }
    }
  }

  private fun since(gold: Gold): String =
    when (lock.compare(corpus.golds.first { it.name == gold.name })) {
      CorpusLock.Change.New -> " (upstream added this gold since the record)"
      CorpusLock.Change.Changed -> " (upstream changed this gold since the record)"
      CorpusLock.Change.Unchanged,
      null -> ""
    }

  /** A check renamed or removed upstream would otherwise sit in the record for ever. */
  fun verifyRecord() {
    val golds = corpus.golds.associateBy { it.name }
    val stale =
      known.golds.flatMap { (name, entry) ->
        when (name) {
          !in corpus.allNames -> listOf(name)
          // Filtered out of this run.
          !in golds -> emptyList()
          else -> {
            val checks = golds.getValue(name).load().checks.mapTo(mutableSetOf()) { it.id }
            (entry.checks - checks - KnownFailures.PLAYS).map { "$name: $it" }
          }
        }
      }
    if (stale.isNotEmpty()) changed("not in the corpus:\n" + stale.joinToString("\n") { "  $it" })
  }

  private fun changed(message: String) {
    when (onChange) {
      OnChange.Fail -> throw AssertionError(message)
      OnChange.Report -> throw TestAbortedException(message)
      OnChange.Record -> Unit
    }
  }

  fun finish() {
    val inOrder = corpus.golds.mapNotNull { results[it.name] }
    report?.let { Reports.write(it, engine, inOrder, corpus.location, known) }
    if (onChange == OnChange.Record) {
      val directory = checkNotNull(record) { "no directory to record in" }
      directory.mkdirs()
      File(directory, KNOWN_FAILURES).writeText(known.updated(inOrder, corpus.allNames).render())
      val ran =
        corpus.golds.filter { (results[it.name] ?: return@filter false).rawStatus != "SKIP" }
      File(directory, CORPUS_LOCK).writeText(lock.updated(ran, corpus.allNames).render())
    }
  }

  private companion object {
    const val KNOWN_FAILURES = "known-failures.txt"
    const val CORPUS_LOCK = "corpus.lock"
  }
}
