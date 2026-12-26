package ee.schimke.composeai.rcconformance

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcconformance.KnownFailures.Entry
import ee.schimke.composeai.rcconformance.KnownFailures.Kind
import ee.schimke.composeai.rcconformance.KnownFailures.Reason
import ee.schimke.composeai.rcconformance.corpus.parseGold
import ee.schimke.composeai.rcconformance.runner.GoldResult
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject

val KnownFailuresTest by testSuite {
  val text =
    """
    box  # accepted: whole pixels
      frame_20 tree
      frame_120 tree
    row
      initial float 101  # disputed: no expressions
      plays

    """
      .trimIndent()
  val known = KnownFailures.parse("# a comment\n\n$text")

  test("reads golds, reasons and checks") {
    val expected =
      mapOf(
        "box" to Entry(setOf("frame_20 tree", "frame_120 tree"), "accepted: whole pixels"),
        "row" to
          Entry(
            setOf("plays", "initial float 101"),
            checkReasons = mapOf("initial float 101" to "disputed: no expressions"),
          ),
      )
    assertEquals(expected, known.golds)
  }

  test("writes what it reads, in timeline order") { assertEquals(text, known.render()) }

  test("an update keeps reasons and golds that didn't run") {
    val updated = known.updated(listOf(result("box", "frame_20 tree")), setOf("box", "row"))
    assertEquals(Entry(setOf("frame_20 tree"), "accepted: whole pixels"), updated.golds["box"])
    assertEquals(known.golds["row"], updated.golds["row"])
  }

  for ((check, expected) in
    listOf(
      ("box" to "frame_20 tree") to Reason(Kind.Accepted, "whole pixels"),
      ("row" to "initial float 101") to Reason(Kind.Disputed, "no expressions"),
      ("row" to "plays") to Reason(Kind.Gap, null),
      ("row" to "initial tree") to null,
    )) {
    test("the reason for ${check.first}: ${check.second}") {
      assertEquals(expected, known.reason(check.first, check.second))
    }
  }

  test("an update doesn't excuse a new failure with its gold's reason") {
    val updated =
      known.updated(listOf(result("box", "frame_20 tree", "initial tree")), setOf("box", "row"))
    assertEquals(Kind.Accepted, updated.reason("box", "frame_20 tree")?.kind)
    assertEquals(
      Reason(Kind.Gap, KnownFailures.UNEXPLAINED),
      updated.reason("box", "initial tree"),
    )
  }

  test("an update keeps a gold the runner skipped") {
    val skipped = result("box").copy(rawStatus = "SKIP")
    assertEquals(known.golds["box"], known.updated(listOf(skipped), setOf("box")).golds["box"])
  }

  test("an update drops a gold that passes") {
    val updated = known.updated(listOf(result("box")), setOf("box", "row"))
    assertEquals(setOf("row"), updated.golds.keys)
  }

  test("an update drops a gold upstream removed") {
    assertEquals(setOf("box"), known.updated(emptyList(), setOf("box")).golds.keys)
  }

  test("an update leaves advisory checks out") {
    assertEquals(
      emptyMap(),
      KnownFailures.None.updated(listOf(result("box", "initial raster")), setOf("box")).golds,
    )
  }

  for ((case, bad) in
    listOf("a check without a gold" to "  initial tree", "a gold recorded twice" to "box\nbox")) {
    test("rejects $case") {
      assertFailsWith<IllegalArgumentException> { KnownFailures.parse(bad) }
    }
  }
}

private fun result(name: String, vararg failed: String): GoldResult {
  val gold =
    """
    {"name":"$name","document_base64":"","format_version":2,
     "checks":[{"at":"initial","probe":"tree"},{"at":"initial","probe":"raster","advisory":true}]}
    """
  return GoldResult(
    gold = parseGold(Json.parseToJsonElement(gold).jsonObject),
    status = "",
    rawStatus = "",
    checksTotal = 1,
    checksFailed = failed.size,
    advisoryTotal = 1,
    advisoryFailed = 0,
    durationMs = 0,
    diffs = emptyList(),
    observed = emptyMap(),
    attachments = emptyMap(),
    rasterComparisons = emptyList(),
    componentCount = null,
    diffsByCheck = failed.associateWith { emptyList() },
  )
}
