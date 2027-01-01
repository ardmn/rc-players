@file:OptIn(ExperimentalTestApi::class)

package ee.schimke.composeai.rcsamples

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asSkiaBitmap
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.platform.InfiniteAnimationPolicy
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.ComposeTimeoutException
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.SkikoComposeUiTest
import androidx.compose.ui.test.click
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipe
import androidx.compose.ui.test.v2.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.compose.LocalRcInfiniteAnimationPolicy
import java.io.File
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import org.jetbrains.skia.EncodedImageFormat
import org.jetbrains.skia.Image

/** Each sample does what it says it does. */
val SamplesTest by testSuite {
  test("VendorDrawing draws the line") {
    sample("VendorDrawing", { VendorDrawing() }) {
      shows("Steps this week")
      val pixels = captureToImage().toPixelMap()
      val purple = Color(0xFF6750A4)
      assertTrue(
        (0 until pixels.width).any { x -> (0 until pixels.height).any { pixels[x, it] == purple } },
      )
    }
  }

  test("HostList keeps each row's taps as the list changes") {
    sample("HostList", { HostList() }) {
      shows("Ada: 0", "Grace: 0", "Mary: 0")
      tap("Mary: 0")
      shows("Ada: 0", "Grace: 0", "Mary: 1")
      tap("Add Joan")
      tap("Reverse")
      shows("Joan: 0", "Mary: 1", "Grace: 0", "Ada: 0")
    }
  }

  test("StructuredData shows the app's JSON and writes back into it") {
    sample("StructuredData", { StructuredData() }) {
      shows("Corner shop", "[  ] Apples", "[x] Bread")
      tap("[  ] Apples")
      shows("Corner shop", "[x] Apples", "[x] Bread")
      assertTrue(texts().last().contains(Regex(""""Apples", *"done": *true""")), texts().last())
      tap("Go to the hardware store")
      shows("Hardware store", "[  ] Hammer", "[  ] Nails", "[x] Tape")
    }
  }

  test("StreamedData shows both players each change") {
    sample("StreamedData", { StreamedData() }) {
      shows("Leeds 4", "York 9", "Leeds 4", "York 9")
      tap("Delay York")
      shows("Leeds 4", "York 15", "Leeds 4", "York 15")
      tap("Add Hull")
      shows("Leeds 4", "Hull 7", "York 15", "Leeds 4", "Hull 7", "York 15")
    }
  }

  test("LiveQuery shows a vote at once, and takes back one that is refused") {
    sample("LiveQuery", { LiveQuery() }) {
      shows("Compose everywhere: 2", "Tiny documents: 1", "Keynote: 0", "Up to date")
      tap("Keynote: 0")
      shows("Compose everywhere: 2", "Tiny documents: 1", "Keynote: 1", "Voting")
      shows("Compose everywhere: 2", "Tiny documents: 1", "Keynote: 0", "Voting is closed")
      tap("Tiny documents: 1")
      shows("Compose everywhere: 2", "Tiny documents: 2", "Keynote: 0", "Up to date")
      tap("Someone else votes")
      shows("Tiny documents: 3", "Compose everywhere: 2", "Keynote: 0", "Up to date")
    }
  }

  test("PartVisibility tells the app which talks were on the screen") {
    sample("PartVisibility", { PartVisibility() }) {
      shows("Read: keynote, compose, tiny, wear")
      onNode(hasText("Compose everywhere")).performTouchInput {
        swipe(center, center - Offset(0f, 600f), durationMillis = 500)
      }
      shows("Read: keynote, compose, tiny, wear, agents, party")
    }
  }

  test("LiveMedia plays the camera under the card's text, and stops at a tap") {
    sample("LiveMedia", { LiveMedia() }) {
      shows("Front door", "Connecting", "Pause")
      shows("Front door", "Live", "Pause")
      val sky = Color(0xFF90CAF9)
      assertEquals(sky, captureToImage().toPixelMap()[700, 20])
      tap("Pause")
      shows("Front door", "Paused", "Play")
      assertEquals(sky, captureToImage().toPixelMap()[700, 20])
      tap("Play")
      shows("Front door", "Live", "Pause")
    }
  }

  test("MediaControls pauses, skips and drags through the video") {
    sample("MediaControls", { MediaControls() }) {
      shows("Remote Compose in a minute", "Previous", "Back", "Pause", "Forward", "Like")
      tap("Like")
      shows("Liked")
      tap("Pause")
      shows("Play")
      tap("Forward")
      tap("Forward")
      waitForIdle()
      val bar = playedTo()
      assertTrue(bar in 220..300, "20 seconds or a little more of 60 is played, not to $bar")
      // The card fills the window's width.
      onRoot().performTouchInput {
        down(Offset(180f, BAR_Y))
        moveTo(Offset(400f, BAR_Y))
      }
      waitForIdle()
      assertEquals(400f, playedTo().toFloat(), 4f)
      onRoot().performTouchInput { moveTo(Offset(540f, BAR_Y)) }
      waitForIdle()
      onRoot().performTouchInput { up() }
      waitForIdle()
      assertEquals(540f, playedTo().toFloat(), 4f)
    }
  }

  test("Particles snows, burns, and sets off fireworks at a tap") {
    // Snow never stops falling, so the test moves the clock itself.
    sample("Particles", { Particles() }, autoAdvance = false) {
      mainClock.advanceTimeBy(12_000)
      waitForIdle()
      val night = Color(0xFF101A33)
      fun lit(columns: IntRange, rows: IntRange): Int {
        val pixels = captureToImage().toPixelMap()
        return columns.sumOf { x -> rows.count { pixels[x, it] != night } }
      }
      assertTrue(lit(60..140, 560..700) > 500, "the fire")
      val settled = lit(230..630, 428..439)
      assertTrue(settled > 200, "snow on the card's top edge: $settled")
      val sky = lit(240..480, 80..320)
      onRoot().performTouchInput { click(Offset(360f, 200f)) }
      mainClock.advanceTimeBy(500)
      waitForIdle()
      assertTrue(lit(240..480, 80..320) > sky + 1_000, "the sparks")
    }
  }

  test("TimeSeries shows each new reading") {
    sample("TimeSeries", { TimeSeries() }) {
      shows("Living room", "20.5 °C at 14:00")
      tap("Open a window")
      shows("Living room", "16.0 °C at 14:05")
    }
  }

  for ((language, expected) in localised) {
    test("LocalisedText is in $language, and counts down") {
      sample("LocalisedText-$language", { Ticking { LocalisedText() } }) {
        shows("in 10 minutes")
        tap(language)
        shows(*expected.dropLast(1).toTypedArray())
        tap("Later")
        shows(expected.last())
      }
    }
  }
}

/** What each reader sees ten minutes before the talk, and at the end how far it is after five. */
private val localised =
  mapOf(
    "en-GB" to
      listOf(
        "in 10 minutes",
        "Monday 20 April",
        "16:05–16:50",
        "45 minutes",
        "75%",
        "Mon 20 Apr, 16:05",
        "1,250.50",
        "85%",
        "21.5°C",
        "in 5 minutes",
      ),
    "ar-EG" to listOf("خلال ١٠ دقائق", "الاثنين، ٢٠ أبريل", "١٬٢٥٠٫٥٠", "خلال ٥ دقائق"),
    "de" to
      listOf(
        "in 10 Minuten",
        "Montag, 20. April",
        "16:05–16:50 Uhr",
        "45 Minuten",
        "75 %",
        "Mo. 20 Apr., 16:05",
        "1.250,50",
        "85 %",
        "21,5 °C",
        "in 5 Minuten",
      ),
    "ja" to
      listOf(
        "10 分後",
        "4月20日月曜日",
        "16時05分～16時50分",
        "45 分",
        "75%",
        "月 20 4月, 16:05",
        "1,250.50",
        "85%",
        "21.5°C",
        "5 分後",
      ),
  )

/** Lets the player's clock tick, which a UI test holds as it does whatever never ends. */
@Composable
private fun Ticking(content: @Composable () -> Unit) {
  CompositionLocalProvider(LocalRcInfiniteAnimationPolicy provides NeverHeld, content = content)
}

private object NeverHeld : InfiniteAnimationPolicy {
  override suspend fun <R> onInfiniteOperation(block: suspend () -> R): R = block()
}

private fun sample(
  name: String,
  content: @Composable () -> Unit,
  autoAdvance: Boolean = true,
  check: SkikoComposeUiTest.() -> Unit,
) =
  runSkikoComposeUiTest(Size(720f, 720f), Density(2f)) {
    mainClock.autoAdvance = autoAdvance
    setContent { Box(Modifier.fillMaxSize().background(Color.White)) { content() } }
    check()
    System.getProperty("rc.samples.renders")?.let { directory ->
      val image = Image.makeFromBitmap(captureToImage().asSkiaBitmap())
      val png = checkNotNull(image.encodeToData(EncodedImageFormat.PNG)).bytes
      File(directory).also { it.mkdirs() }.resolve("$name.png").writeBytes(png)
    }
  }

private fun SkikoComposeUiTest.tap(text: String) {
  onNode(hasText(text)).performTouchInput { click() }
}

/** Waits until [expected] are among the texts on the screen, in this order. */
private fun SkikoComposeUiTest.shows(vararg expected: String) {
  try {
    waitUntil(timeoutMillis = 15_000) { texts().filter { it in expected } == expected.toList() }
  } catch (_: ComposeTimeoutException) {
    assertEquals(expected.toList(), texts())
  }
}

private fun SkikoComposeUiTest.texts(): List<String> =
  onAllNodes(SemanticsMatcher.keyIsDefined(SemanticsProperties.Text), useUnmergedTree = true)
    .fetchSemanticsNodes()
    .map { node -> node.config[SemanticsProperties.Text].joinToString("") }
    // Languages put spaces of many widths between their words, which look alike here.
    .map { it.replace(Regex("[\\u00A0\\u2009\\u202F]"), " ") }

private const val BAR_Y = 210f

/** Where the red of the sample's bar ends. */
private fun SkikoComposeUiTest.playedTo(): Int {
  val pixels = captureToImage().toPixelMap()
  return (0 until pixels.width).count { pixels[it, BAR_Y.toInt()] == Color(0xFFE53935) }
}
