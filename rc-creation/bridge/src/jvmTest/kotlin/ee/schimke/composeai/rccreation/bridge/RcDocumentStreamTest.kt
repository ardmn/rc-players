package ee.schimke.composeai.rccreation.bridge

import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.compose.capture.ComposeUiCapturePlatform
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.layout.RemoteBox
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.background
import ee.schimke.composeai.rccreation.compose.modifier.width
import ee.schimke.composeai.rccreation.compose.state.DeclaredRemoteColor
import ee.schimke.composeai.rccreation.compose.state.DeclaredRemoteFloat
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rcplayer.editstream.RcChangeset
import ee.schimke.composeai.rcplayer.editstream.RcChangesetResult
import ee.schimke.composeai.rcplayer.editstream.RcChangesetSummary
import ee.schimke.composeai.rcplayer.editstream.RcStreamEvent
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage
import ee.schimke.composeai.rcplayer.editstream.RcStreamOptions
import ee.schimke.composeai.rcplayer.editstream.RcStreamReceiver
import ee.schimke.composeai.rcplayer.editstream.rcComponentIdOfKey
import ee.schimke.composeai.rcplayer.protocol.RcColorConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertTrue
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout

/**
 * [rcDocumentStream] end to end against a player's [RcStreamReceiver]: the player's hello gets the
 * first version whole, a state change goes out as a changeset, a player event changes state in the
 * composition, and a new display composes the content again for it.
 */
val RcDocumentStreamTest by testSuite {
  test("a player follows the composition and its events change it") {
    runBlocking {
      val count = mutableIntStateOf(0)
      val upstream = Channel<RcStreamMessage.Upstream>(Channel.UNLIMITED)
      val player = RcStreamReceiver()
      val stream =
        rcDocumentStream(
          RemoteCreationDisplayInfo(400, 300, 160),
          upstream = upstream.receiveAsFlow(),
          onPlayerEvent = { event ->
            if (event is RcStreamEvent.HostAction && event.actionId == 7) count.intValue++
          },
        ) {
          RemoteColumn {
            RemoteText("Title".rs)
            RemoteText("Count ${count.intValue}".rs)
          }
        }
      val received = ArrayList<RcStreamMessage.Downstream>()
      val texts = ArrayList<List<String>>()
      withTimeout(30_000) {
        val job = launch {
          stream.collect { message ->
            received += message
            val update = player.receive(message)
            update.upstream.forEach { upstream.send(it) }
            player.ack(update)?.let { upstream.send(it) }
            update.version?.let { texts += it.texts() }
          }
        }
        suspend fun awaitText(text: String) {
          while (texts.lastOrNull()?.contains(text) != true) kotlinx.coroutines.delay(5)
        }
        awaitText("Count 0")
        count.intValue = 1
        awaitText("Count 1")
        upstream.send(RcStreamMessage.Event(RcStreamEvent.HostAction(7)))
        awaitText("Count 2")
        upstream.send(RcStreamMessage.Display(800, 600, 2f))
        while (player.current?.document()?.header?.width != 800) kotlinx.coroutines.delay(5)
        job.cancel()
      }
      assertIs<RcStreamMessage.Start>(received.first())
      assertIs<RcStreamMessage.Document>(received[1])
      val versions = received.drop(2)
      assertTrue(versions.any { it is RcStreamMessage.Changeset }, "$versions")
      assertEquals(listOf("Title", "Count 2"), texts.last())
    }
  }

  /**
   * Every part of a player's `Display` reaches the content: font scale through `LocalDensity` and
   * [LocalRcStreamDisplay], and a change of the locale alone, which changes no size, composes it
   * again.
   */
  test("a locale or font scale change composes the content for it") {
    runBlocking {
      val upstream = Channel<RcStreamMessage.Upstream>(Channel.UNLIMITED)
      val player = RcStreamReceiver()
      val stream =
        rcDocumentStream(
          RemoteCreationDisplayInfo(400, 300, 160),
          upstream = upstream.receiveAsFlow(),
          platform = ComposeUiCapturePlatform(),
        ) {
          val display = LocalRcStreamDisplay.current
          val fontScale = androidx.compose.ui.platform.LocalDensity.current.fontScale
          RemoteColumn {
            RemoteText((if (display?.locale == "de-DE") "Hallo" else "Hello").rs)
            RemoteText("Font $fontScale".rs)
          }
        }
      val texts = ArrayList<List<String>>()
      withTimeout(30_000) {
        val job = launch {
          stream.collect { message ->
            val update = player.receive(message)
            update.upstream.forEach { upstream.send(it) }
            player.ack(update)?.let { upstream.send(it) }
            update.version?.let { texts += it.texts() }
          }
        }
        suspend fun awaitTexts(expected: List<String>) {
          while (texts.lastOrNull() != expected) kotlinx.coroutines.delay(5)
        }
        awaitTexts(listOf("Hello", "Font 1.0"))
        upstream.send(RcStreamMessage.Display(400, 300, 1f, fontScale = 1.3f, locale = "en-US"))
        awaitTexts(listOf("Hello", "Font 1.3"))
        upstream.send(RcStreamMessage.Display(400, 300, 1f, fontScale = 1.3f, locale = "de-DE"))
        awaitTexts(listOf("Hallo", "Font 1.3"))
        job.cancel()
      }
    }
  }

  /**
   * With [oneWay] and nothing upstream the flow still starts whole and follows the composition: a
   * player that never answers receives every version, the first as a document.
   */
  test("a one way stream needs no upstream") {
    runBlocking {
      val count = mutableIntStateOf(0)
      val player = RcStreamReceiver()
      val stream =
        rcDocumentStream(RemoteCreationDisplayInfo(400, 300, 160), oneWay = true) {
          RemoteColumn { RemoteText("Count ${count.intValue}".rs) }
        }
      val received = ArrayList<RcStreamMessage.Downstream>()
      val texts = ArrayList<List<String>>()
      withTimeout(30_000) {
        val job = launch {
          stream.collect { message ->
            received += message
            player.receive(message).version?.let { texts += it.texts() }
          }
        }
        suspend fun awaitText(text: String) {
          while (texts.lastOrNull()?.contains(text) != true) delay(5)
        }
        awaitText("Count 0")
        for (n in 1..3) {
          count.intValue = n
          awaitText("Count $n")
        }
        job.cancel()
      }
      assertIs<RcStreamMessage.Start>(received.first())
      assertIs<RcStreamMessage.Document>(received[1])
      assertEquals(listOf("Count 3"), texts.last())
    }
  }

  /**
   * A text, a colour and a width that come from state, the colour and width declared
   * ([DeclaredRemoteColor], [DeclaredRemoteFloat]): a change of state is a version whose only
   * changed operations are those declarations, at the ids they had, which a player takes in place.
   */
  test("a value declared from state changes only its declaration") {
    runBlocking {
      val on = mutableStateOf(false)
      val upstream = Channel<RcStreamMessage.Upstream>(Channel.UNLIMITED)
      val player = RcStreamReceiver()
      val stream =
        rcDocumentStream(RemoteCreationDisplayInfo(400, 300, 160), upstream.receiveAsFlow()) {
          RemoteColumn {
            RemoteText(if (on.value) "On".rs else "Off".rs)
            RemoteBox(
              RemoteModifier.width(DeclaredRemoteFloat(if (on.value) 20f else 10f))
                .background(DeclaredRemoteColor(if (on.value) 0xff0000ff.toInt() else -1)),
            ) {}
          }
        }
      val versions = ArrayList<List<RcOperation>>()
      withTimeout(30_000) {
        val job = launch {
          stream.collect { message ->
            val update = player.receive(message)
            update.upstream.forEach { upstream.send(it) }
            player.ack(update)?.let { upstream.send(it) }
            update.version?.let { versions += it.document().operations }
          }
        }
        while (versions.isEmpty()) delay(5)
        on.value = true
        while (versions.last().none { it is RcTextData && it.text == "On" }) delay(5)
        job.cancel()
      }
      val before = versions[versions.size - 2]
      val after = versions.last()
      assertEquals(before.size, after.size)
      val changed = before.indices.filter { before[it] != after[it] }.map { after[it] }
      assertEquals(
        listOf(RcTextData::class, RcFloatConstant::class, RcColorConstant::class),
        changed.map { it::class },
        "$changed",
      )
    }
  }

  /** Each changeset of a keyed list's moves and removal names only the column whose rows moved. */
  test("each changeset names only the column whose rows moved") {
    val listed = reorder(RcStreamOptions(), RcStreamMessage.FEATURE_REMAP)
    assertTrue(listed.changesets.isNotEmpty())
    // Every version after the first changed the column alone: its rows moved or went.
    for (changes in listed.changes) {
      val ids = changes!!.changedGroups.map { rcComponentIdOfKey(it) }
      assertEquals(1, ids.size, "$ids")
      assertTrue(!changes.topLevelChanged)
    }
  }

  /**
   * Removing the third of five keyed items: with keyed component ids the changeset only removes its
   * operations, keeping every other component as it was; with positional ids every later
   * component's operations are rewritten.
   */
  test("removing a keyed item removes it and keeps every other component") {
    val keyed = removeThirdItem(keyedComponentIds = true)
    assertEquals(0, keyed.literalBytes, "$keyed")
    assertTrue(keyed.removes > 0, "$keyed")
    val positional = removeThirdItem(keyedComponentIds = false)
    assertTrue(positional.literalBytes > 0, "$positional")
  }

  /**
   * A new item whose text an item after it already has: the new item declares the text for itself,
   * and every other item writes what it wrote before. Shared, the text would move to the new item
   * and the old item would be rewritten to read it there.
   */
  test("an inserted item sharing a text leaves the other items alone") {
    runBlocking {
      val items = mutableStateListOf(1 to "Apples", 2 to "Bread", 3 to "Cheese")
      val upstream = Channel<RcStreamMessage.Upstream>(Channel.UNLIMITED)
      val player = RcStreamReceiver()
      val stream =
        rcDocumentStream(RemoteCreationDisplayInfo(400, 300, 160), upstream.receiveAsFlow()) {
          RemoteColumn {
            for ((id, label) in items) key(id) { RemoteBox { RemoteText(label.rs) } }
          }
        }
      val changesets = ArrayList<RcStreamMessage.Changeset>()
      withTimeout(30_000) {
        val job = launch {
          stream.collect { message ->
            if (message is RcStreamMessage.Changeset) changesets += message
            val update = player.receive(message)
            update.upstream.forEach { upstream.send(it) }
            player.ack(update)?.let { upstream.send(it) }
          }
        }
        while (player.current?.texts()?.contains("Cheese") != true) delay(5)
        items.add(0, 0 to "Bread")
        while (player.current?.texts()?.size != 4) delay(5)
        job.cancel()
      }
      assertEquals(listOf("Bread", "Apples", "Bread", "Cheese"), player.current?.texts())
      val summary = RcChangeset.summarize(changesets.single().changeset)
      assertTrue(summary.inserts > 0, "$summary")
      assertEquals(0, summary.updates + summary.removes + summary.moves, "$summary")
    }
  }
}

private class FollowedStream(
  val changesets: List<RcStreamMessage.Changeset>,
  val changes: List<RcChangesetResult?>,
)

/** A keyed list followed through moves and a removal, by a player with [features]. */
private fun reorder(options: RcStreamOptions, features: Int): FollowedStream = runBlocking {
  val items = mutableStateListOf("Apples", "Bread", "Cheese", "Dates", "Eggs")
  val upstream = Channel<RcStreamMessage.Upstream>(Channel.UNLIMITED)
  val player = RcStreamReceiver(features)
  val stream =
    rcDocumentStream(
      RemoteCreationDisplayInfo(400, 300, 160),
      upstream = upstream.receiveAsFlow(),
      options = options,
    ) {
      RemoteColumn {
        for (item in items) key(item) { RemoteBox { RemoteText(item.rs) } }
      }
    }
  val changesets = ArrayList<RcStreamMessage.Changeset>()
  val changes = ArrayList<RcChangesetResult?>()
  withTimeout(30_000) {
    val job = launch {
      stream.collect { message ->
        val update = player.receive(message)
        if (message is RcStreamMessage.Changeset && update.version != null) {
          changesets += message
          changes += update.changes
        }
        update.upstream.forEach { upstream.send(it) }
        player.ack(update)?.let { upstream.send(it) }
      }
    }
    suspend fun awaitTexts(expected: List<String>) {
      while (player.current?.texts() != expected) delay(5)
    }
    awaitTexts(items.toList())
    items.add(0, items.removeAt(4))
    awaitTexts(items.toList())
    items.reverse()
    awaitTexts(items.toList())
    items.removeAt(2)
    awaitTexts(items.toList())
    job.cancel()
  }
  FollowedStream(changesets, changes)
}

private fun ee.schimke.composeai.rcplayer.editstream.RcWireIndex.texts(): List<String> =
  document().operations.filterIsInstance<ee.schimke.composeai.rcplayer.protocol.RcTextData>().map {
    it.text
  }

private fun removeThirdItem(keyedComponentIds: Boolean): RcChangesetSummary = runBlocking {
  val items = mutableStateListOf("Apples", "Bread", "Cheese", "Dates", "Eggs")
  val upstream = Channel<RcStreamMessage.Upstream>(Channel.UNLIMITED)
  val player = RcStreamReceiver()
  val stream =
    rcDocumentStream(
      RemoteCreationDisplayInfo(400, 300, 160),
      upstream = upstream.receiveAsFlow(),
      keyedComponentIds = keyedComponentIds,
    ) {
      RemoteColumn {
        for (item in items) key(item) { RemoteBox { RemoteText(item.rs) } }
      }
    }
  val changesets = ArrayList<RcStreamMessage.Changeset>()
  withTimeout(30_000) {
    val job = launch {
      stream.collect { message ->
        if (message is RcStreamMessage.Changeset) changesets += message
        val update = player.receive(message)
        update.upstream.forEach { upstream.send(it) }
        player.ack(update)?.let { upstream.send(it) }
      }
    }
    while (player.current?.texts()?.contains("Cheese") != true) delay(5)
    items.removeAt(2)
    while (player.current?.texts()?.contains("Cheese") != false) delay(5)
    job.cancel()
  }
  RcChangeset.summarize(changesets.single().changeset)
}
