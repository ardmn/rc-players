package ee.schimke.composeai.rcsamples

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.singleWindowApplication
import ee.schimke.composeai.rccreation.common.RcPlatformProfiles
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.capture.RemoteDensityBehavior
import ee.schimke.composeai.rccreation.compose.capture.captureCommonRemoteDocument
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxSize
import ee.schimke.composeai.rccreation.compose.modifier.padding
import ee.schimke.composeai.rccreation.compose.state.rdp
import ee.schimke.composeai.rccreation.compose.state.rf
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rclocalised.RcDateFields
import ee.schimke.composeai.rclocalised.RcDateLength
import ee.schimke.composeai.rclocalised.RcNumberPattern
import ee.schimke.composeai.rclocalised.RcTextWidth
import ee.schimke.composeai.rclocalised.RcTimeFields
import ee.schimke.composeai.rclocalised.RcTimePattern
import ee.schimke.composeai.rclocalised.compose.RcLocaleSettings
import ee.schimke.composeai.rclocalised.compose.rememberRcLocalisedText
import ee.schimke.composeai.rclocalised.creation.RemoteInstant
import ee.schimke.composeai.rclocalised.creation.rememberDateTime
import ee.schimke.composeai.rclocalised.creation.rememberDuration
import ee.schimke.composeai.rclocalised.creation.rememberLocalisedNumber
import ee.schimke.composeai.rclocalised.creation.rememberRelativeTime
import ee.schimke.composeai.rclocalised.creation.rememberTimeBetween
import ee.schimke.composeai.rclocalised.creation.rememberTimeRange
import ee.schimke.composeai.rcplayer.compose.LocalRcTimeSource
import ee.schimke.composeai.rcplayer.compose.RcComposePlayer
import ee.schimke.composeai.rcplayer.compose.RcPlayerExtensions
import ee.schimke.composeai.rcplayer.runtime.RcTimeSource
import kotlin.time.Instant
import kotlinx.coroutines.runBlocking

// One document for readers of every language. It holds times and numbers, and the player writes
// them
// as its reader does, and writes them again as time passes.
// ./gradlew :rc-feature-samples:run -Psample=LocalisedText

private val Start = Instant.parse("2026-04-20T14:05:00Z").toEpochMilliseconds()
private const val Minute = 60_000L

// 1. Creating the document, once.

private suspend fun talkDocument(): ByteArray =
  captureCommonRemoteDocument(
    RemoteCreationDisplayInfo(320, 280, 160, densityBehavior = RemoteDensityBehavior.Dp),
    profile = RcPlatformProfiles.ANDROIDX.withVendorExtensions(),
  ) {
    val start = RemoteInstant.ofEpochMillis(Start)
    val end = RemoteInstant.ofEpochMillis(Start + 45 * Minute)
    RemoteColumn(RemoteModifier.fillMaxSize().padding(16.rdp)) {
      RemoteText("Compose everywhere".rs)
      // "in 10 minutes", which counts down by itself. A player that can't write it has the
      // fallback.
      RemoteText(rememberRelativeTime(start, RcTextWidth.Long, fallback = "20 April, 14:05 UTC".rs))
      // Fields, which each language puts in its own order.
      val day = RcTimeFields.of(RcDateFields.MonthDayWeekday, length = RcDateLength.Long)
      RemoteText(rememberDateTime(start, day))
      RemoteText(rememberTimeRange(start, end))
      // How long it is, as text. Between now and another time, it goes on by itself.
      RemoteText(rememberDuration(start, end, RcTextWidth.Long))
      // Lengths as numbers, to calculate with: how much of the wait since the doors opened is over.
      val doors = RemoteInstant.ofEpochMillis(Start - 40 * Minute)
      val waited = rememberTimeBetween(doors, RemoteInstant.Now) / rememberTimeBetween(doors, start)
      RemoteText(rememberLocalisedNumber(waited, RcNumberPattern("0%")))
      // A pattern, whose order is the same in all of them.
      RemoteText(rememberDateTime(start, RcTimePattern("EEE d MMM, HH:mm")))
      RemoteText(rememberLocalisedNumber(1250.5f.rf, RcNumberPattern("#,##0.00")))
      RemoteText(rememberLocalisedNumber(0.85f.rf, RcNumberPattern("0%")))
      RemoteText(rememberLocalisedNumber(21.5f.rf, unit = "celsius"))
    }
  }

// 2. Playing it. The languages are to tap here: `rememberRcLocalisedText()` has the reader's own.

@Composable
fun LocalisedText() {
  val document = remember { runBlocking { talkDocument() } }
  var language by remember { mutableStateOf("en-GB") }
  val clock = remember { MovableClock(Start - 10 * Minute) }
  val localised = rememberRcLocalisedText(RcLocaleSettings(language, timeZone = "Europe/Berlin"))
  Column {
    CompositionLocalProvider(LocalRcTimeSource provides clock) {
      RcComposePlayer(
        document,
        remember(localised) { RcPlayerExtensions(localised) },
        Modifier.fillMaxWidth().weight(1f),
      )
    }
    Row {
      for (tag in listOf("en-GB", "de", "ja", "ar-EG")) {
        BasicText(tag, Modifier.clickable { language = tag }.padding(16.dp))
      }
      BasicText("Later", Modifier.clickable { clock.millis += 5 * Minute }.padding(16.dp))
    }
  }
}

/** Ten minutes before the talk, until it is moved. An app leaves this out, for the time it is. */
private class MovableClock(start: Long) : RcTimeSource by RcTimeSource.System {
  var millis by mutableLongStateOf(start)

  override fun currentTimeMillis(): Long = millis
}

fun main() = singleWindowApplication(title = "Localised text") { LocalisedText() }
