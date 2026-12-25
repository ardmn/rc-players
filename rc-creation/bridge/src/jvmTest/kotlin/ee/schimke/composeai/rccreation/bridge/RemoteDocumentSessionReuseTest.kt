package ee.schimke.composeai.rccreation.bridge

import androidx.compose.runtime.BroadcastFrameClock
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Recomposer
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.ui.graphics.Color
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.bridge.tokotlin.generated.CorpusButtonFilled
import ee.schimke.composeai.rccreation.bridge.tokotlin.generated.CorpusTextBody
import ee.schimke.composeai.rccreation.bridge.tokotlin.generated.CorpusTitleCard
import ee.schimke.composeai.rccreation.bridge.tokotlin.generated.ImageSampleDp
import ee.schimke.composeai.rccreation.bridge.tokotlin.generated.InteractionSampleDp
import ee.schimke.composeai.rccreation.bridge.tokotlin.generated.InteractionSampleLegacy
import ee.schimke.composeai.rccreation.bridge.tokotlin.generated.LayoutSampleDp
import ee.schimke.composeai.rccreation.bridge.tokotlin.generated.LayoutSampleLegacy
import ee.schimke.composeai.rccreation.bridge.tokotlin.generated.NamedValuesSampleDp
import ee.schimke.composeai.rccreation.bridge.tokotlin.generated.TextSampleDp
import ee.schimke.composeai.rccreation.bridge.tokotlin.generated.TextSampleLegacy
import ee.schimke.composeai.rccreation.bridge.tokotlin.generated.VariableLengthsSampleDp
import ee.schimke.composeai.rccreation.common.CreationDisplayInfo
import ee.schimke.composeai.rccreation.common.Profile
import ee.schimke.composeai.rccreation.common.RcPlatformProfiles
import ee.schimke.composeai.rccreation.common.RemoteDocumentWriter
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.capture.RemoteDocumentSession
import ee.schimke.composeai.rccreation.compose.layout.RemoteBox
import ee.schimke.composeai.rccreation.compose.layout.RemoteCanvas
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteRow
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.modifier.LocalKeyedComponentIds
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.background
import ee.schimke.composeai.rccreation.compose.modifier.padding
import ee.schimke.composeai.rccreation.compose.state.RemoteColor
import ee.schimke.composeai.rccreation.compose.state.RemoteFloat
import ee.schimke.composeai.rccreation.compose.state.RemotePaint
import ee.schimke.composeai.rccreation.compose.state.RemoteString
import ee.schimke.composeai.rccreation.compose.state.rememberNamedRemoteFloat
import ee.schimke.composeai.rccreation.compose.state.rememberNamedRemoteString
import ee.schimke.composeai.rccreation.compose.state.rf
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rcplayer.editstream.RcCapturedChanges
import ee.schimke.composeai.rcplayer.editstream.RcChangeset
import ee.schimke.composeai.rcplayer.editstream.RcWireIndex
import kotlin.random.Random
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
 * [RemoteDocumentSession.reuseUnchangedComponents]: a session that copies what did not change
 * writes, at every version, the bytes a session that renders everything writes, and copies most of
 * a document when little of it changed.
 */
val RemoteDocumentSessionReuseTest by
  testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    test("copied components write what rendering everything writes") {
      val items = mutableStateListOf<ReuseItem>()
      repeat(12) {
        items += ReuseItem(it, "Item $it", palette[it % palette.size])
      }
      val shared = mutableStateOf("Bread")
      val header = mutableStateOf("List")
      var nextId = 12
      val random = Random(7)
      val reused = ArrayList<Int>()
      val versions = ArrayList<Pair<ByteArray, RcCapturedChanges>>()
      withTimeout(120_000) {
        sessions(
          versions = versions,
          content = {
            val title = rememberNamedRemoteString("title", "Shopping")
            val gap = rememberNamedRemoteFloat("gap", 4.rf)
            RemoteColumn {
              RemoteText(header.value.rs)
              for (item in items) key(item.id) { ItemRow(item, shared.value, title, gap) }
              RemoteCanvas(modifier = RemoteModifier) {
                drawRect(RemotePaint { color = RemoteColor(Color.Gray) })
              }
            }
          },
        ) { renderWith ->
          suspend fun render() = renderWith { RemoteDocumentWriter(400, 800) }
          render()
          val edits: List<() -> Unit> =
            listOf(
              { items.random(random).label.value = "L${random.nextInt(1000)}" },
              { items.random(random).tint.value = palette.random(random) },
              {
                items.add(
                  random.nextInt(items.size + 1),
                  ReuseItem(nextId++, "New", Color.Red),
                )
              },
              { if (items.size > 2) items.removeAt(random.nextInt(items.size)) },
              {
                val from = random.nextInt(items.size)
                items.add(random.nextInt(items.size), items.removeAt(from))
              },
              { shared.value = listOf("Bread", "Apples", "Item 3").random(random) },
              { header.value = "List ${random.nextInt(100)}" },
              { items.random(random).label.value = "Bread" },
            )
          repeat(60) { step ->
            val edit = edits[step % edits.size]
            Snapshot.withMutableSnapshot { edit() }
            reused += render()
          }
        }
      }
      // A label or tint changes one row of a dozen: the rest are copied.
      assertTrue(reused.count { it > 0 } > 30, "$reused")
      editsBetweenAnyTwo(versions)
    }

    /**
     * The generated corpus (rc-player-edit's documents written back as Kotlin): named values, host
     * actions, images, text and every layout. Each is copied whole while a header above it and a
     * row beside it change, and its copy writes what rendering it writes.
     */
    test("each corpus sample is copied as it renders") {
      val samples: List<Pair<String, @Composable () -> Unit>> =
        listOf(
          "CorpusButtonFilled" to { CorpusButtonFilled() },
          "CorpusTextBody" to { CorpusTextBody() },
          "CorpusTitleCard" to { CorpusTitleCard() },
          "ImageSampleDp" to { ImageSampleDp() },
          "InteractionSampleDp" to { InteractionSampleDp() },
          "InteractionSampleLegacy" to { InteractionSampleLegacy() },
          "LayoutSampleDp" to { LayoutSampleDp() },
          "LayoutSampleLegacy" to { LayoutSampleLegacy() },
          "NamedValuesSampleDp" to { NamedValuesSampleDp() },
          "TextSampleDp" to { TextSampleDp() },
          "TextSampleLegacy" to { TextSampleLegacy() },
          "VariableLengthsSampleDp" to { VariableLengthsSampleDp() },
        )
      for ((name, sample) in samples) {
        val header = mutableStateOf("Header")
        val before = mutableStateOf(false)
        val reused = ArrayList<Int>()
        withTimeout(60_000) {
          sessions(
            content = {
              RemoteColumn {
                RemoteText(header.value.rs)
                if (before.value) key(1) { RemoteText("Before".rs) }
                key(2) { RemoteBox { sample() } }
              }
            },
          ) { renderWith ->
            suspend fun render() = renderWith { RemoteDocumentWriter(400, 800) }
            render()
            Snapshot.withMutableSnapshot { header.value = "Changed" }
            reused += render()
            Snapshot.withMutableSnapshot { before.value = true }
            reused += render()
            Snapshot.withMutableSnapshot { header.value = "Again" }
            reused += render()
          }
        }
        println("REUSE $name $reused")
      }
    }

    test("an unchanged version is copied whole") {
      val labels = List(8) { mutableStateOf("Row $it") }
      val reused = ArrayList<Int>()
      withTimeout(60_000) {
        sessions(
          content = {
            RemoteColumn {
              for (i in labels.indices) key(i) { RemoteText(labels[i].value.rs) }
            }
          },
        ) { renderWith ->
          suspend fun render() = renderWith { RemoteDocumentWriter(400, 800) }
          reused += render()
          Snapshot.withMutableSnapshot { labels[3].value = "Changed" }
          reused += render()
          Snapshot.withMutableSnapshot { labels[5].value = "Changed too" }
          reused += render()
        }
      }
      assertEquals(0, reused[0])
      // Seven of eight rows; the column holds the changed one and is rendered.
      assertEquals(listOf(7, 7), reused.drop(1))
    }

    /**
     * A writer of another API level encodes a component differently (a canvas's wrapper at 7): its
     * render copies nothing recorded for the other, and writes what rendering everything writes.
     */
    test("a writer of another api level copies nothing") {
      val reused = ArrayList<Int>()
      withTimeout(60_000) {
        sessions(
          content = {
            RemoteColumn {
              for (i in 0 until 4) {
                key(i) {
                  RemoteText("Row $i".rs)
                  RemoteCanvas(modifier = RemoteModifier) {
                    drawRect(RemotePaint { color = RemoteColor(Color.Gray) })
                  }
                }
              }
            }
          },
        ) { render ->
          fun writer(profile: Profile) = {
            RemoteDocumentWriter(CreationDisplayInfo(400, 800, 160), null, profile)
          }
          reused += render(writer(RcPlatformProfiles.ANDROIDX8))
          reused += render(writer(RcPlatformProfiles.ANDROIDX7))
          reused += render(writer(RcPlatformProfiles.ANDROIDX7))
        }
      }
      // Recorded at 8, rendered afresh at 7, then copied at 7.
      assertEquals(0, reused[0])
      assertEquals(0, reused[1])
      assertTrue(reused[2] > 0, "copied at the same level: ${reused[2]}")
    }
  }

private class ReuseItem(val id: Int, label: String, tint: Color) {
  val label = mutableStateOf(label)
  val tint = mutableStateOf(tint)
}

private val palette = listOf(Color.Red, Color.Blue, Color.Green, Color.Black)

@Composable
private fun ItemRow(
  item: ReuseItem,
  shared: String,
  title: RemoteString,
  gap: RemoteFloat,
) {
  RemoteRow(RemoteModifier.padding(gap * 2.rf)) {
    RemoteText(item.label.value.rs)
    RemoteText(shared.rs)
    // Declared by whichever row writes it first, and read by the rest.
    RemoteText(title)
    RemoteBox(RemoteModifier.padding(2.rf).background(RemoteColor(item.tint.value))) {
      RemoteText("#${item.id}".rs)
    }
    RemoteCanvas(modifier = RemoteModifier) {
      drawRect(RemotePaint { color = RemoteColor(item.tint.value) })
    }
  }
}

/**
 * Every pair of [versions], not only consecutive ones, as an edit of two documents: what a player
 * that was away for the versions between them is sent. Derived from the two alone, and with what
 * the creator saw change over each version between them merged ([RcCapturedChanges.then]); both
 * make the later version from the earlier.
 */
private fun editsBetweenAnyTwo(versions: List<Pair<ByteArray, RcCapturedChanges>>) {
  val indexed = versions.map { RcWireIndex.of(it.first) }
  var comparedAll = 0
  var idsMoved = 0
  for (i in indexed.indices) {
    var merged: RcCapturedChanges? = null
    for (j in i + 1 until indexed.size) {
      merged = merged?.then(versions[j].second) ?: versions[j].second
      val from = indexed[i].bytes
      val to = indexed[j].bytes
      assertContentEquals(to, RcChangeset.apply(from, RcChangeset.derive(from, to)), "$i to $j")
      // Checked, it always makes the later version; it should rarely need to compare everything.
      val checked = RcChangeset.deriveChecked(indexed[i], indexed[j], remap = true, merged)
      assertContentEquals(to, RcChangeset.apply(from, checked), "$i to $j, hinted")
      // Which the hint made: as given, with ids allowed to move, or neither.
      fun makes(c: RcCapturedChanges) = runCatching {
        val hinted = RcChangeset.derive(indexed[i], indexed[j], remap = true, captured = c)
        RcChangeset.apply(from, hinted).contentEquals(to)
      }
        .getOrDefault(false)
      if (!makes(merged)) {
        val moved = RcCapturedChanges(merged.keyedComponents, merged.changedComponents, false)
        if (makes(moved)) idsMoved++ else comparedAll++
      }
    }
  }
  val pairs = indexed.size * (indexed.size - 1) / 2
  println("EDITS $pairs pairs: $idsMoved needed ids to move, $comparedAll compared everything")
  // Each step's hint is right once ids may move. Over a span of several, which ids moved is
  // inferred from the two documents alone, and now and then differently than step by step: those
  // few compare everything, and are as right.
  assertTrue(comparedAll * 50 < pairs, "$comparedAll of $pairs pairs compared everything")
}

/**
 * Runs two sessions of [content] on one recomposer, one copying what did not change; [block]'s
 * render renders both, checks they wrote the same bytes, and answers how many components the
 * copying one copied.
 */
private suspend fun sessions(
  content: @Composable () -> Unit,
  versions: MutableList<Pair<ByteArray, RcCapturedChanges>>? = null,
  block: suspend (suspend (writer: () -> RemoteDocumentWriter) -> Int) -> Unit,
) =
  withContext(Dispatchers.Default.limitedParallelism(1)) {
    val clock = BroadcastFrameClock()
    val recomposer = Recomposer(coroutineContext + clock)
    val runner = launch(clock) { recomposer.runRecomposeAndApplyChanges() }
    val display = RemoteCreationDisplayInfo(400, 800, 160)
    val copying = RemoteDocumentSession(display, recomposer)
    copying.reuseUnchangedComponents = true
    val whole = RemoteDocumentSession(display, recomposer)
    for (session in listOf(copying, whole)) {
      session.setContent {
        CompositionLocalProvider(LocalKeyedComponentIds provides true, content = content)
      }
    }
    var frame = 0L
    var version = 0
    suspend fun render(writer: () -> RemoteDocumentWriter): Int {
      Snapshot.sendApplyNotifications()
      delay(5)
      while (recomposer.hasPendingWork) {
        clock.sendFrame(++frame)
        delay(5)
      }
      val expected = whole.render(writer()).encodeToByteArray()
      val actual = copying.render(writer()).encodeToByteArray()
      assertContentEquals(expected, actual, "version $version")
      versions?.add(
        actual to RcCapturedChanges(copying.keyedComponentIds, copying.changedComponentIds),
      )
      version++
      return copying.reusedComponentCount
    }
    try {
      block { writer -> render(writer) }
    } finally {
      copying.dispose()
      whole.dispose()
      recomposer.cancel()
      runner.cancel()
    }
  }
