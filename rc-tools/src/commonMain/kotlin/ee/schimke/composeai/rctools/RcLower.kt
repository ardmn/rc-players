@file:OptIn(
  ExperimentalRcLiveMedia::class,
  ExperimentalRcLocalisedText::class,
  ExperimentalRcTimeSeries::class,
  ExperimentalRcWireExtension::class,
)

package ee.schimke.composeai.rctools

import ee.schimke.composeai.rclocalised.ExperimentalRcLocalisedText
import ee.schimke.composeai.rclocalised.edit.RcEnglish
import ee.schimke.composeai.rclocalised.edit.RcLocalisedTextLowering
import ee.schimke.composeai.rclowering.RcExtensionLowering
import ee.schimke.composeai.rclowering.lowerExtensions
import ee.schimke.composeai.rclowering.operationsWithMacroBodies
import ee.schimke.composeai.rcmedia.ExperimentalRcLiveMedia
import ee.schimke.composeai.rcmedia.edit.RcLiveMediaLowering
import ee.schimke.composeai.rcplayer.protocol.ExperimentalRcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcWireExtensions
import ee.schimke.composeai.rctimeseries.ExperimentalRcTimeSeries
import ee.schimke.composeai.rctimeseries.RcTimePoints
import ee.schimke.composeai.rctimeseries.RcTimeSeries
import ee.schimke.composeai.rctimeseries.edit.RcTimeSeriesLowering
import ee.schimke.composeai.rcvisibility.edit.RcPartVisibilityLowering
import kotlin.time.Instant

private fun lowerings(readings: Map<String, RcTimePoints>, hour24: Boolean) =
  listOf<RcExtensionLowering>(
    RcLocalisedTextLowering(RcEnglish(hour24)),
    RcTimeSeriesLowering(readings),
    RcLiveMediaLowering,
    RcPartVisibilityLowering,
  )

/** The extensions whose operations [lowered] writes with ordinary ones. */
internal val LOWERED: List<RcWireExtension> =
  lowerings(emptyMap(), hour24 = false).map { it.extension }

private val extensions = RcWireExtensions(LOWERED)

/**
 * This document with the operations of [LOWERED] written with ordinary ones. [readings] are those
 * of its time series, by name: a time and a number on each line.
 */
internal fun RcDocument.lowered(
  path: String,
  readings: Map<String, ByteArray>,
  hour24: Boolean,
  note: (String) -> Unit,
): RcDocument {
  val series = operationsWithMacroBodies(extensions).filterIsInstance<RcTimeSeries>()
  val unused = readings.keys - series.map { it.name }.toSet()
  if (unused.isNotEmpty()) fail("$path: the document has no series ${unused.joinToString(" ")}")
  for (one in series) {
    if (one.name !in readings && one.initial.size == 0) {
      note("there are no readings for ${one.name}, which -r can give: its graph is empty")
    }
  }
  val points = readings.mapValues { (name, bytes) -> points(name, bytes.decodeToString()) }
  try {
    val result = lowerExtensions(lowerings(points, hour24), extensions)
    result.notes.forEach { note(it.toString()) }
    return result.document
  } catch (e: IllegalArgumentException) {
    fail("$path: ${e.message}")
  }
}

/** Whether there is anything in this document for [lowered] to do. */
internal val RcDocument.canLower: Boolean
  get() {
    val ids = LOWERED.map { it.id }
    return operationsWithMacroBodies(extensions).any {
      it is RcExtensionOperation && it.extensionId in ids
    }
  }

/** The readings in [text]: `2026-12-28T14:00:00Z,17.8`, or the milliseconds since 1970 first. */
private fun points(name: String, text: String): RcTimePoints {
  val readings =
    text.lines().withIndex().mapNotNull { (index, line) ->
      if (line.isBlank()) return@mapNotNull null
      val parts = line.trim().split(Regex("[,\\s]+"))
      val time = parts[0].toLongOrNull() ?: Instant.parseOrNull(parts[0])?.toEpochMilliseconds()
      val value = parts.getOrNull(1)?.toFloatOrNull()
      if (time == null || value == null || parts.size != 2) {
        fail("$name:${index + 1}: a reading is a time and a number: 2026-12-28T14:00:00Z,17.8")
      }
      time to value
    }
  return RcTimePoints.of(*readings.sortedBy { it.first }.toTypedArray())
}
