@file:OptIn(ExperimentalTestApi::class)

package ee.schimke.composeai.rcvisibility.compose

import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SkikoComposeUiTest
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.v2.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.LifecycleRegistry
import androidx.lifecycle.compose.LocalLifecycleOwner
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.common.RcPlatformProfiles
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.capture.captureCommonRemoteDocument
import ee.schimke.composeai.rccreation.compose.layout.RemoteBox
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteComposable
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxSize as remoteFillMaxSize
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxWidth as remoteFillMaxWidth
import ee.schimke.composeai.rccreation.compose.modifier.height as remoteHeight
import ee.schimke.composeai.rccreation.compose.modifier.rememberRemoteScrollState
import ee.schimke.composeai.rccreation.compose.modifier.verticalScroll as remoteVerticalScroll
import ee.schimke.composeai.rccreation.compose.modifier.visibility
import ee.schimke.composeai.rccreation.compose.state.rdp
import ee.schimke.composeai.rccreation.compose.state.ri
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rcplayer.compose.RcComposePlayer
import ee.schimke.composeai.rcplayer.compose.RcPlayerExtensions
import ee.schimke.composeai.rcvisibility.creation.reportVisibility
import kotlin.test.assertEquals
import kotlin.time.AbstractLongTimeSource
import kotlin.time.Duration
import kotlin.time.DurationUnit
import kotlin.time.TimeSource
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancel
import kotlinx.coroutines.runBlocking

/** A window of 100 by 100, with a document of rows of 40, each a part of its own. */
val RcPartVisibilityTest by testSuite {
  test("what is on the screen for a second is seen, and nothing else") {
    playing({ Player(rows(6)) }) {
      after(900)
      told()
      after(200)
      told("+0", "+1", "+2")
      after(5_000)
      told()
    }
  }

  test("a player in a list reports what the list scrolls in and out") {
    val scroll = ScrollState(0)
    playing({
      Column(Modifier.size(100.dp).verticalScroll(scroll)) {
        Player(rows(6), Modifier.height(240.dp))
      }
    }) {
      after(1_100)
      told("+0", "+1", "+2")
      runOnIdle { scroll.dispatchRawDelta(100f) }
      after(100)
      told("-0", "-1")
      after(1_000)
      told("+3", "+4")
    }
  }

  test("a scroll of the document's own reports the rows it shows") {
    playing({ Player(rows(6, scrolls = true)) }) {
      after(1_100)
      told("+0", "+1", "+2")
      onRoot().performTouchInput {
        down(Offset(50f, 90f))
        repeat(8) { moveBy(Offset(0f, -10f), delayMillis = 200) }
        advanceEventTime(200)
        up()
      }
      after(100)
      val told = take()
      assertEquals(listOf("-0", "-1"), told.filter { it.startsWith("-") })
      after(1_100)
      assertEquals(listOf("+3"), (told + take()).filter { it.startsWith("+") }.sorted())
    }
  }

  test("a part that leaves before its time was not seen") {
    var shown by mutableStateOf(true)
    playing({ if (shown) Player(rows(1)) }) {
      after(900)
      shown = false
      after(2_000)
      told()
    }
  }

  test("a new version of the document doesn't interrupt a part it still has") {
    var bytes by mutableStateOf(rows(2))
    playing({ Player(bytes) }) {
      repeat(3) {
        after(400)
        bytes = rows(if (it % 2 == 0) 3 else 2)
      }
      after(100)
      told("+0", "+1")
      bytes = rows(1)
      after(300)
      // From the first version on, and not the wait for another that has it.
      assertEquals(mapOf<String?, Long>("1" to 13), shown())
      told("-1")
    }
  }

  test("the same part in two places is one, visible while either is") {
    val scroll = ScrollState(0)
    val twice = captured {
      RemoteColumn(RemoteModifier.remoteFillMaxSize()) {
        for (id in listOf("ad", "0", "ad", "1", "2", "3")) RemoteBox(row(id, 40))
      }
    }
    playing({
      Column(Modifier.size(100.dp).verticalScroll(scroll)) {
        Player(twice, Modifier.height(240.dp))
      }
    }) {
      after(1_100)
      told("+0", "+ad")
      runOnIdle { scroll.dispatchRawDelta(60f) }
      after(1_100)
      told("+1")
      runOnIdle { scroll.dispatchRawDelta(65f) }
      after(100)
      told("-0", "-ad")
    }
  }

  test("an invisible component and one that is gone are not seen, whatever holds them") {
    val hidden = captured {
      RemoteColumn(RemoteModifier.remoteFillMaxSize()) {
        RemoteBox(row("gone", 20).visibility(0.ri))
        RemoteBox(row("invisible", 20).visibility(2.ri))
        RemoteColumn(RemoteModifier.visibility(2.ri)) { RemoteBox(row("inside", 20)) }
        RemoteBox(row("visible", 20))
      }
    }
    playing({ Player(hidden) }) {
      after(1_100)
      told("+visible")
    }
  }

  test("a part taller than the window is seen by what the window holds") {
    val tall = captured { RemoteBox(row("tall", 1_000)) }
    val scroll = ScrollState(300)
    playing({
      Column(Modifier.size(100.dp).verticalScroll(scroll)) {
        Player(tall, Modifier.height(1_000.dp))
      }
    }) {
      after(1_100)
      told("+tall")
    }
  }

  test("a text is a part too") {
    val text = captured { RemoteText("Hello".rs, row("text", 40)) }
    playing({ Player(text) }) {
      after(1_100)
      told("+text")
    }
  }

  test("in the background nothing is visible") {
    val owner =
      object : LifecycleOwner {
        override val lifecycle = LifecycleRegistry.createUnsafe(this)
      }
    owner.lifecycle.currentState = Lifecycle.State.STARTED
    playing({
      CompositionLocalProvider(LocalLifecycleOwner provides owner) { Player(rows(1)) }
    }) {
      after(1_100)
      told("+0")
      runOnIdle { owner.lifecycle.currentState = Lifecycle.State.CREATED }
      after(100)
      told("-0")
      after(2_000)
      told()
      runOnIdle { owner.lifecycle.currentState = Lifecycle.State.STARTED }
      after(1_100)
      told("+0")
    }
  }

  test("a player that goes away tells of every part it still showed") {
    var shown by mutableStateOf(true)
    playing({ if (shown) Player(rows(2)) }) {
      after(1_100)
      told("+0", "+1")
      shown = false
      after(20)
      told("-0", "-1")
    }
  }

  test("a name the app didn't ask for is not reported") {
    val other = captured {
      RemoteColumn(RemoteModifier.remoteFillMaxSize()) {
        RemoteBox(RemoteModifier.remoteFillMaxWidth().remoteHeight(40.rdp).reportVisibility("spy"))
        RemoteBox(row("0", 40))
      }
    }
    playing({ Player(other) }) {
      after(1_100)
      told("+0")
    }
  }

  test("a part that is seen at once is seen once, whatever scope it is told in") {
    val document = captured {
      RemoteBox(
        RemoteModifier.remoteFillMaxSize().reportVisibility("row", "0".rs, after = Duration.ZERO),
      )
    }
    val seen = mutableListOf<String?>()
    // Runs what is launched before launch() returns, as Dispatchers.Main.immediate can.
    val scope = CoroutineScope(Dispatchers.Unconfined)
    val visibility = RcPartVisibility(scope, setOf("row")) { seen += it.part.value }
    playing({
      RcComposePlayer(
        document,
        remember { RcPlayerExtensions(visibility) },
        Modifier.size(100.dp),
      )
    }) {
      after(1_000)
      assertEquals(listOf<String?>("0"), seen)
    }
    scope.cancel()
  }

  test("a player without the extension plays the document") {
    val document = captured {
      RemoteBox(RemoteModifier.reportVisibility("row", "0".rs)) { RemoteText("Hello".rs) }
    }
    playing({ RcComposePlayer(document, modifier = Modifier.size(100.dp)) }) {
      hasText("Hello")
      told()
    }
  }
}

private fun row(id: String, height: Int) =
  RemoteModifier.remoteFillMaxWidth().remoteHeight(height.rdp).reportVisibility("row", id.rs)

private fun rows(count: Int, scrolls: Boolean = false): ByteArray = captured {
  val column = RemoteModifier.remoteFillMaxSize()
  RemoteColumn(
    if (scrolls) column.remoteVerticalScroll(rememberRemoteScrollState()) else column,
  ) {
    repeat(count) { RemoteBox(row("$it", 40)) }
  }
}

private fun captured(content: @Composable @RemoteComposable () -> Unit): ByteArray = runBlocking {
  captureCommonRemoteDocument(
    RemoteCreationDisplayInfo(100, 100, 160),
    profile = RcPlatformProfiles.ANDROIDX.withVendorExtensions(),
    content = content,
  )
}

private class Playing(
  private val test: SkikoComposeUiTest,
  private val events: MutableList<RcPartEvent>,
) {
  fun onRoot() = test.onRoot()

  fun hasText(text: String) = test.onNodeWithText(text).assertExists()

  fun runOnIdle(action: () -> Unit) = test.runOnIdle(action)

  fun after(millis: Long) {
    test.waitForIdle()
    test.mainClock.advanceTimeBy(millis)
    test.waitForIdle()
  }

  /** What was told since the last time: a `+` for a part that was seen, a `-` for one that left. */
  fun take(): List<String> =
    events
      .map { (if (it is RcPartEvent.Seen) "+" else "-") + it.part.value }
      // What happens in one frame has no order of its own.
      .sorted()
      .also { events.clear() }

  /** How long each part that has left was shown for, in tenths of a second. */
  fun shown(): Map<String?, Long> =
    events.filterIsInstance<RcPartEvent.Left>().associate {
      it.part.value to (it.shown.inWholeMilliseconds + 50) / 100
    }

  fun told(vararg expected: String) = assertEquals(expected.toList(), take())
}

private val LocalEvents = staticCompositionLocalOf<MutableList<RcPartEvent>> { error("None") }
private val LocalTime = staticCompositionLocalOf<TimeSource> { error("None") }

@Composable
private fun Player(bytes: ByteArray, modifier: Modifier = Modifier.size(100.dp)) {
  val events = LocalEvents.current
  val visibility =
    rememberRcPartVisibility(remember { setOf("row") }, LocalTime.current) { events += it }
  RcComposePlayer(
    bytes,
    remember(visibility) { RcPlayerExtensions(visibility) },
    modifier.fillMaxWidth(),
  )
}

private fun playing(content: @Composable () -> Unit, check: Playing.() -> Unit) {
  val events = mutableListOf<RcPartEvent>()
  runSkikoComposeUiTest(Size(100f, 100f), Density(1f)) {
    mainClock.autoAdvance = false
    val time =
      object : AbstractLongTimeSource(DurationUnit.MILLISECONDS) {
        override fun read() = mainClock.currentTime
      }
    setContent {
      CompositionLocalProvider(LocalEvents provides events, LocalTime provides time) { content() }
    }
    mainClock.advanceTimeByFrame()
    Playing(this, events).check()
  }
}
