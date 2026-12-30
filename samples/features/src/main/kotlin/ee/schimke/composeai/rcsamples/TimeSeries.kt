package ee.schimke.composeai.rcsamples

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.singleWindowApplication
import ee.schimke.composeai.rccreation.common.RcPlatformProfiles
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.capture.RemoteDensityBehavior
import ee.schimke.composeai.rccreation.compose.capture.captureCommonRemoteDocument
import ee.schimke.composeai.rccreation.compose.layout.RemoteCanvas
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteOffset
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxSize
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxWidth
import ee.schimke.composeai.rccreation.compose.modifier.height
import ee.schimke.composeai.rccreation.compose.modifier.padding
import ee.schimke.composeai.rccreation.compose.state.DecimalFormat
import ee.schimke.composeai.rccreation.compose.state.RemotePaint
import ee.schimke.composeai.rccreation.compose.state.rc
import ee.schimke.composeai.rccreation.compose.state.rdp
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rccreation.compose.state.toRemoteString
import ee.schimke.composeai.rcplayer.compose.RcComposePlayer
import ee.schimke.composeai.rcplayer.compose.RcPlayerExtensions
import ee.schimke.composeai.rctimeseries.compose.RcTimeSeriesPlayerExtension
import ee.schimke.composeai.rctimeseries.compose.RcTimeSeriesStore
import ee.schimke.composeai.rctimeseries.creation.drawTimeArea
import ee.schimke.composeai.rctimeseries.creation.drawTimeLine
import ee.schimke.composeai.rctimeseries.creation.followTouch
import ee.schimke.composeai.rctimeseries.creation.rememberReading
import ee.schimke.composeai.rctimeseries.creation.rememberTimeScale
import ee.schimke.composeai.rctimeseries.creation.rememberTimeScrub
import ee.schimke.composeai.rctimeseries.creation.rememberTimeSeries
import java.time.LocalDate
import java.time.ZoneId
import kotlin.math.sin
import kotlin.time.Duration.Companion.hours
import kotlin.time.Duration.Companion.minutes
import kotlinx.coroutines.runBlocking

// A graph that takes one new reading at a time. The document is made once and holds no readings.
// ./gradlew :rc-feature-samples:run -Psample=TimeSeries

// 1. The document: a graph of the last 12 hours of a series, by its name.

private suspend fun roomDocument(): ByteArray =
  captureCommonRemoteDocument(
    RemoteCreationDisplayInfo(320, 200, 160, densityBehavior = RemoteDensityBehavior.Dp),
    profile = RcPlatformProfiles.ANDROIDX.withVendorExtensions(),
  ) {
    val temperature = rememberTimeSeries("temperature", gapAfter = 30.minutes)
    val scale = rememberTimeScale(temperature, length = 12.hours)
    // Where the finger was last, and the reading there: the newest until there is one.
    val scrub = rememberTimeScrub()
    val reading = rememberReading(scale, temperature, scrub.position)
    val blue = RemotePaint { color = Color(0xFF257DE0).rc }

    RemoteColumn(RemoteModifier.fillMaxSize().padding(16.rdp)) {
      RemoteText("Living room".rs)
      RemoteText(reading.value.toRemoteString(OneDecimal) + " °C at " + reading.time())
      RemoteCanvas(RemoteModifier.fillMaxWidth().height(100.rdp)) {
        followTouch(scrub)
        drawTimeArea(scale, temperature, RemotePaint { color = Color(0x66257DE0).rc }, fades = true)
        drawTimeLine(scale, temperature, 2.rdp.toPx(), blue)
        drawCircle(blue, 4.rdp.toPx(), RemoteOffset(reading.x * width, reading.y * height))
      }
    }
  }

private val OneDecimal =
  DecimalFormat().apply {
    minimumFractionDigits = 1
    maximumFractionDigits = 1
  }

// 2. The app: it keeps the readings, and adds each as it comes. The player does the rest.

private class Sensor {
  val readings = RcTimeSeriesStore()
  private var time =
    LocalDate.now().atTime(14, 0).atZone(ZoneId.systemDefault()).toInstant().toEpochMilli() -
      144 * FIVE_MINUTES

  init {
    // Every five minutes of the 12 hours to 14:00, but for a while when the sensor was off.
    for (i in 0..144) if (i !in 60..80) read(20.5 + sin(i / 144.0 * 6.283) * 2) else skip()
  }

  private fun skip() {
    time += FIVE_MINUTES
  }

  fun read(temperature: Double) {
    readings.append("temperature", time, temperature.toFloat())
    skip()
  }
}

private const val FIVE_MINUTES = 5 * 60 * 1000L

@Composable
fun TimeSeries() {
  val sensor = remember { Sensor() }
  val document = remember { runBlocking { roomDocument() } }
  val extensions = remember { RcPlayerExtensions(RcTimeSeriesPlayerExtension(sensor.readings)) }
  Column(Modifier.fillMaxSize()) {
    RcComposePlayer(document, extensions, Modifier.fillMaxWidth().weight(1f))
    BasicText("Open a window", Modifier.clickable { sensor.read(16.0) }.padding(16.dp))
    BasicText("Turn the heating up", Modifier.clickable { sensor.read(24.0) }.padding(16.dp))
  }
}

fun main() = singleWindowApplication(title = "A time series") { TimeSeries() }
