package ee.schimke.composeai.rctimeseries.sample

import androidx.compose.runtime.Composable
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteComposable
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.state.rf
import ee.schimke.composeai.rctimeseries.RcTimeEnd
import ee.schimke.composeai.rctimeseries.RcTimeFormat
import ee.schimke.composeai.rctimeseries.RcTimePoints
import ee.schimke.composeai.rctimeseries.creation.rememberReading
import ee.schimke.composeai.rctimeseries.creation.rememberTimeAt
import ee.schimke.composeai.rctimeseries.creation.rememberTimeScale
import ee.schimke.composeai.rctimeseries.creation.rememberTimeSeries
import kotlin.time.Duration.Companion.minutes

/** The last reading of the series `s`: its value, and its time. */
@Composable
@RemoteComposable
fun LastReading(initial: RcTimePoints = RcTimePoints.Empty) {
  val series = rememberTimeSeries("s", initial)
  val reading = rememberReading(rememberTimeScale(series), series)
  RemoteColumn {
    RemoteText(reading.value.toRemoteString())
    RemoteText(reading.time(RcTimeFormat.DateTime))
  }
}

/** When the last minute of a series with no readings ends. */
@Composable
@RemoteComposable
fun LastMinute() {
  val scale = rememberTimeScale(rememberTimeSeries("s"), length = 1.minutes, end = RcTimeEnd.Now)
  RemoteText(rememberTimeAt(scale, 1f.rf))
}

/** The time of the first reading of the series `s`. */
@Composable
@RemoteComposable
fun FirstTime(initial: RcTimePoints) {
  RemoteText(rememberTimeAt(rememberTimeScale(rememberTimeSeries("s", initial)), 0f.rf))
}
