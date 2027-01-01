package ee.schimke.composeai.rcconformance

import ee.schimke.composeai.rcconformance.corpus.Results
import ee.schimke.composeai.rcconformance.runner.Diff
import ee.schimke.composeai.rcconformance.runner.GoldResult

/**
 * The scorecard: what one lane scored, and — the part that makes it actionable — *why* it did not
 * score higher.
 *
 * A bare pass rate is close to useless on a partial implementation, because it cannot distinguish
 * "the player draws this wrong" from "the runner cannot see this yet". So every table here is
 * broken down by the thing that caused the failure: by subsystem, by probe, and by the two
 * structural reasons the format reserves — `PROBE_NOT_IMPLEMENTED` and `STEP_NOT_RUN`, which are
 * runner gaps rather than player defects and are counted separately for exactly that reason.
 */
public object Scorecard {
  public fun render(
    playerName: String,
    results: List<GoldResult>,
    known: KnownFailures = KnownFailures.None,
  ): String {
    val scored = results.filter { it.status != "SUSPICIOUS" && it.status != "SKIP" }
    val core = scored.filter { it.gold.profile == "core" }
    val extended = scored.filter { it.gold.profile == "extended" }

    return buildString {
      appendLine("# Conformance scorecard — $playerName")
      appendLine()
      appendLine("| | golds | passed | pass rate |")
      appendLine("| --- | ---: | ---: | ---: |")
      appendLine(row("Core profile", core))
      appendLine(row("Extended profile", extended))
      appendLine(row("**All scored**", scored))
      appendLine()
      appendLine(
        "Excluded from the rate: " +
          "${results.count { it.status == "SUSPICIOUS" }} suspicious " +
          "(disputed reference behaviour), " +
          "${results.count { it.status == "SKIP" }} skipped. " +
          "${results.count { it.status == "ERROR" }} errored during loading or playback.",
      )
      appendLine()
      appendLine(
        "**${results.sumOf { it.advisoryFailed }} of ${results.sumOf { it.advisoryTotal }} " +
          "advisory checks disagree**. Only binding checks affect a gold's verdict. " +
          "Binding checks: ${results.sumOf { it.checksFailed }} of " +
          "${results.sumOf { it.checksTotal }} failing.",
      )
      appendLine()

      if (known.golds.isNotEmpty()) {
        appendLine("## What the player's record says")
        appendLine()
        appendLine("The score above counts every one of these as a failure.")
        appendLine()
        appendLine("| | failing checks | golds |")
        appendLine("| --- | ---: | ---: |")
        val failing = results.flatMap { result ->
          result.failedChecks().map { result.gold.name to it }
        }
        val byKind = failing.groupBy { (gold, check) -> known.reason(gold, check)?.kind }
        (KnownFailures.Kind.entries + null).forEach { kind ->
          val checks = byKind[kind].orEmpty()
          val label = kind?.label?.replaceFirstChar(Char::uppercase) ?: "Not in the record"
          appendLine("| $label | ${checks.size} | ${checks.distinctBy { it.first }.size} |")
        }
        appendLine()
      }

      appendLine("## Why the failures fail")
      appendLine()
      appendLine("| cause | diffs | share |")
      appendLine("| --- | ---: | ---: |")
      val diffs = results.flatMap { it.diffs }
      val byCause = diffs.groupingBy {
        when (it.property) {
          Diff.PROBE_NOT_IMPLEMENTED -> "Probe not implemented (this runner cannot observe it)"
          Diff.STEP_NOT_RUN -> "Step not run (this runner cannot drive it)"
          "PROBE_ERROR" -> "Probe threw"
          else -> "Real disagreement with the reference"
        }
      }
      byCause
        .eachCount()
        .entries
        .sortedByDescending { it.value }
        .forEach { (cause, count) ->
          appendLine("| $cause | $count | ${percent(count, diffs.size)} |")
        }
      appendLine()
      appendLine(
        "Missing probes and unexecuted steps indicate gaps in the runner. " +
          "Inspect other differences against the gold and the documented platform decisions.",
      )
      appendLine()

      appendLine("## By subsystem")
      appendLine()
      appendLine("| subsystem | golds | passed | pass rate |")
      appendLine("| --- | ---: | ---: | ---: |")
      scored
        .groupBy { it.gold.category }
        .entries
        .sortedBy { it.key }
        .forEach { (category, group) -> appendLine(row(category, group)) }
      appendLine()

      appendLine("## By probe")
      appendLine()
      appendLine(
        "Counted as **diffs**, not checks: one `particles` check compares a whole emitter and can " +
          "produce dozens. Raster checks can be binding or advisory.",
      )
      appendLine()
      appendLine("| probe | diffs | unimplemented |")
      appendLine("| --- | ---: | ---: |")
      diffs
        .groupBy { it.probe }
        .entries
        .sortedByDescending { it.value.size }
        .forEach { (probe, group) ->
          val unimplemented = group.count { it.property == Diff.PROBE_NOT_IMPLEMENTED }
          appendLine("| `$probe` | ${group.size} | $unimplemented |")
        }
      appendLine()

      val unsupportedSteps =
        results
          .flatMap { result ->
            result.observed.values.mapNotNull { it["step:unsupported"] }.map { it.toString() }
          }
          .groupingBy { it.trim('"') }
          .eachCount()
      if (unsupportedSteps.isNotEmpty()) {
        appendLine("## Timeline step kinds this runner cannot drive")
        appendLine()
        appendLine("| kind | occurrences |")
        appendLine("| --- | ---: |")
        unsupportedSteps.entries
          .sortedByDescending { it.value }
          .forEach { (kind, count) -> appendLine("| `$kind` | $count |") }
        appendLine()
      }

      // The rows a fix starts from. The results file carries every diff, but it only leaves CI as
      // an artifact; this puts the binding disagreements in the job log, where a branch dispatch
      // can be read without downloading anything.
      val failing = results.filter { it.status == "FAIL" }
      if (failing.isNotEmpty()) {
        appendLine("## Failing checks")
        appendLine()
        failing.forEach { result ->
          val shown = result.diffs.filter { it.probe != "raster" }
          if (shown.isEmpty()) return@forEach
          appendLine("- `${result.gold.name}`")
          shown.take(DIFF_SAMPLE).forEach { diff ->
            appendLine(
              "  - `${diff.at}` `${diff.probe}`" +
                (diff.target?.let { " `$it`" } ?: "") +
                " ${diff.property}: expected ${clip(diff.expected.toString())}, " +
                "actual ${clip(diff.actual.toString())}",
            )
          }
          if (shown.size > DIFF_SAMPLE) appendLine("  - …and ${shown.size - DIFF_SAMPLE} more")
        }
        appendLine()
      }

      val errors = results.filter { it.status == "ERROR" }
      if (errors.isNotEmpty()) {
        appendLine("## Errors")
        appendLine()
        errors.take(ERROR_SAMPLE).forEach { appendLine("- `${it.gold.name}` — ${it.error}") }
        if (errors.size > ERROR_SAMPLE) {
          appendLine("- …and ${errors.size - ERROR_SAMPLE} more")
        }
        appendLine()
      }
    }
  }

  private const val ERROR_SAMPLE = 10
  private const val DIFF_SAMPLE = 6
  private const val VALUE_LIMIT = 160

  private fun clip(value: String): String =
    if (value.length <= VALUE_LIMIT) value else value.take(VALUE_LIMIT) + "…"

  private fun row(label: String, group: List<GoldResult>): String {
    val passed = group.count { it.status == "PASS" }
    return "| $label | ${group.size} | $passed | ${percent(passed, group.size)} |"
  }

  private fun percent(part: Int, whole: Int): String =
    if (whole == 0) "—" else "%.1f%%".format(100.0 * part / whole)

  /** One line, for a CI log or a commit status. */
  public fun oneLine(playerName: String, results: List<GoldResult>): String {
    val scored = results.filter { it.status != "SUSPICIOUS" && it.status != "SKIP" }
    return "$playerName: %.1f%% (%d/%d golds)"
      .format(100.0 * Results.passRate(results), scored.count { it.status == "PASS" }, scored.size)
  }
}
