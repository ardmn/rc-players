package ee.schimke.composeai.rccreation.bridge

import androidx.compose.runtime.BroadcastFrameClock
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.Recomposer
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.ui.graphics.Color
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.common.RemoteDocumentWriter
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.capture.RemoteDocumentSession
import ee.schimke.composeai.rccreation.compose.layout.RemoteCanvas
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.modifier.LocalKeyedComponentIds
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.state.RemoteColor
import ee.schimke.composeai.rccreation.compose.state.RemotePaint
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rcplayer.editstream.RcCapturedChanges
import ee.schimke.composeai.rcplayer.editstream.RcChangeset
import ee.schimke.composeai.rcplayer.editstream.RcWireIndex
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout

/**
 * [RemoteDocumentSession.changedGroups]: after each render, the components Compose touched since
 * the last one, as it would recompose them — a row whose state changed, a column whose rows moved,
 * a canvas whose drawing read a state that changed — and none of the others.
 */
val RemoteDocumentSessionChangesTest by
  testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    test("a render reports only the components that changed") {
      val labels = List(4) { mutableStateOf("Row $it") }
      val order = mutableStateListOf(0, 1, 2, 3)
      val tint = mutableStateOf(Color.Red)
      val renders = ArrayList<Set<Long>>()
      withTimeout(30_000) {
        session { session, render ->
          session.setContent {
            CompositionLocalProvider(LocalKeyedComponentIds provides true) {
              RemoteColumn {
                for (row in order) key(row) { Row(labels[row]) }
                RemoteCanvas(modifier = RemoteModifier) {
                  drawRect(RemotePaint { color = RemoteColor(tint.value) })
                }
              }
            }
          }
          renders += render()
          // Nothing changed: nothing to report.
          renders += render()
          change { labels[2].value = "Changed" }
          renders += render()
          change { tint.value = Color.Blue }
          renders += render()
          change { order.add(0, order.removeAt(3)) }
          renders += render()
        }
      }
      val (first, idle, label, canvas, moved) = renders
      // The column, four rows and the canvas.
      assertEquals(6, first.size, "$first")
      assertEquals(emptySet(), idle)
      assertEquals(1, label.size, "$label")
      assertTrue(label.single() in first)
      assertEquals(1, canvas.size, "$canvas")
      assertTrue(canvas.single() !in label)
      // A move changes the column, not the rows it moved.
      assertEquals(1, moved.size, "$moved")
      assertTrue(moved.single() !in label + canvas)
    }

    /**
     * What the session saw change, as [RcCapturedChanges], is right for every kind of change a
     * keyed composition makes: the changeset that skips what it says did not change makes the next
     * version, and is the changeset comparing makes.
     */
    test("what the session saw change makes each next version") {
      val labels = List(4) { mutableStateOf("Row $it") }
      val order = mutableStateListOf(0, 1, 2, 3)
      val tint = mutableStateOf(Color.Red)
      val versions = ArrayList<Pair<ByteArray, RcCapturedChanges>>()
      withTimeout(30_000) {
        session { session, render ->
          session.setContent {
            CompositionLocalProvider(LocalKeyedComponentIds provides true) {
              RemoteColumn {
                for (row in order) key(row) { Row(labels[row]) }
                RemoteCanvas(modifier = RemoteModifier) {
                  drawRect(RemotePaint { color = RemoteColor(tint.value) })
                }
              }
            }
          }
          suspend fun version() {
            render()
            val captured = RcCapturedChanges(session.keyedComponentIds, session.changedComponentIds)
            versions += session.lastBytes to captured
          }
          version()
          change { labels[2].value = "Changed" }
          version()
          change { tint.value = Color.Blue }
          version()
          change { order.add(0, order.removeAt(3)) }
          version()
          change { labels[1].value = "Row 0" }
          version()
          change { order.removeAt(1) }
          version()
        }
      }
      // Each edit leaves some keyed components alone: the hints skip something.
      for ((_, captured) in versions.drop(1)) {
        assertTrue(captured.keyedComponents.any { it !in captured.changedComponents }, "$captured")
      }
      for (step in 1 until versions.size) {
        val a = RcWireIndex.of(versions[step - 1].first)
        val b = RcWireIndex.of(versions[step].first)
        val hinted = RcChangeset.derive(a, b, remap = true, versions[step].second)
        assertContentEquals(b.bytes, RcChangeset.apply(a.bytes, hinted), "step $step")
        assertContentEquals(RcChangeset.derive(a, b, remap = false), hinted, "step $step")
      }
    }
  }

@Composable
private fun Row(label: MutableState<String>) {
  RemoteText(label.value.rs)
}

private fun change(block: () -> Unit) {
  Snapshot.withMutableSnapshot(block)
}

/** Runs [block] with a live session, and a render that waits for the recomposer to settle. */
private suspend fun session(
  block: suspend (RemoteDocumentSession, suspend () -> Set<Long>) -> Unit,
) =
  withContext(Dispatchers.Default.limitedParallelism(1)) {
    val clock = BroadcastFrameClock()
    val recomposer = Recomposer(coroutineContext + clock)
    val runner = launch(clock) { recomposer.runRecomposeAndApplyChanges() }
    val display = RemoteCreationDisplayInfo(200, 200, 160)
    val session = RemoteDocumentSession(display, recomposer)
    var frame = 0L
    suspend fun render(): Set<Long> {
      // Changes reach the recomposer on the next frame; render once it has applied them.
      Snapshot.sendApplyNotifications()
      delay(5)
      while (recomposer.hasPendingWork) {
        clock.sendFrame(++frame)
        delay(5)
      }
      session.lastBytes = session.render(RemoteDocumentWriter(200, 200)).encodeToByteArray()
      return session.changedGroups
    }
    try {
      block(session) { render() }
    } finally {
      session.dispose()
      recomposer.cancel()
      runner.cancel()
    }
  }

/** The bytes of the last render [RemoteDocumentSessionChangesTest]'s helper made. */
private val lastBytesOf = java.util.WeakHashMap<RemoteDocumentSession, ByteArray>()

private var RemoteDocumentSession.lastBytes: ByteArray
  get() = lastBytesOf.getValue(this)
  set(value) {
    lastBytesOf[this] = value
  }
