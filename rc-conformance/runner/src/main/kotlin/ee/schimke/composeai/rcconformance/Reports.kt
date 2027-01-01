package ee.schimke.composeai.rcconformance

import ee.schimke.composeai.rcconformance.corpus.Results
import ee.schimke.composeai.rcconformance.runner.ConformanceEngine
import ee.schimke.composeai.rcconformance.runner.Diff
import ee.schimke.composeai.rcconformance.runner.GoldResult
import java.io.File
import kotlin.io.encoding.Base64
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/** The files a run leaves behind, and the text a failed gold prints. */
public object Reports {
  private val json = Json { prettyPrint = true }

  /** Writes `conformance-results.json` and `scorecard.md` into [directory]. */
  public fun write(
    directory: File,
    engine: ConformanceEngine,
    results: List<GoldResult>,
    corpusLocation: String,
    known: KnownFailures = KnownFailures.None,
  ) {
    directory.mkdirs()
    val rendered = Results.render(engine.name, engine.version, results, corpusLocation)
    File(directory, "conformance-results.json")
      .writeText(json.encodeToString(JsonObject.serializer(), rendered))
    File(directory, "scorecard.md").writeText(Scorecard.render(engine.name, results, known))
  }

  /**
   * Why [checkId] failed, one disagreement a line. A picture check's frames are written to [images]
   * when given, because a pixel count alone can't be acted on.
   */
  public fun describe(
    result: GoldResult,
    checkId: String,
    images: File? = null,
    limit: Int = 12,
  ): String = buildString {
    if (checkId == KnownFailures.PLAYS) appendLine("  ${result.error}")
    val diffs = result.diffsByCheck[checkId].orEmpty()
    diffs.take(limit).forEach { appendLine("  ${describe(it)}") }
    if (diffs.size > limit) appendLine("  …and ${diffs.size - limit} more")
    val raster = result.rasterComparisons.find { "${it.at} raster" == checkId }
    if (images != null && raster != null) {
      val directory = File(images, result.gold.name).apply { mkdirs() }
      val frames =
        mapOf(
          "expected" to raster.goldImageBase64,
          "actual" to raster.renderedCanvasBase64,
          "difference" to raster.diffHeatmapBase64,
        )
      frames.forEach { (name, dataUri) ->
        val png = dataUri?.substringAfter("base64,") ?: return@forEach
        val file = File(directory, "${raster.at}-$name.png")
        file.writeBytes(Base64.decode(png))
        appendLine("  $name: ${file.toURI()}")
      }
    }
  }

  private fun describe(diff: Diff): String {
    val target = diff.target?.let { "$it " }.orEmpty()
    return "$target${diff.property}: expected ${short(diff.expected)}, got ${short(diff.actual)}"
  }

  // A raster's expectation is a whole picture in base64.
  private fun short(value: Any): String {
    val text = if (value is JsonPrimitive) value.content else value.toString()
    return if (text.length > MAX_VALUE) text.take(MAX_VALUE) + "…" else text
  }

  private const val MAX_VALUE = 80
}
