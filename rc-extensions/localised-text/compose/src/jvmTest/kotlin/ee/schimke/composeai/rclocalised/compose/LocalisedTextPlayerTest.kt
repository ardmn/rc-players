@file:OptIn(ExperimentalTestApi::class)

package ee.schimke.composeai.rclocalised.compose

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.platform.InfiniteAnimationPolicy
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.SkikoComposeUiTest
import androidx.compose.ui.test.v2.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.common.RcPlatformProfiles
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.capture.captureCommonRemoteDocument
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteComposable
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.state.RemoteFloat
import ee.schimke.composeai.rccreation.compose.state.RemoteInt
import ee.schimke.composeai.rccreation.compose.state.RemoteLong
import ee.schimke.composeai.rccreation.compose.state.RemoteString
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rclocalised.RcLocalisedText
import ee.schimke.composeai.rclocalised.RcTextWidth
import ee.schimke.composeai.rclocalised.RcTimeFields
import ee.schimke.composeai.rclocalised.creation.RemoteInstant
import ee.schimke.composeai.rclocalised.creation.RemotePlurals
import ee.schimke.composeai.rclocalised.creation.rememberDateTime
import ee.schimke.composeai.rclocalised.creation.rememberDuration
import ee.schimke.composeai.rclocalised.creation.rememberLocalisedNumber
import ee.schimke.composeai.rclocalised.creation.rememberPlural
import ee.schimke.composeai.rclocalised.creation.rememberRelativeTime
import ee.schimke.composeai.rclocalised.creation.rememberTimePhase
import ee.schimke.composeai.rclocalised.creation.rememberTimeRange
import ee.schimke.composeai.rcplayer.compose.LocalRcInfiniteAnimationPolicy
import ee.schimke.composeai.rcplayer.compose.LocalRcTimeSource
import ee.schimke.composeai.rcplayer.compose.RcComposePlayer
import ee.schimke.composeai.rcplayer.compose.RcPlayerExtensions
import ee.schimke.composeai.rcplayer.compose.rememberRcNamedValues
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcWireExtensions
import ee.schimke.composeai.rcplayer.runtime.RcNamedValue
import ee.schimke.composeai.rcplayer.runtime.RcTimeSource
import java.util.TimeZone
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlinx.coroutines.runBlocking

/** Documents written with the creation functions, in the player. */
val LocalisedTextPlayerTest by testSuite {
  test("the same document is in each reader's language, and changes when the reader does") {
    val reader = Reader("en-GB")
    played(reader, { Everything() }) {
      assertEquals(
        listOf(
          "5 min ago",
          "Mon 14:05",
          "14:05–14:50",
          "1 hr, 5 mins",
          "21.5°C",
          "3 talks",
          "phase 1",
        ),
        texts(),
      )
      reader.settings = RcLocaleSettings("de", "UTC")
      assertEquals(
        listOf(
          "vor 5 Min.",
          "Mo., 14:05",
          "14:05–14:50 Uhr",
          "1 Std., 5 Min.",
          "21,5 °C",
          "3 talks",
          "phase 1",
        ),
        texts(),
      )
    }
  }

  val distances =
    mapOf(
      -10 * MINUTE to "in 10 minutes",
      0L to "now",
      1 * MINUTE to "1 minute ago",
      3 * HOUR to "3 hours ago",
      2 * DAY to "2 days ago",
      8 * DAY to "20 Apr 2026",
    )
  for ((after, expected) in distances) {
    test("5 minutes ago becomes $expected as the clock moves, and nothing is sent to it") {
      val reader = Reader("en-GB")
      played(
        reader,
        {
          val time = RemoteInstant.ofEpochMillis(START)
          RemoteText(rememberRelativeTime(time, RcTextWidth.Long))
        },
      ) {
        assertEquals(listOf("5 minutes ago"), texts())
        reader.now = START + after
        assertEquals(listOf(expected), texts(afterMillis = 61_000))
      }
    }
  }

  for ((after, phase) in mapOf(-1L to 0, 0L to 1, 44 * MINUTE to 1, 45 * MINUTE to 2)) {
    test("$after ms after the start is phase $phase") {
      val reader = Reader("en-GB")
      played(
        reader,
        {
          val end = RemoteInstant.ofEpochMillis(START + 45 * MINUTE)
          val shown = rememberTimePhase(RemoteInstant.ofEpochMillis(START), end)
          RemoteText(shown.toRemoteString())
        },
      ) {
        assertEquals(listOf("1"), texts())
        reader.now = START + after
        assertEquals(listOf("$phase"), texts(afterMillis = 61_000))
      }
    }
  }

  val instants =
    listOf(
      Instants(
        "seconds",
        { RemoteInstant.ofEpochSeconds(RemoteInt.createNamedRemoteInt("at", 0)) },
        RcNamedValue.Integer((START / 1000).toInt()),
      ),
      Instants(
        "milliseconds",
        { RemoteInstant.ofEpochMillis(RemoteLong.createNamedRemoteLong("at", 0L)) },
        RcNamedValue.LongValue(START),
      ),
      Instants(
        "ISO text",
        { RemoteInstant.ofIsoText(RemoteString.createNamedRemoteString("at", "")) },
        RcNamedValue.Text("2026-04-20T14:05:00Z"),
      ),
    )
  for (instant in instants) {
    test("a time the host sets in ${instant.name} is nothing until it is set") {
      val reader = Reader("en-GB")
      played(
        reader,
        {
          val at = remember { instant.make() }
          RemoteText("at ".rs + rememberDateTime(at, RcTimeFields.Time))
        },
      ) {
        assertEquals(listOf("at "), texts())
        reader.values["USER:at"] = instant.value
        assertEquals(listOf("at 14:05"), texts())
      }
    }
  }

  test("a time zone is one of the document's values") {
    val reader = Reader("en-GB")
    played(
      reader,
      {
        val zone = remember { RemoteString.createNamedRemoteString("zone", "Europe/Rome") }
        val local = RemoteInstant.ofIsoText("2026-04-20T09:30".rs)
        RemoteText(rememberDateTime(RemoteInstant.ofEpochMillis(START), RcTimeFields.Time, zone))
        // A local time is one in the zone it is shown in, so it reads as it is written.
        RemoteText(rememberDateTime(local, RcTimeFields.Time, zone))
      },
    ) {
      assertEquals(listOf("16:05", "09:30"), texts())
      reader.values["USER:zone"] = RcNamedValue.Text("Asia/Tokyo")
      assertEquals(listOf("23:05", "09:30"), texts())
      // One that isn't known is the reader's, for reading the local time as for writing it.
      reader.settings = RcLocaleSettings("en-GB", "America/New_York")
      reader.values["USER:zone"] = RcNamedValue.Text("Mars/Base")
      assertEquals(listOf("10:05", "09:30"), texts())
    }
  }

  test("a reader with no zone of their own has the device's, and the next one when it changes") {
    val reader = Reader("en-GB").apply { settings = RcLocaleSettings("en-GB") }
    val before = TimeZone.getDefault()
    try {
      TimeZone.setDefault(TimeZone.getTimeZone("UTC"))
      played(
        reader,
        {
          val zone = remember { RemoteString.createNamedRemoteString("zone", "") }
          RemoteText(rememberDateTime(RemoteInstant.ofEpochMillis(START), RcTimeFields.Time, zone))
        },
      ) {
        assertEquals(listOf("14:05"), texts())
        TimeZone.setDefault(TimeZone.getTimeZone("Europe/Rome"))
        // Has it written again, with a zone that is still none.
        reader.values["USER:zone"] = RcNamedValue.Text("Mars/Base")
        assertEquals(listOf("16:05"), texts())
      }
    } finally {
      TimeZone.setDefault(before)
    }
  }

  val minutes =
    mapOf(
      1f to "1 minuta",
      2f to "2 minuty",
      5f to "5 minut",
      22f to "22 minuty",
      1.5f to "1.5 minuty",
      1200f to "1,200 minut",
    )
  for ((count, expected) in minutes) {
    test("a plural in Polish for a British reader is $expected") {
      val reader = Reader("en-GB")
      val forms =
        RemotePlurals(
          "pl",
          "# minuty".rs,
          one = "# minuta".rs,
          few = "# minuty".rs,
          many = "# minut".rs,
        )
      played(
        reader,
        {
          val value = remember { RemoteFloat.createNamedRemoteFloat("count", 0f) }
          RemoteText(rememberPlural(value, forms))
        },
      ) {
        assertEquals(listOf("0 minut"), texts())
        reader.values["USER:count"] = RcNamedValue.FloatValue(count)
        assertEquals(listOf(expected), texts())
      }
    }
  }

  test("a player without the extension shows the fallback, fixed or computed") {
    val reader = Reader("en-GB", extended = false)
    val content: @Composable @RemoteComposable () -> Unit = {
      val at = RemoteInstant.ofEpochMillis(START)
      val name = remember { RemoteString.createNamedRemoteString("name", "Monday") }
      RemoteText(rememberDateTime(at, RcTimeFields.Time, fallback = "14:05 UTC".rs))
      RemoteText(rememberRelativeTime(at, fallback = "on ".rs + name))
      RemoteText("none:".rs + rememberRelativeTime(at))
    }
    played(reader, content) {
      assertEquals(listOf("14:05 UTC", "on Monday", "none:"), texts())
      reader.values["USER:name"] = RcNamedValue.Text("Tuesday")
      assertEquals(listOf("14:05 UTC", "on Tuesday", "none:"), texts())
    }
    // A player with it never reads them.
    val read = RcDocumentCodec.decode(capture(content), RcWireExtensions(RcLocalisedText))
    assertTrue(read.operations.none { it is RcTextData && it.text == "14:05 UTC" })
  }
}

/** One text for each operation. */
@Composable
@RemoteComposable
private fun Everything() {
  val start = RemoteInstant.ofEpochMillis(START)
  val end = RemoteInstant.ofEpochMillis(START + 45 * MINUTE)
  RemoteText(rememberRelativeTime(start))
  RemoteText(rememberDateTime(start, RcTimeFields.Weekday + RcTimeFields.Time))
  RemoteText(rememberTimeRange(start, end))
  RemoteText(rememberDuration(RemoteFloat(3_900f)))
  RemoteText(rememberLocalisedNumber(RemoteFloat(21.5f), "celsius"))
  RemoteText(
    rememberPlural(RemoteFloat(3f), RemotePlurals("en", "# talks".rs, one = "# talk".rs)),
  )
  RemoteText("phase ".rs + rememberTimePhase(start, end).toRemoteString())
}

private class Instants(val name: String, val make: () -> RemoteInstant, val value: RcNamedValue)

/** Who is reading, and when: five minutes past [START] to begin with. */
private class Reader(language: String, val extended: Boolean = true) {
  var settings by mutableStateOf(RcLocaleSettings(language, "UTC"))
  var now by mutableLongStateOf(START + 5 * MINUTE)
  lateinit var values: MutableMap<String, RcNamedValue>

  val clock =
    object : RcTimeSource by RcTimeSource.System {
      override fun currentTimeMillis() = now
    }
}

private object Ticking : InfiniteAnimationPolicy {
  override suspend fun <R> onInfiniteOperation(block: suspend () -> R): R = block()
}

private fun capture(content: @Composable @RemoteComposable () -> Unit): ByteArray = runBlocking {
  captureCommonRemoteDocument(
    RemoteCreationDisplayInfo(400, 400, 160),
    profile = RcPlatformProfiles.ANDROIDX.withVendorExtensions(),
  ) {
    RemoteColumn { content() }
  }
}

private fun played(
  reader: Reader,
  content: @Composable @RemoteComposable () -> Unit,
  block: SkikoComposeUiTest.() -> Unit,
) {
  val bytes = capture(content)
  runSkikoComposeUiTest(Size(400f, 400f), Density(1f)) {
    setContent {
      val localised = rememberRcLocalisedText(reader.settings)
      val extensions = remember {
        if (reader.extended) RcPlayerExtensions(localised) else RcPlayerExtensions.None
      }
      CompositionLocalProvider(
        LocalRcTimeSource provides reader.clock,
        // A UI test holds what never ends, and a clock never does.
        LocalRcInfiniteAnimationPolicy provides Ticking,
      ) {
        val values = rememberRcNamedValues().also { reader.values = it }
        RcComposePlayer(bytes, extensions, Modifier.fillMaxSize(), namedValues = values)
      }
    }
    block()
  }
}

/** The texts shown, once the player has had the time to notice what changed. */
private fun SkikoComposeUiTest.texts(afterMillis: Long = 2_000): List<String> {
  waitForIdle()
  mainClock.advanceTimeBy(afterMillis)
  waitForIdle()
  return onAllNodes(SemanticsMatcher.keyIsDefined(SemanticsProperties.Text), useUnmergedTree = true)
    .fetchSemanticsNodes()
    .map { node -> node.config[SemanticsProperties.Text].joinToString("").plainSpaces() }
}

private const val START = 1_776_693_900_000 // Monday 2026-04-20T14:05:00Z
private const val MINUTE = 60_000L
private const val HOUR = 60 * MINUTE
private const val DAY = 24 * HOUR

/** Languages put spaces of many widths between their words, which look alike here. */
private fun String.plainSpaces(): String = replace(Regex("[\\u00A0\\u2009\\u202F]"), " ")
