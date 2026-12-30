package ee.schimke.composeai.rctimeseries.sample

import androidx.compose.runtime.Composable
import ee.schimke.composeai.rccreation.common.RcPlatformProfiles
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.capture.RemoteDensityBehavior
import ee.schimke.composeai.rccreation.compose.capture.captureCommonRemoteDocument
import ee.schimke.composeai.rccreation.compose.layout.RemoteArrangement
import ee.schimke.composeai.rccreation.compose.layout.RemoteCanvas
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteComposable
import ee.schimke.composeai.rccreation.compose.layout.RemoteOffset
import ee.schimke.composeai.rccreation.compose.layout.RemoteRow
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.background
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxSize
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxWidth
import ee.schimke.composeai.rccreation.compose.modifier.height
import ee.schimke.composeai.rccreation.compose.modifier.padding
import ee.schimke.composeai.rccreation.compose.state.DecimalFormat
import ee.schimke.composeai.rccreation.compose.state.RemoteColor
import ee.schimke.composeai.rccreation.compose.state.RemotePaint
import ee.schimke.composeai.rccreation.compose.state.RemoteString
import ee.schimke.composeai.rccreation.compose.state.rdp
import ee.schimke.composeai.rccreation.compose.state.rf
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rccreation.compose.state.rsp
import ee.schimke.composeai.rccreation.compose.state.toRemoteString
import ee.schimke.composeai.rctimeseries.RcTimeAggregate
import ee.schimke.composeai.rctimeseries.RcTimeEnd
import ee.schimke.composeai.rctimeseries.RcTimeFormat
import ee.schimke.composeai.rctimeseries.creation.drawTimeArea
import ee.schimke.composeai.rctimeseries.creation.drawTimeBand
import ee.schimke.composeai.rctimeseries.creation.drawTimeBars
import ee.schimke.composeai.rctimeseries.creation.drawTimeLine
import ee.schimke.composeai.rctimeseries.creation.followTouch
import ee.schimke.composeai.rctimeseries.creation.rememberBuckets
import ee.schimke.composeai.rctimeseries.creation.rememberReading
import ee.schimke.composeai.rctimeseries.creation.rememberTimeAt
import ee.schimke.composeai.rctimeseries.creation.rememberTimeScale
import ee.schimke.composeai.rctimeseries.creation.rememberTimeScrub
import ee.schimke.composeai.rctimeseries.creation.rememberTimeSeries
import kotlin.time.Duration.Companion.days
import kotlin.time.Duration.Companion.hours
import kotlin.time.Duration.Companion.minutes

const val TEMPERATURE = "temperature"
const val TARGET = "target"
const val ENERGY = "energy"

/**
 * A day of a room's temperature with the target it was set to, where a finger on the graph shows
 * the value and time under it. The document has no readings: the host adds each as it comes.
 */
@Composable
@RemoteComposable
fun RoomCard() {
  val temperature = rememberTimeSeries(TEMPERATURE, gapAfter = 30.minutes)
  val target = rememberTimeSeries(TARGET, holds = true)
  val scale = rememberTimeScale(temperature, target, length = 24.hours, end = RcTimeEnd.Now)
  val scrub = rememberTimeScrub()
  val reading = rememberReading(scale, temperature, scrub.position)
  val degrees =
    reading.isPresent.select(reading.value.toRemoteString(OneDecimal) + " °C", "No reading".rs)
  Card {
    Heading("Living room".rs, degrees + "  " + reading.time())
    RemoteCanvas(RemoteModifier.fillMaxWidth().height(120.rdp)) {
      followTouch(scrub)
      drawTimeArea(scale, temperature, RemotePaint { color = RemoteColor(BLUE_FILL) }, fades = true)
      drawTimeLine(scale, target, 1.5f.rf * DP.rf, RemotePaint { color = RemoteColor(ORANGE) })
      drawTimeLine(scale, temperature, 2f.rf * DP.rf, RemotePaint { color = RemoteColor(BLUE) })
      drawConditionally(reading.isPresent) {
        val at = RemoteOffset(reading.x * width, reading.y * height)
        drawCircle(RemotePaint { color = RemoteColor(SURFACE) }, 6f.rf * DP.rf, at)
        drawCircle(RemotePaint { color = RemoteColor(BLUE) }, 4f.rf * DP.rf, at)
      }
    }
    Ends(rememberTimeAt(scale, 0f.rf), rememberTimeAt(scale, 1f.rf))
    RemoteText("Target".rs, color = RemoteColor(ORANGE_TEXT), fontSize = 12.rsp)
  }
}

/** The same readings by the day: what was used each day, or how far the temperature went. */
@Composable
@RemoteComposable
fun WeekCard() {
  val energy = rememberTimeSeries(ENERGY)
  val daily = rememberBuckets(energy, 1.days, RcTimeAggregate.Sum)
  val scale = rememberTimeScale(daily, length = 7.days, includesZero = true)
  val today = rememberReading(scale, daily)
  Card {
    Heading("Energy each day".rs, "Today ".rs + today.value.toRemoteString(OneDecimal) + " kWh")
    RemoteCanvas(RemoteModifier.fillMaxWidth().height(120.rdp)) {
      drawTimeBars(scale, daily, 4f.rf * DP.rf, RemotePaint { color = RemoteColor(BLUE) })
    }
    Ends(
      rememberTimeAt(scale, 0f.rf, RcTimeFormat.Date),
      today.time(RcTimeFormat.Date),
    )
  }
}

/** The least and the most of each hour, and the mean between them. */
@Composable
@RemoteComposable
fun RangeCard() {
  val temperature = rememberTimeSeries(TEMPERATURE)
  val least = rememberBuckets(temperature, 1.hours, RcTimeAggregate.Min)
  val most = rememberBuckets(temperature, 1.hours, RcTimeAggregate.Max)
  val mean = rememberBuckets(temperature, 1.hours, RcTimeAggregate.Mean)
  val scale = rememberTimeScale(least, most)
  Card {
    Heading(
      "Hourly range".rs,
      "Last hour ".rs +
        rememberReading(scale, least).value.toRemoteString(OneDecimal) +
        " to " +
        rememberReading(scale, most).value.toRemoteString(OneDecimal) +
        " °C",
    )
    RemoteCanvas(RemoteModifier.fillMaxWidth().height(120.rdp)) {
      drawTimeBand(scale, least, most, RemotePaint { color = RemoteColor(BLUE_FILL) })
      drawTimeLine(scale, mean, 2f.rf * DP.rf, RemotePaint { color = RemoteColor(BLUE) })
    }
    Ends(rememberTimeAt(scale, 0f.rf), rememberTimeAt(scale, 1f.rf))
  }
}

@Composable
@RemoteComposable
private fun Card(content: @Composable @RemoteComposable () -> Unit) {
  RemoteColumn(
    RemoteModifier.fillMaxSize().background(RemoteColor(SURFACE)).padding(16.rdp),
    verticalArrangement = RemoteArrangement.spacedBy(6.rdp),
    content = { content() },
  )
}

@Composable
@RemoteComposable
private fun Heading(title: RemoteString, value: RemoteString) {
  RemoteText(title, color = RemoteColor(INK), fontSize = 16.rsp)
  RemoteText(value, color = RemoteColor(SECOND_INK), fontSize = 14.rsp)
}

@Composable
@RemoteComposable
private fun Ends(start: RemoteString, end: RemoteString) {
  RemoteRow(
    RemoteModifier.fillMaxWidth(),
    horizontalArrangement = RemoteArrangement.SpaceBetween,
  ) {
    RemoteText(start, color = RemoteColor(SECOND_INK), fontSize = 12.rsp)
    RemoteText(end, color = RemoteColor(SECOND_INK), fontSize = 12.rsp)
  }
}

private val OneDecimal =
  DecimalFormat().apply {
    minimumFractionDigits = 1
    maximumFractionDigits = 1
  }

/** Pixels to a dp in [DISPLAY]. */
private const val DP = 2f

val DISPLAY: RemoteCreationDisplayInfo =
  RemoteCreationDisplayInfo(720, 480, 320, densityBehavior = RemoteDensityBehavior.Pixels)

/** AndroidX's profile, for a document that may also have a vendor's operations. */
val PROFILE = RcPlatformProfiles.ANDROIDX.withVendorExtensions()

suspend fun document(content: @Composable @RemoteComposable () -> Unit): ByteArray =
  captureCommonRemoteDocument(DISPLAY, profile = PROFILE, content = content)

private const val SURFACE = 0xFFFFFFFF.toInt()
private const val INK = 0xFF191919.toInt()
private const val SECOND_INK = 0xFF666666.toInt()
const val BLUE = 0xFF257DE0.toInt()
private const val BLUE_FILL = 0x66257DE0
const val ORANGE = 0xFFF47230.toInt()
private const val ORANGE_TEXT = 0xFFB8470C.toInt()
