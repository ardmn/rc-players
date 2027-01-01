package ee.schimke.composeai.rcconformance

import ee.schimke.composeai.rcconformance.corpus.RcCorpus
import ee.schimke.composeai.rcconformance.engine.CmpEngine
import ee.schimke.composeai.rcconformance.engine.GpuiEngine
import ee.schimke.composeai.rcconformance.engine.NativeSwiftEngine
import ee.schimke.composeai.rcconformance.testballoon.OnChange
import ee.schimke.composeai.rcconformance.testballoon.rcConformanceSuite
import java.io.File

/**
 * Scores one player against the corpus: a test for each gold, and the results file and scorecard.
 *
 * The `conformance` Gradle task configures it. Without a corpus it is disabled, so `check` stays
 * green on a bare tree, and by default a failing gold is a *result* to report rather than a reason
 * to fail the build. `-Prc.onChange=fail` turns it into a gate on what `record/` says. See
 * `docs/design/RC_CONFORMANCE.md`.
 *
 * It is a test rather than a `main` because the Compose test API, which drives the CMP lane, only
 * resolves from a test configuration.
 *
 * The corpus directory is **required configuration**, never a path baked into this repository: a
 * copy drifts the first time a gold is regenerated, and the runner keeps passing against it.
 */
val RcPlayerConformance by
  rcConformanceSuite(
    corpus = specDir?.let { RcCorpus.directory(it).matching(property("rc.filter")) },
    record = property("rc.record")?.let { File(it, player) },
    onChange = OnChange.entries.first { it.name.equals(property("rc.onChange") ?: "report", true) },
    // The Compose test host is one per session. The other lanes share a worker process.
    concurrent = player == "cmp" && property("rc.concurrent") != "false",
    report = File(property("rc.player.out") ?: "build/conformance"),
  ) {
    engineFor(player, checkNotNull(specDir))
  }

private val specDir: File?
  get() = property("rc.specDir")?.let(::File)

private val player: String
  get() = property("rc.player") ?: "cmp"

private fun property(name: String): String? = System.getProperty(name)?.takeIf(String::isNotBlank)

private fun engineFor(player: String, specDir: File) =
  when (player) {
    "cmp" -> CmpEngine(specDir)
    "native-appkit" -> NativeSwiftEngine(NativeSwiftEngine.defaultBinary(), specDir)
    "gpui" -> GpuiEngine(GpuiEngine.defaultBinary(), specDir)
    else ->
      error(
        "unknown player '$player'. Known lanes: cmp, native-appkit, gpui. " +
          "A new lane is a new ConformanceEngine in the engine package.",
      )
  }
