@file:Suppress("RestrictedApi", "RestrictedApiAndroidX")
@file:OptIn(ExperimentalCoroutinesApi::class, DelicateCoroutinesApi::class)

package ee.schimke.composeai.rcwidget.wear.live

import android.content.Context
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.withFrameNanos
import androidx.glance.wear.core.WearWidgetParams
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.glance.wear.core.WidgetInstanceId
import ee.schimke.composeai.rccreation.compose.layout.RemoteComposable
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage
import ee.schimke.composeai.rcwidget.RcWearHost
import ee.schimke.composeai.rcplayer.edit.RcTargetProfiles
import ee.schimke.composeai.rcplayer.edit.validateFor
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcWireLimits
import java.io.File
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.test.AfterTest
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertTrue
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.DelicateCoroutinesApi
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.emitAll
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.take
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.launch
import kotlinx.coroutines.newSingleThreadContext
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.setMain
import kotlinx.coroutines.withTimeout
import org.junit.jupiter.api.extension.ExtendWith
import org.robolectric.junit.jupiter.RobolectricExtension
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

@ExtendWith(RobolectricExtension::class)
@Config(sdk = [35])
class RcLiveWearWidgetTest {
  private val context: Context = RuntimeEnvironment.getApplication()
  private val main = newSingleThreadContext("test-main")
  private lateinit var storeDir: File
  private lateinit var host: FakeHost

  private val params = paramsFor(7)

  private fun paramsFor(id: Int, small: Boolean = false) =
    RcWearHost.Default.let { if (small) it.small else it.large }.let { frame ->
      WearWidgetParams(
        WidgetInstanceId("widgets", id),
        frame.type.glanceType,
        frame.widthDp,
        frame.heightDp,
        frame.horizontalPaddingDp,
        frame.verticalPaddingDp,
        frame.cornerRadiusDp,
      )
    }

  /** Delivers as Glance Wear's push does: by asking the widget for its data again. */
  private inner class FakeHost : RcWearLiveHost {
    val delivered = CopyOnWriteArrayList<ByteArray>()
    lateinit var runtime: RcWearLiveRuntime
    /** The params the host asks with, as it would after a resize. */
    var hostParams: WearWidgetParams? = null

    /** Runs inside each delivery, before the widget is asked for its data. */
    var duringDelivery: suspend () -> Unit = {}

    override suspend fun activeInstances(context: Context, widget: RcLiveWearWidget) =
      listOf(params.instanceId)

    override suspend fun deliver(
      context: Context,
      widget: RcLiveWearWidget,
      instanceId: WidgetInstanceId,
    ) {
      duringDelivery()
      delivered += assertNotNull(runtime.answer(widget, hostParams ?: params)).rcDocument
    }
  }

  private val runtimes = mutableListOf<RcWearLiveRuntime>()

  private fun newRuntime(): RcWearLiveRuntime =
    RcWearLiveRuntime(context, host, RcWearLiveStore(storeDir)).also {
      runtimes += it
      host.runtime = it
      RcWearLive.install(it)
    }

  @BeforeTest
  fun setUp() {
    Dispatchers.setMain(main)
    storeDir = File(context.cacheDir, "rc-wear-live-test-${System.nanoTime()}")
    host = FakeHost()
  }

  @AfterTest
  fun tearDown() {
    // Sessions dispose on the test's main dispatcher: let them finish before it is reset.
    runBlocking { runtimes.forEach { it.close().join() } }
    RcWearLive.install(null)
    Dispatchers.resetMain()
    main.close()
    storeDir.deleteRecursively()
  }

  private fun ByteArray.shows(text: String): Boolean =
    String(this, Charsets.ISO_8859_1).contains(text)

  private class TextWidget(
    policy: RcLivePolicy,
    private val text: @Composable () -> String,
  ) : RcLiveWearWidget(policy) {
    @Composable
    @RemoteComposable
    override fun Content(params: WearWidgetParams) {
      RemoteText(text().rs)
    }
  }

  @Test
  fun theFirstFrameWaitsForAShortLoad() = runBlocking {
    val runtime = newRuntime()
    val widget =
      TextWidget(RcLivePolicy(firstFrameBudget = 2.seconds)) {
        val value by produceWidgetState("loading") {
          delay(50)
          value = "loaded"
        }
        value
      }
    val raw = assertNotNull(runtime.answer(widget, params))
    assertTrue(raw.rcDocument.shows("loaded"))
  }

  @Test
  fun aSlowLoadIsAnsweredAtOnceAndPushedWhenItLands() = runBlocking {
    val runtime = newRuntime()
    val widget =
      TextWidget(RcLivePolicy(firstFrameBudget = 50.milliseconds, requestWindow = 5.seconds)) {
        val value by produceWidgetState("loading") {
          delay(400)
          value = "loaded"
        }
        value
      }
    val first = assertNotNull(runtime.answer(widget, params))
    assertTrue(first.rcDocument.shows("loading"))
    withTimeout(5.seconds) { while (host.delivered.isEmpty()) delay(20) }
    assertEquals(1, host.delivered.size)
    assertTrue(host.delivered.single().shows("loaded"))
  }

  @Test
  fun concurrentUpdatesCoalesceIntoOnePush() = runBlocking {
    val runtime = newRuntime()
    val source = MutableStateFlow("a")
    val widget =
      TextWidget(RcLivePolicy(minPushInterval = 0.milliseconds)) {
        val value by source.collectAsWidgetState("?")
        value
      }
    assertTrue(assertNotNull(runtime.answer(widget, params)).rcDocument.shows("a"))
    val updates = RcWearWidgetUpdates(context)
    source.value = "b"
    val outcomes = (1..5).map { async(Dispatchers.Default) { updates.update(widget) } }.awaitAll()
    assertEquals(1, host.delivered.size, "one push for five concurrent updates")
    assertTrue(host.delivered.single().shows("b"))
    assertTrue(outcomes.all { it[params.instanceId] in setOf(RcWearUpdateOutcome.PUSHED, RcWearUpdateOutcome.UNCHANGED) })
  }

  @Test
  fun anUnchangedDocumentIsNotPushed() = runBlocking {
    val runtime = newRuntime()
    val widget = TextWidget(RcLivePolicy()) { "same" }
    runtime.answer(widget, params)
    val outcome = RcWearWidgetUpdates(context).update(widget, params.instanceId)
    assertEquals(RcWearUpdateOutcome.UNCHANGED, outcome[params.instanceId])
    assertEquals(0, host.delivered.size)
  }

  @Test
  fun aParkedSessionStopsCollecting() = runBlocking {
    val runtime = newRuntime()
    val source = MutableStateFlow("a")
    val widget =
      TextWidget(RcLivePolicy(requestWindow = 200.milliseconds)) {
        val value by source.collectAsWidgetState("?")
        value
      }
    runtime.answer(widget, params)
    assertEquals(1, source.subscriptionCount.value, "collecting while warm")
    withTimeout(5.seconds) { source.subscriptionCount.first { it == 0 } }
    assertTrue(!runtime.isWarm(params.instanceId), "parked after the request window")
    // A change while parked is picked up at the next wake.
    source.value = "b"
    val outcome = RcWearWidgetUpdates(context).update(widget, params.instanceId)
    assertEquals(RcWearUpdateOutcome.PUSHED, outcome[params.instanceId])
    assertTrue(host.delivered.last().shows("b"))
    assertTrue(!runtime.isWarm(params.instanceId), "parked again once the update is delivered")
  }

  @Test
  fun aRestartedProcessAnswersFromTheSavedDocument() = runBlocking {
    val first = newRuntime()
    first.answer(TextWidget(RcLivePolicy()) { "saved" }, params)
    // A new process: a fresh runtime over the same files, and content that takes a while.
    val second = newRuntime()
    val slow =
      TextWidget(RcLivePolicy(firstFrameBudget = 5.seconds, requestWindow = 5.seconds)) {
        val value by produceWidgetState("loading") {
          delay(300)
          value = "fresh"
        }
        value
      }
    val started = System.nanoTime()
    val raw = assertNotNull(second.answer(slow, params))
    assertTrue(raw.rcDocument.shows("saved"), "answered from disk")
    assertTrue((System.nanoTime() - started) / 1_000_000 < 300, "without waiting for the load")
    withTimeout(5.seconds) { while (host.delivered.isEmpty()) delay(20) }
    assertTrue(host.delivered.last().shows("fresh"), "revalidated and pushed")
  }

  @Test
  fun contentThatNeverGoesIdleIsStillRendered() = runBlocking {
    val runtime = newRuntime()
    var frames = 0
    val widget =
      TextWidget(RcLivePolicy(frameBudget = 10, firstFrameBudget = 5.seconds)) {
        LaunchedEffect(Unit) { while (true) withFrameNanos { frames++ } }
        "spinning"
      }
    val raw = withTimeout(5.seconds) { assertNotNull(runtime.answer(widget, params)) }
    assertTrue(raw.rcDocument.shows("spinning"))
    assertTrue(frames <= 10, "ran $frames frames")
  }

  @Test
  fun aFollowerGetsTheDocumentThenChangesets() = runBlocking {
    val runtime = newRuntime()
    val source = MutableStateFlow("one")
    val widget =
      TextWidget(RcLivePolicy()) {
        val value by source.collectAsWidgetState("?")
        value
      }
    runtime.answer(widget, params)
    val messages = async {
      RcWearWidgetUpdates(context).follow(widget, params.instanceId).take(3).toList()
    }
    delay(300)
    source.value = "two"
    val received = withTimeout(5.seconds) { messages.await() }
    assertTrue(received[0] is RcStreamMessage.Start)
    assertTrue(received[1] is RcStreamMessage.Document)
    assertTrue(received[2] is RcStreamMessage.Changeset, "then ${received[2]}")
  }

  @Test
  fun theDocumentPlaysAsAWearWidget() = runBlocking {
    // The live path ends in rc-widget-wear's own instantiate, so a live widget plays wherever a
    // template does.
    val runtime = newRuntime()
    val raw = assertNotNull(runtime.answer(TextWidget(RcLivePolicy()) { "Kitchen" }, params))
    val document = RcDocumentCodec.decode(raw.rcDocument, RcWireLimits())
    assertEquals(emptyList(), document.validateFor(RcTargetProfiles.WEAR_WIDGETS))
  }

  /** A `DataStore`'s `data`: each subscription reads the file first, then follows changes. */
  private fun storeLike(backing: MutableStateFlow<String>) = flow {
    delay(READ_MS)
    emitAll(backing)
  }

  private suspend fun awaitParked(runtime: RcWearLiveRuntime) =
    withTimeout(5.seconds) { while (!runtime.isParked(params.instanceId)) delay(20) }

  @Test
  fun aWakeWaitsForTheSubscriptionsFirstValue() = runBlocking {
    val runtime = newRuntime()
    val backing = MutableStateFlow("a")
    val widget =
      TextWidget(RcLivePolicy(firstFrameBudget = 2.seconds, requestWindow = 200.milliseconds)) {
        val data = remember { storeLike(backing) }
        val value by data.collectAsWidgetState("?")
        value
      }
    assertTrue(assertNotNull(runtime.answer(widget, params)).rcDocument.shows("a"))
    awaitParked(runtime)
    // Written while parked: the collector is stopped, so only a fresh subscription sees it.
    val outcome =
      RcWearWidgetUpdates(context).update(widget, params.instanceId) { backing.value = "b" }
    assertEquals(RcWearUpdateOutcome.PUSHED, outcome[params.instanceId])
    assertTrue(host.delivered.last().shows("b"))
  }

  @Test
  fun onlyTheFirstValueAfterAWakeIsWaitedFor() = runBlocking {
    val runtime = newRuntime()
    val backing = MutableStateFlow("a")
    val ticking = flow {
      emit(backing.value)
      var n = 0
      while (true) {
        delay(300)
        emit("tick${n++}")
      }
    }
    val widget =
      TextWidget(
        RcLivePolicy(
          requestWindow = 100.milliseconds,
          updateSettleBudget = 10.seconds,
          minPushInterval = 0.milliseconds,
        )
      ) {
        val value by ticking.collectAsWidgetState("?")
        value
      }
    runtime.answer(widget, params)
    awaitParked(runtime)
    backing.value = "b"
    val started = System.nanoTime()
    val outcome = RcWearWidgetUpdates(context).update(widget, params.instanceId)
    val tookMs = (System.nanoTime() - started) / 1_000_000
    assertEquals(RcWearUpdateOutcome.PUSHED, outcome[params.instanceId])
    assertTrue(host.delivered.last().shows("b"), "the first value after the wake")
    assertTrue(tookMs < 1_000, "did not wait for later values: took $tookMs ms")
  }

  @Test
  fun aHostRequestOnWakeAnswersAtOnceThenPushesTheFreshValue() = runBlocking {
    val runtime = newRuntime()
    val backing = MutableStateFlow("a")
    val widget =
      TextWidget(RcLivePolicy(firstFrameBudget = 5.seconds, requestWindow = 3.seconds)) {
        val data = remember { storeLike(backing) }
        val value by data.collectAsWidgetState("?")
        value
      }
    runtime.answer(widget, params)
    awaitParked(runtime)
    backing.value = "c"
    val started = System.nanoTime()
    val raw = assertNotNull(runtime.answer(widget, params))
    assertTrue((System.nanoTime() - started) / 1_000_000 < READ_MS / 2, "answered without waiting")
    assertTrue(raw.rcDocument.shows("a"), "the last render")
    withTimeout(5.seconds) { while (host.delivered.isEmpty()) delay(20) }
    assertTrue(host.delivered.last().shows("c"), "then the fresh value")
  }

  @Test
  fun aPlainLifecycleCollectorIsPushedWhenItCatchesUpOnWake() = runBlocking {
    val runtime = newRuntime()
    val backing = MutableStateFlow("a")
    val widget =
      TextWidget(RcLivePolicy(requestWindow = 3.seconds)) {
        // Holds nothing: the answer can't wait for it, so its catch-up value is pushed.
        val data = remember { storeLike(backing) }
        val value by data.collectAsStateWithLifecycle("?")
        value
      }
    runtime.answer(widget, params)
    withTimeout(5.seconds) { while (host.delivered.none { it.shows("a") }) delay(20) }
    awaitParked(runtime)
    host.delivered.clear()
    backing.value = "c"
    assertTrue(assertNotNull(runtime.answer(widget, params)).rcDocument.shows("a"))
    withTimeout(5.seconds) { while (host.delivered.isEmpty()) delay(20) }
    assertTrue(host.delivered.last().shows("c"))
  }

  @Test
  fun aNewSessionIsNotEvictedToMakeRoomForItself(): Unit = runBlocking {
    val runtime = newRuntime()
    val widget = TextWidget(RcLivePolicy(maxSessions = 1, requestWindow = 5.seconds)) { "x" }
    val other = paramsFor(8)
    assertNotNull(runtime.answer(widget, params))
    assertNotNull(runtime.answer(widget, other))
  }

  @Test
  fun aFollowerThatLeavesWhileLoadingDoesNotKeepTheSessionWarm() = runBlocking {
    val runtime = newRuntime()
    val backing = MutableStateFlow("a")
    val widget =
      TextWidget(RcLivePolicy(firstFrameBudget = 5.seconds, requestWindow = 200.milliseconds)) {
        val data = remember { storeLike(backing) }
        val value by data.collectAsWidgetState("?")
        value
      }
    runtime.answer(widget, params)
    awaitParked(runtime)
    // Start arrives at once; taking only it cancels the follower while the wake's load is held.
    val first =
      withTimeout(5.seconds) {
        RcWearWidgetUpdates(context).follow(widget, params.instanceId).take(1).toList()
      }
    assertTrue(first.single() is RcStreamMessage.Start)
    awaitParked(runtime)
  }

  @Test
  fun aChangedDocumentWithAnEqualHashIsStillPushed() = runBlocking {
    // "Aa" and "BB" have the same String/byte polynomial hash, so the templates' hashes collide.
    assertEquals("Aa".toByteArray().contentHashCode(), "BB".toByteArray().contentHashCode())
    val runtime = newRuntime()
    val source = MutableStateFlow("Aa")
    val widget =
      TextWidget(RcLivePolicy(minPushInterval = 0.milliseconds)) {
        val value by source.collectAsWidgetState("?")
        value
      }
    runtime.answer(widget, params)
    val outcome =
      RcWearWidgetUpdates(context).update(widget, params.instanceId) { source.value = "BB" }
    assertEquals(RcWearUpdateOutcome.PUSHED, outcome[params.instanceId])
    assertTrue(host.delivered.last().shows("BB"))
  }

  /**
   * A change applied while the session is still warm from a host request is pushed by that
   * window's revalidation, which can run before the update's own pass starts. The update still
   * reports it pushed: the host got the change it made.
   */
  @Test
  fun aChangePushedByTheRequestWindowBeforeTheUpdatesPassCountsAsPushed() = runBlocking {
    val runtime = newRuntime()
    val source = MutableStateFlow("one")
    val widget =
      TextWidget(RcLivePolicy(minPushInterval = 0.milliseconds)) {
        val value by source.collectAsWidgetState("?")
        value
      }
    runtime.answer(widget, params)
    val outcome =
      RcWearWidgetUpdates(context).update(widget, params.instanceId) {
        source.value = "two"
        // The order a slow caller gets: the window's push lands before the update's pass.
        withTimeout(5.seconds) { while (host.delivered.none { it.shows("two") }) delay(20) }
      }
    assertEquals(RcWearUpdateOutcome.PUSHED, outcome[params.instanceId])
    assertTrue(host.delivered.last().shows("two"))
  }

  @Test
  fun sessionsPastTheCapAreReclaimedOnceTheyPark() = runBlocking {
    val runtime = newRuntime()
    val widget = TextWidget(RcLivePolicy(maxSessions = 1, requestWindow = 200.milliseconds)) { "x" }
    runtime.answer(widget, params)
    runtime.answer(widget, paramsFor(8))
    assertEquals(2, runtime.retainedSessions(), "over the cap while both are warm")
    withTimeout(5.seconds) { while (runtime.retainedSessions() > 1) delay(20) }
  }

  @Test
  fun aChangeInTheRequestWindowIsPushedWhileFollowed() = runBlocking {
    val runtime = newRuntime()
    val source = MutableStateFlow("one")
    val widget =
      TextWidget(RcLivePolicy(requestWindow = 5.seconds, minPushInterval = 0.milliseconds)) {
        val value by source.collectAsWidgetState("?")
        value
      }
    runtime.answer(widget, params)
    val follower = async { RcWearWidgetUpdates(context).follow(widget, params.instanceId).toList() }
    delay(300)
    assertTrue(assertNotNull(runtime.answer(widget, params)).rcDocument.shows("one"))
    source.value = "two"
    withTimeout(5.seconds) { while (host.delivered.none { it.shows("two") }) delay(20) }
    follower.cancel()
  }

  @Test
  fun aChangeWhileAPushIsInFlightIsPushedAfterIt() = runBlocking {
    val runtime = newRuntime()
    val source = MutableStateFlow("one")
    val widget =
      TextWidget(RcLivePolicy(requestWindow = 5.seconds, minPushInterval = 0.milliseconds)) {
        val value by source.collectAsWidgetState("?")
        value
      }
    runtime.answer(widget, params)
    host.duringDelivery = {
      host.duringDelivery = {}
      // After the pass read "two", before the host has it.
      source.value = "three"
      delay(200)
    }
    source.value = "two"
    withTimeout(5.seconds) { while (host.delivered.none { it.shows("three") }) delay(20) }
  }

  @Test
  fun removingTheLastWarmWidgetReleasesTheWriteObserver() = runBlocking {
    val runtime = newRuntime()
    val widget = TextWidget(RcLivePolicy(requestWindow = 5.seconds)) { "x" }
    runtime.answer(widget, params)
    assertTrue(runtime.observesWrites())
    runtime.forget(params.instanceId)
    assertTrue(!runtime.observesWrites())
  }

  @Test
  fun overlappingRequestsWithOtherParamsDoNotDisposeASessionMidStart() = runBlocking {
    val runtime = newRuntime()
    val widget = TextWidget(RcLivePolicy()) { "x" }
    // A resize: the same instance asked for at two sizes at once.
    val answers =
      listOf(params, paramsFor(7, small = true), params, paramsFor(7, small = true))
        .map { p -> async(Dispatchers.Default) { runtime.answer(widget, p) } }
        .awaitAll()
    answers.forEach { assertNotNull(it) }
  }

  @Test
  fun overlappingRequestsForOtherInstancesAtTheCapAllGetAnswers() = runBlocking {
    val runtime = newRuntime()
    val widget = TextWidget(RcLivePolicy(maxSessions = 1)) { "x" }
    val answers =
      (7..10)
        .map { id -> async(Dispatchers.Default) { runtime.answer(widget, paramsFor(id)) } }
        .awaitAll()
    answers.forEach { assertNotNull(it) }
  }

  @Test
  fun contentThatTurnsUnplayableWhileHeldBackIsNotPushed() = runBlocking {
    val runtime = newRuntime()
    val source = MutableStateFlow("one")
    val widget =
      TextWidget(RcLivePolicy(minPushInterval = 1.seconds, requestWindow = 200.milliseconds)) {
        val value by source.collectAsWidgetState("?")
        value
      }
    runtime.answer(widget, params)
    val updates = RcWearWidgetUpdates(context)
    assertEquals(
      RcWearUpdateOutcome.PUSHED,
      updates.update(widget, params.instanceId) { source.value = "two" }[params.instanceId],
    )
    val pushes = host.delivered.size
    val held = async { updates.update(widget, params.instanceId) { source.value = "three" } }
    delay(300)
    // While the pass waits out minPushInterval: past what a widget document may carry.
    source.value = UNPLAYABLE_TEXT
    assertEquals(RcWearUpdateOutcome.UNPLAYABLE, held.await()[params.instanceId])
    assertEquals(pushes, host.delivered.size, "the host keeps the document it has")
  }

  @Test
  fun aRequestCancelledWhileItsSessionStartsLeavesNothingHalfBuilt() = runBlocking {
    val runtime = newRuntime()
    val widget = TextWidget(RcLivePolicy()) { "started" }
    // Hold the main thread, so the session's start suspends on its lifecycle hop, and cancel the
    // request there.
    val mainHeld = CompletableDeferred<Unit>()
    val release = CompletableDeferred<Unit>()
    launch(main) {
      mainHeld.complete(Unit)
      runBlocking { release.await() }
    }
    mainHeld.await()
    val request = launch(Dispatchers.Default) { runtime.answer(widget, params) }
    delay(300)
    request.cancel()
    release.complete(Unit)
    request.join()
    assertTrue(assertNotNull(runtime.answer(widget, params)).rcDocument.shows("started"))
  }

  @Test
  fun aResizeCancelledWhileTheOldSessionIsDisposedStillDisposesIt(): Unit = runBlocking {
    val runtime = newRuntime()
    val source = MutableStateFlow("a")
    val widget =
      TextWidget(RcLivePolicy(requestWindow = 200.milliseconds)) {
        val value by source.collectAsWidgetState("?")
        value
      }
    runtime.answer(widget, params)
    assertEquals(1, source.subscriptionCount.value)
    // Hold the main thread so the old session's disposal suspends on its lifecycle hop, and
    // cancel the resize request there.
    val mainHeld = CompletableDeferred<Unit>()
    val release = CompletableDeferred<Unit>()
    launch(main) {
      mainHeld.complete(Unit)
      runBlocking { release.await() }
    }
    mainHeld.await()
    val resize =
      launch(Dispatchers.Default) { runtime.answer(widget, paramsFor(7, small = true)) }
    delay(300)
    resize.cancel()
    release.complete(Unit)
    resize.join()
    // The old composition is gone, and with it its collector.
    withTimeout(5.seconds) { source.subscriptionCount.first { it == 0 } }
  }

  @Test
  fun anUpdateOverlappingAResizeIsNotFailed(): Unit = runBlocking {
    val runtime = newRuntime()
    val backing = MutableStateFlow("a")
    val widget =
      TextWidget(RcLivePolicy(requestWindow = 200.milliseconds)) {
        val data = remember { storeLike(backing) }
        val value by data.collectAsWidgetState("?")
        value
      }
    runtime.answer(widget, params)
    awaitParked(runtime)
    // The update wakes the session and settles it, waiting on the store's read...
    val update =
      async(Dispatchers.Default) {
        RcWearWidgetUpdates(context).update(widget, params.instanceId) { backing.value = "b" }
      }
    delay(200)
    // ...while the host resizes the widget, replacing that session. The main thread is held so the
    // replacement stays mid-way (old session detached, new one not started) until the update has
    // finished settling.
    val mainHeld = CompletableDeferred<Unit>()
    val release = CompletableDeferred<Unit>()
    launch(main) {
      mainHeld.complete(Unit)
      runBlocking { release.await() }
    }
    mainHeld.await()
    host.hostParams = paramsFor(7, small = true)
    val resize = async(Dispatchers.Default) { runtime.answer(widget, paramsFor(7, small = true)) }
    delay(2_500)
    release.complete(Unit)
    assertNotNull(resize.await())
    val outcome = update.await()[params.instanceId]
    assertTrue(outcome != RcWearUpdateOutcome.FAILED, "update outcome $outcome")
    // The first request's session and the resize's; the update's retry reuses the resized one
    // rather than starting another at the old size.
    assertEquals(2, runtime.sessionsStarted)
  }

  @Test
  fun removingAWidgetWhileItsSessionStartsLeavesNothingBehind(): Unit = runBlocking {
    val runtime = newRuntime()
    val source = MutableStateFlow("a")
    val widget =
      TextWidget(RcLivePolicy()) {
        val value by source.collectAsWidgetState("?")
        value
      }
    // Hold the main thread so the request's session start suspends on its lifecycle hop, and
    // remove the widget meanwhile.
    val mainHeld = CompletableDeferred<Unit>()
    val release = CompletableDeferred<Unit>()
    launch(main) {
      mainHeld.complete(Unit)
      runBlocking { release.await() }
    }
    mainHeld.await()
    val request = async(Dispatchers.Default) { runtime.answer(widget, params) }
    delay(300)
    val removal = launch(Dispatchers.Default) { runtime.forget(params.instanceId) }
    delay(300)
    release.complete(Unit)
    request.await()
    removal.join()
    withTimeout(5.seconds) { source.subscriptionCount.first { it == 0 } }
    assertTrue(storeDir.walk().none { it.isFile }, "saved files: ${storeDir.walk().toList()}")
  }

  @Test
  fun aRequestCancelledWhileWakingStillParks(): Unit = runBlocking {
    val runtime = newRuntime()
    val source = MutableStateFlow("a")
    val widget =
      TextWidget(RcLivePolicy(requestWindow = 200.milliseconds)) {
        val value by source.collectAsWidgetState("?")
        value
      }
    runtime.answer(widget, params)
    awaitParked(runtime)
    // Hold the main thread so the wake suspends on its lifecycle hop, and cancel the request there.
    val mainHeld = CompletableDeferred<Unit>()
    val release = CompletableDeferred<Unit>()
    launch(main) {
      mainHeld.complete(Unit)
      runBlocking { release.await() }
    }
    mainHeld.await()
    val request = launch(Dispatchers.Default) { runtime.answer(widget, params) }
    delay(300)
    request.cancel()
    release.complete(Unit)
    request.join()
    awaitParked(runtime)
    withTimeout(5.seconds) { source.subscriptionCount.first { it == 0 } }
  }

  private companion object {
    /** How long a store-like flow's read takes: long enough that "without waiting" is clear on CI. */
    const val READ_MS = 1_000L

    val UNPLAYABLE_TEXT = "x".repeat(2_000_000)
  }
}
