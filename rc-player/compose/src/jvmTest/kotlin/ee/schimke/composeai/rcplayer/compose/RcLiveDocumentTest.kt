@file:OptIn(ExperimentalRcPlayerApi::class)

package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.runtime.snapshots.SnapshotStateObserver
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Canvas
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.Paint
import androidx.compose.ui.unit.Density
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.edit.RcEditStreamScenarios
import ee.schimke.composeai.rcplayer.editstream.RcChangeset
import ee.schimke.composeai.rcplayer.editstream.RcIdRemap
import ee.schimke.composeai.rcplayer.editstream.RcSlotTable
import ee.schimke.composeai.rcplayer.editstream.RcWireIndex
import ee.schimke.composeai.rcplayer.protocol.RcBitmapData
import ee.schimke.composeai.rcplayer.protocol.RcColumnLayout
import ee.schimke.composeai.rcplayer.protocol.RcCustomLayout
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextLayout
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import java.io.File
import java.util.concurrent.atomic.AtomicInteger
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlin.time.Duration.Companion.minutes
import org.jetbrains.skia.Image

/**
 * [RcLiveDocument] on the stream sequences `rc-player-edit` measures changesets on: each version a
 * changeset makes is the document a full reload decodes, draws the same pixels, and costs less to
 * get to the screen. The measurements docs/design/RC_CHANGESETS.md quotes are printed and written
 * to `build/reports/edit-stream/cmp.md`.
 */
val RcLiveDocumentTest by testSuite {
  testFixture {
    object {
      fun table(): String {
        return buildString {
          appendLine(
            "| scenario | reload: decode+prepare µs | live: replay+prepare µs | ops reused | " +
              "reload frame µs | live frame µs |",
          )
          appendLine("|---|---:|---:|---:|---:|---:|")
          for ((name, frames) in scenarios) {
            val changesets = changesetsOf(frames)
            val pairs = frames.size - 1
            val reloadPrepare =
              time {
                for (k in 1..pairs) RcPreparedDocument(RcDocumentCodec.decode(frames[k]))
              } / pairs
            val livePrepare =
              time {
                val table = RcSlotTable.of(frames[0])
                var prepared = RcPreparedDocument(table.index().document())
                for (k in 1..pairs) {
                  table.apply(changesets[k])
                  val index = table.index()
                  prepared = RcPreparedDocument(index.document(), prepared)
                }
              } / pairs
            // How many of each version's operations are the previous version's decoded instances.
            var reused = 0L
            var total = 0L
            val table = RcSlotTable.of(frames[0])
            var index = table.index()
            for (k in 1..pairs) {
              val before =
                java.util.Collections.newSetFromMap(java.util.IdentityHashMap<Any, Boolean>())
              before.addAll(index.document().operations)
              table.apply(changesets[k])
              index = table.index()
              reused += index.document().operations.count { it in before }
              total += index.document().operations.size
            }
            val reloadFrame = frameTime(frames)
            val liveFrame = liveFrameTime(frames, changesets)
            appendLine(
              "| $name | ${"%.0f".format(reloadPrepare)} | ${"%.0f".format(livePrepare)} | " +
                "${100 * reused / total}% | ${"%.0f".format(reloadFrame)} | " +
                "${"%.0f".format(liveFrame)} |",
            )
          }
        }
      }

      fun liveFrameTime(frames: List<ByteArray>, changesets: List<ByteArray>): Double {
        val scene = scene {
          // A new live document each run, created outside the timed part.
          RcComposePlayer(currentLive)
        }
        try {
          var t = 0L
          return median(
            before = {
              currentLive = RcLiveDocument(frames[0])
              scene.render(++t * FRAME_NANOS).close()
            },
          ) {
            for (k in 1 until frames.size) {
              currentLive.applyChangeset(changesets[k])
              scene.render(++t * FRAME_NANOS).close()
            }
          } / (frames.size - 1)
        } finally {
          scene.close()
        }
      }

      var currentLive by mutableStateOf(RcLiveDocument(scenarios.values.first()[0]))
    }
  } asContextForEach
    {
      for ((name, frames) in scenarios) {
        test("each version is the document a full reload decodes: $name") {
          val changesets = changesetsOf(frames)
          val live = RcLiveDocument(frames[0])
          for (k in 1 until frames.size) {
            live.applyChangeset(changesets[k])
            assertContentEquals(frames[k], live.bytes, "$name/$k")
            assertEquals(RcDocumentCodec.decode(frames[k]), live.prepared.document, "$name/$k")
          }
        }
      }

      for (name in listOf("toggle", "scroll", "insert-row", "mixed", "unrelated")) {
        test("a live document draws what a full reload draws: $name") {
          val frames = scenarios.getValue(name)
          val changesets = changesetsOf(frames)
          val live = RcLiveDocument(frames[0])
          var bytes by mutableStateOf(frames[0])
          val reload = scene { RcComposePlayer(bytes) }
          val incremental = scene { RcComposePlayer(live) }
          try {
            for (k in 1 until 12) {
              bytes = frames[k]
              live.applyChangeset(changesets[k])
              val expected = reload.render(k * FRAME_NANOS).pixels()
              val actual = incremental.render(k * FRAME_NANOS).pixels()
              assertContentEquals(expected, actual, "$name/$k: pixels differ")
            }
          } finally {
            reload.close()
            incremental.close()
          }
        }
      }

      test("an edit to a shadowed declaration matches a fresh load") {
        val doc = RcDocumentCodec.decode(column("visible"))
        val first = doc.operations.filterIsInstance<RcTextData>().first()
        fun withEarlier(value: String) =
          RcDocumentCodec.encode(
            doc.copy(operations = listOf(first.copy(text = value)) + doc.operations),
          )
        val original = withEarlier("old")
        val edited = withEarlier("new")
        val live = RcLiveDocument(original)
        val incremental = scene { RcComposePlayer(live) }
        val reload = scene { RcComposePlayer(edited) }
        try {
          incremental.render(0)
          live.applyChangeset(RcChangeset.derive(original, edited))
          Snapshot.sendApplyNotifications()
          assertContentEquals(
            reload.render(FRAME_NANOS).pixels(),
            incremental.render(FRAME_NANOS).pixels(),
          )
        } finally {
          incremental.close()
          reload.close()
        }
      }

      test("bytes and hash invalidate snapshot readers together") {
        val before = column("original")
        val next = column("changed")
        val live = RcLiveDocument(before)
        val observer = SnapshotStateObserver { it() }
        val invalidated = mutableSetOf<String>()
        observer.start()
        try {
          observer.observeReads("bytes", { invalidated.add(it) }) { live.bytes }
          observer.observeReads("hash", { invalidated.add(it) }) { live.contentHash }
          live.applyChangeset(RcChangeset.derive(before, next))
          Snapshot.sendApplyNotifications()
          assertEquals(setOf("bytes", "hash"), invalidated)
          assertContentEquals(next, live.bytes)
          assertEquals(RcWireIndex.of(next).contentHash, live.contentHash)
          assertEquals(RcDocumentCodec.decode(next), live.prepared.document)
        } finally {
          observer.stop()
        }
      }

      test("a version that changes only values recomposes only what reads them") {
        val frames = List(4) { column("one $it") }
        val changesets = changesetsOf(frames)
        val live = RcLiveDocument(frames[0])
        var bytes by mutableStateOf(frames[0])
        val reload = scene { RcComposePlayer(bytes) }
        val incremental = scene { RcComposePlayer(live) }
        try {
          reload.render(0)
          incremental.render(0)
          var shown = reload.render(0).pixels()
          for (k in 1 until frames.size) {
            val (reloaded, updated) =
              countingCompositions(RENDER_LAYOUT_NODE) { count ->
                bytes = frames[k]
                Snapshot.sendApplyNotifications()
                var before = count()
                reload.render(k * FRAME_NANOS)
                val reloaded = count() - before
                live.applyChangeset(changesets[k])
                Snapshot.sendApplyNotifications()
                before = count()
                incremental.render(k * FRAME_NANOS)
                reloaded to count() - before
              }
            // Only the first text changed: the version is taken in place.
            assertTrue(live.values != null, "$k: not taken as values only")
            assertTrue(reloaded >= 5, "$k: a reload composes every text, not $reloaded nodes")
            assertTrue(updated <= 2, "$k: values only recomposed $updated of $reloaded nodes")
            val expected = reload.render((k + 1) * FRAME_NANOS).pixels()
            assertContentEquals(expected, incremental.render((k + 1) * FRAME_NANOS).pixels(), "$k")
            // The text did change on screen, so equal pixels mean the new value was drawn.
            assertTrue(!expected.contentEquals(shown), "$k: the version drew what the last did")
            shown = expected
          }
        } finally {
          reload.close()
          incremental.close()
        }
      }

      test("a component an edit renumbers keeps what it remembered") {
        // v1: a text (100) and a custom component (101). v2 inserts a text at 101 and the edits
        // move
        // the custom component to 102: it keeps its key, and so what it remembered.
        val remembered = ArrayList<Any>()
        val registry =
          RcCustomComponentRegistry(
            "probe" to
              { _, modifier ->
                val probe = androidx.compose.runtime.remember { Any() }
                androidx.compose.runtime.SideEffect { remembered += probe }
                androidx.compose.foundation.layout.Box(
                  modifier.then(
                    androidx.compose.ui.Modifier.size(androidx.compose.ui.unit.Dp(10f)),
                  ),
                )
              },
          )
        val v1 = probeColumn(listOf(100 to "one"), probeId = 101)
        val v2 = probeColumn(listOf(100 to "one", 101 to "inserted"), probeId = 102)
        val live = RcLiveDocument(v1)
        val scene = scene { RcComposePlayer(live, customComponents = registry) }
        try {
          scene.render(0)
          scene.render(FRAME_NANOS)
          val first = remembered.last()
          live.show(RcWireIndex.of(v2), RcIdRemap.of(intArrayOf(101), intArrayOf(102)))
          Snapshot.sendApplyNotifications()
          scene.render(2 * FRAME_NANOS)
          scene.render(3 * FRAME_NANOS)
          assertTrue(live.prepared.layout != null)
          assertTrue(remembered.last() === first, "the renumbered component was composed afresh")
        } finally {
          scene.close()
        }
      }

      /**
       * The keys a version transition pairs components by follow the inherited stable keys, not the
       * wire ids: after an insert renumbers the custom component from 101 to 102, it pairs with its
       * old self, and the text that took 101 pairs with nothing.
       */
      test("version transition keys follow a renumbered component") {
        val v1 = probeColumn(listOf(100 to "one"), probeId = 101)
        val v2 = probeColumn(listOf(100 to "one", 101 to "inserted"), probeId = 102)
        val live = RcLiveDocument(v1)
        val before = versionKeys(live.prepared)
        live.show(RcWireIndex.of(v2), RcIdRemap.of(intArrayOf(101), intArrayOf(102)))
        val after = versionKeys(live.prepared)
        assertEquals(before[101], after[102], "the renumbered component lost its pairing")
        assertTrue(after[101] != null && after[101] !in before.values, "the inserted text paired")
        assertEquals(before[100], after[100])
      }

      /**
       * Two live documents that have each taken a changeset both have versions that continue
       * something, but not each other: none of their transition keys match, whatever ids they
       * share.
       */
      test("version transition keys of another document never match") {
        val v1 = probeColumn(listOf(100 to "one"), probeId = 101)
        val v2 = probeColumn(listOf(100 to "one", 101 to "inserted"), probeId = 102)
        val a = RcLiveDocument(v1)
        val b = RcLiveDocument(v1)
        a.show(RcWireIndex.of(v2), RcIdRemap.Identity)
        b.show(RcWireIndex.of(v2), RcIdRemap.Identity)
        assertTrue(a.prepared.continues != null && b.prepared.continues != null)
        val keysA = versionKeys(a.prepared).values.toSet()
        val keysB = versionKeys(b.prepared).values.toSet()
        assertTrue(keysA.isNotEmpty() && keysA.none { it in keysB }, "two documents shared a key")
      }

      /**
       * A version transition hands each version the host's constraints, as playing with no
       * transition does: a `fillMaxSize` host is the version's viewport, which a canvas-only
       * document fills instead of falling back to its own size.
       */
      test("a version transition keeps the hosts constraints") {
        val shown = RcLiveDocument(probeColumn(listOf(100 to "one"), probeId = 101)).shown
        fun constraintsWith(transition: RcVersionTransition): androidx.compose.ui.unit.Constraints {
          var seen: androidx.compose.ui.unit.Constraints? = null
          val scene =
            ImageComposeScene(width = 200, height = 120, density = Density(1f)) {
              RcVersionTransitionHost(
                shown,
                transition,
                androidx.compose.ui.Modifier.fillMaxSize(),
              ) { _, modifier ->
                androidx.compose.ui.layout.Layout(modifier) { _, constraints ->
                  seen = constraints
                  layout(constraints.minWidth, constraints.minHeight) {}
                }
              }
            }
          try {
            scene.render(0)
            scene.render(FRAME_NANOS)
          } finally {
            scene.close()
          }
          return checkNotNull(seen)
        }
        val plain = constraintsWith(RcVersionTransition.None)
        assertEquals(androidx.compose.ui.unit.Constraints.fixed(200, 120), plain)
        assertEquals(plain, constraintsWith(RcVersionTransition(durationMillis = 400)))
      }

      /**
       * A version that adds a row and changes nothing the player state indexes keeps the state, and
       * every layout node it did not change: the same instances, which the player does not compose
       * again. A version that renumbers ids starts a state of its own.
       */
      test("a version that adds a row keeps the state and every other node") {
        val v1 = probeColumn(listOf(100 to "one", 101 to "two"), probeId = 102)
        val v2 = probeColumn(listOf(100 to "one", 101 to "two", 103 to "three"), probeId = 102)
        val live = RcLiveDocument(v1)
        val first = live.prepared
        live.show(RcWireIndex.of(v2), RcIdRemap.Identity)
        val second = live.prepared
        assertTrue(second !== first)
        assertTrue(second.stateBase === first, "the state is kept")
        fun nodes(prepared: RcPreparedDocument) =
          HashMap<Int, ee.schimke.composeai.rcplayer.runtime.RcLayoutNode>().also { nodes ->
            rcVisitLayout(prepared.layout!!) { nodes[it.componentId] = it }
          }
        val before = nodes(first)
        val after = nodes(second)
        for (id in listOf(100, 101, 102)) assertTrue(after[id] === before[id], "component $id")
        assertTrue(after[3] !== before[3], "the column changed")

        val renumbered = probeColumn(listOf(100 to "one", 101 to "two"), probeId = 104)
        live.show(RcWireIndex.of(renumbered), RcIdRemap.of(intArrayOf(102), intArrayOf(104)))
        assertTrue(
          live.prepared.stateBase === live.prepared,
          "a renumbering needs a state of its own",
        )
      }

      test("a url image whose id moved is not loaded again") {
        val frames = scenarios.getValue("insert-row")
        val changesets = changesetsOf(frames)
        val loads = AtomicInteger()
        val loader =
          object : RcImageLoader {
            override suspend fun load(bitmap: RcBitmapData): ImageBitmap? {
              loads.incrementAndGet()
              return solid(Color.Red)
            }
          }
        val live = RcLiveDocument(frames[0])
        val scene = scene(loader) { RcComposePlayer(live) }
        try {
          scene.render(0)
          scene.render(FRAME_NANOS)
          assertEquals(1, loads.get())
          for (k in 1 until frames.size) {
            live.applyChangeset(changesets[k])
            scene.render((k + 1) * FRAME_NANOS)
          }
          // The avatar's id moved with every inserted row; its URL did not.
          assertEquals(1, loads.get(), "the avatar was loaded again")
        } finally {
          scene.close()
        }
      }

      /**
       * The numbers the design doc quotes: an update to the screen, incremental against a reload.
       */
      test(
        "measure",
        testConfig = TestConfig.testScope(isEnabled = true, timeout = 10.minutes),
      ) {
        // The first pass warms the JIT for every scenario; the second is reported.
        var report = ""
        repeat(2) { report = table() }
        println(report)
        File("build/reports/edit-stream").apply { mkdirs() }.resolve("cmp.md").writeText(report)
      }

      /**
       * A version that gains a layout tree keeps its values but not its state: the player observes
       * a tree's values one by one and a canvas's as a whole, and sets that up with the state.
       */
      test("a version that gains a layout takes a state of its own") {
        val text = RcTextData(42, "Hello")
        val end = RcNoArg(RcOpcodes.CONTAINER_END)
        fun encode(operations: List<RcOperation>) =
          RcDocumentCodec.encode(RcDocument(RcHeader(RcVersion(1, 1, 0)), operations))
        val canvas = encode(listOf(text))
        val layout = encode(listOf(text, RcRootLayout(1), RcLayoutContent(2), end, end))
        val live = RcLiveDocument(canvas)
        val before = live.shown
        live.applyChangeset(RcChangeset.derive(canvas, layout))
        assertTrue(live.shown.layout != null)
        assertTrue(live.shown.stateBase !== before.stateBase)
      }
    }
}

@OptIn(ExperimentalRcPlayerApi::class) private const val FRAME_NANOS = 16_666_667L

private fun solid(color: Color): ImageBitmap =
  ImageBitmap(96, 96).also {
    Canvas(it).drawRect(Rect(0f, 0f, 96f, 96f), Paint().apply { this.color = color })
  }

@OptIn(ExperimentalRcPlayerApi::class) private val SOLID_IMAGE = solid(Color.Blue)

internal val SOLID =
  object : RcImageLoader {
    override suspend fun load(bitmap: RcBitmapData): ImageBitmap = SOLID_IMAGE

    override fun cached(bitmap: RcBitmapData): ImageBitmap = SOLID_IMAGE
  }

@OptIn(ExperimentalRcPlayerApi::class) private val scenarios = RcEditStreamScenarios.all

/** Each frame's changeset from the one before; the first frame is sent whole. */
private fun changesetsOf(frames: List<ByteArray>): List<ByteArray> =
  listOf(ByteArray(0)) +
    (1 until frames.size).map { RcChangeset.derive(frames[it - 1], frames[it]) }

/** A column of five texts; the first reads [first]. A layout, so each text is its own node. */
private fun column(first: String): ByteArray {
  val end = RcNoArg(RcOpcodes.CONTAINER_END)
  val texts = listOf(first, "two", "three", "four", "five")
  val operations = ArrayList<RcOperation>()
  texts.forEachIndexed { i, text -> operations += RcTextData(42 + i, text) }
  operations += RcRootLayout(1)
  operations += RcLayoutContent(2)
  operations += RcColumnLayout(3, -1, 1, 1, RcFloatWord.literal(0f))
  operations += RcLayoutContent(4)
  texts.indices.forEach { i ->
    operations +=
      RcTextLayout(
        componentId = 10 + i,
        animationId = -1,
        textId = 42 + i,
        color = 0xff000000.toInt(),
        fontSize = RcFloatWord.literal(12f),
        fontStyle = 0,
        fontWeight = RcFloatWord.literal(400f),
        fontFamilyId = -1,
        textAlignAndFlags = RcTextLayout.ALIGN_LEFT,
        overflow = 1,
        maxLines = 1,
      )
    operations += end
  }
  repeat(4) { operations += end }
  return RcDocumentCodec.encode(
    RcDocument(RcHeader(RcVersion(1, 1, 0), legacyWidth = 100, legacyHeight = 100), operations),
  )
}

private fun probeColumn(texts: List<Pair<Int, String>>, probeId: Int): ByteArray {
  val end = RcNoArg(RcOpcodes.CONTAINER_END)
  val operations = ArrayList<RcOperation>()
  operations += RcTextData(42, "probe")
  texts.forEachIndexed { i, (_, text) -> operations += RcTextData(43 + i, text) }
  operations += RcRootLayout(1)
  operations += RcLayoutContent(2)
  operations += RcColumnLayout(3, -1, 1, 1, RcFloatWord.literal(0f))
  operations += RcLayoutContent(4)
  texts.forEachIndexed { i, (componentId, _) ->
    operations +=
      RcTextLayout(
        componentId = componentId,
        animationId = -1,
        textId = 43 + i,
        color = 0xff000000.toInt(),
        fontSize = RcFloatWord.literal(12f),
        fontStyle = 0,
        fontWeight = RcFloatWord.literal(400f),
        fontFamilyId = -1,
        textAlignAndFlags = RcTextLayout.ALIGN_LEFT,
        overflow = 1,
        maxLines = 1,
      )
    operations += end
  }
  operations += RcCustomLayout(probeId, 0, 42, emptyList())
  operations += end
  repeat(4) { operations += end }
  return RcDocumentCodec.encode(
    RcDocument(RcHeader(RcVersion(1, 1, 0), legacyWidth = 100, legacyHeight = 100), operations),
  )
}

/** Microseconds a frame takes to reach pixels when the player is handed whole documents. */
private fun frameTime(frames: List<ByteArray>): Double {
  var bytes by mutableStateOf(frames[0])
  val scene = scene { RcComposePlayer(bytes) }
  try {
    var t = 0L
    return median {
      for (k in 1 until frames.size) {
        bytes = frames[k]
        scene.render(++t * FRAME_NANOS).close()
      }
    } / (frames.size - 1)
  } finally {
    scene.close()
  }
}

private fun scene(
  loader: RcImageLoader = SOLID,
  content: @androidx.compose.runtime.Composable () -> Unit,
): ImageComposeScene =
  ImageComposeScene(width = 540, height = 1200, density = Density(1f)) {
    CompositionLocalProvider(LocalRcImageLoader provides loader) { content() }
  }

private fun Image.pixels(): ByteArray = use {
  org.jetbrains.skia.Bitmap.makeFromImage(it).readPixels()!!
}

private fun median(before: () -> Unit = {}, block: () -> Unit): Double {
  repeat(5) {
    before()
    block()
  }
  val runs =
    DoubleArray(9) {
      before()
      val start = System.nanoTime()
      block()
      (System.nanoTime() - start) / 1_000.0
    }
  runs.sort()
  return runs[runs.size / 2]
}

private fun time(block: () -> Unit): Double = median(block = block)
