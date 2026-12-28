@file:OptIn(ExperimentalRcCreationApi::class)

package ee.schimke.composeai.rccreation.bridge

import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.contentDescription
import ee.schimke.composeai.rccreation.compose.modifier.semantics
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage
import ee.schimke.composeai.rcplayer.editstream.RcStreamOptions
import ee.schimke.composeai.rcplayer.editstream.RcStreamReceiver
import ee.schimke.composeai.rcplayer.editstream.RcWireIndex
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcOperationCodec
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcWireExtensions
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertIs
import kotlin.test.assertTrue
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout

/**
 * [rcDocumentHost]: a document that keeps changing with no player connected, a player that comes
 * back after a gap and gets one changeset for everything it missed, and a close that ends every
 * player's stream for good.
 */
val RcDocumentHostTest by testSuite {
  test("a player that comes back after a gap gets one changeset and a close ends it for good") {
    runBlocking {
      val count = mutableIntStateOf(0)
      val player = RcStreamReceiver()
      withTimeout(60_000) {
        val scope = CoroutineScope(coroutineContext)
        val host =
          scope.rcDocumentHost(RemoteCreationDisplayInfo(400, 300, 160)) {
            RemoteColumn {
              RemoteText("Title".rs)
              RemoteText("Count ${count.intValue}".rs)
            }
          }

        // Nobody connected: each change is still rendered, and kept.
        while (host.keptVersions() < 1) delay(5)
        for (n in 1..5) {
          count.intValue = n
          while (host.keptVersions() < n + 1) delay(5)
        }

        val first = follow(host, player, until = "Count 5")
        assertIs<RcStreamMessage.Start>(first.first())
        assertIs<RcStreamMessage.Document>(first[1])

        // The player leaves; ten more versions are made while it is away.
        for (n in 6..15) {
          count.intValue = n
          while (host.keptVersions() < n + 1) delay(5)
        }
        val back = follow(host, player, until = "Count 15")
        val versions = back.filter { it !is RcStreamMessage.Start }
        assertEquals(1, versions.size, "one message for the ten versions missed: $versions")
        val changeset = assertIs<RcStreamMessage.Changeset>(versions.single())
        assertTrue(changeset.changeset.size < player.current!!.bytes.size)

        // Closed while a player follows it: the player is told, and its stream completes.
        val upstream = Channel<RcStreamMessage.Upstream>(Channel.UNLIMITED)
        val received = ArrayList<RcStreamMessage.Downstream>()
        val following = launch {
          host.connect(upstream.receiveAsFlow()).collect { message ->
            received += message
            val update = player.receive(message)
            update.upstream.forEach { upstream.send(it) }
            player.ack(update)?.let { upstream.send(it) }
          }
        }
        while (received.isEmpty()) delay(5)
        host.close()
        following.join()
        assertEquals(RcStreamMessage.End(RcStreamMessage.END_DONE), received.last())
        assertEquals(RcStreamMessage.END_DONE, player.endReason)
        assertEquals(listOf("Title", "Count 15"), player.current!!.texts())

        // A player connecting after the close is told at once, with the final version.
        val late = host.connect().toList()
        assertEquals(RcStreamMessage.Start(host.stream), late.first())
        assertTrue(
          assertIs<RcStreamMessage.Document>(late[1]).bytes.contentEquals(player.current!!.bytes),
        )
        assertEquals(RcStreamMessage.End(RcStreamMessage.END_DONE), late.last())
      }
    }
  }

  /**
   * Players on different displays: each is rendered for its own (locale for strings, size, density
   * and font scale for the layout), on one stream, and a player whose display changes moves to that
   * display's composition with a changeset, not a new document.
   */
  test("each player is rendered for its own display") {
    runBlocking {
      withTimeout(60_000) {
        val scope = CoroutineScope(coroutineContext)
        val host =
          scope.rcDocumentHost(RemoteCreationDisplayInfo(400, 300, 160)) {
            val display = LocalRcStreamDisplay.current
            val greeting = if (display?.locale?.startsWith("fr") == true) "Bonjour" else "Hello"
            RemoteColumn {
              RemoteText(greeting.rs)
              RemoteText("Scale ${display?.fontScale ?: 1f}".rs)
            }
          }
        val english = HostPlayer(host, this)
        val french = HostPlayer(host, this)
        english.awaitText("Hello")
        french.awaitText("Hello")

        // The French player says what it renders at: it moves to a composition of its own.
        val before = french.received.size
        french.upstream.send(
          RcStreamMessage.Display(800, 600, 2f, fontScale = 1.5f, locale = "fr-FR"),
        )
        french.awaitText("Bonjour")
        french.awaitText("Scale 1.5")
        assertEquals(800, french.player.current!!.document().header.width)
        val moved = french.received.drop(before)
        assertTrue(moved.none { it is RcStreamMessage.Document }, "moved by a changeset: $moved")
        assertEquals(2, host.displays())

        // The other player is still rendered for the host's display.
        assertEquals(listOf("Hello", "Scale 1.0"), english.player.current!!.texts())
        assertEquals(400, english.player.current!!.document().header.width)

        // Only the locale changes: the content is composed for it again.
        french.upstream.send(
          RcStreamMessage.Display(800, 600, 2f, fontScale = 1.5f, locale = "en-GB"),
        )
        french.awaitText("Hello")
        // The French display has no player left, so it is no longer composed.
        assertEquals(2, host.displays())

        // A display no player is on any more stops being composed.
        french.job.cancel()
        french.job.join()
        while (host.displays() != 1) delay(5)
        english.job.cancel()
        host.close()
      }
    }
  }

  test("a saved host keeps every displays versions") {
    runBlocking {
      withTimeout(60_000) {
        val scope = CoroutineScope(coroutineContext)
        val host =
          scope.rcDocumentHost(RemoteCreationDisplayInfo(400, 300, 160)) {
            val display = LocalRcStreamDisplay.current
            RemoteText(if (display?.locale?.startsWith("fr") == true) "Bonjour".rs else "Hello".rs)
          }
        val french = HostPlayer(host, this)
        french.awaitText("Hello")
        val display = RcStreamMessage.Display(800, 600, 2f, locale = "fr-FR")
        french.upstream.send(display)
        french.awaitText("Bonjour")

        val saved = RcDocumentHostSaved.read(host.save(), RcStreamOptions())
        assertEquals(listOf(null, display), saved.map { it.first })
        assertEquals(host.stream, saved[1].second.stream)
        assertEquals(french.player.current!!.contentHash64, saved[1].second.latest!!.contentHash64)

        val whole = host.save()
        assertFailsWith<IllegalArgumentException> {
          RcDocumentHostSaved.read(whole.copyOf(whole.size - 3), RcStreamOptions())
        }
        assertFailsWith<IllegalArgumentException> {
          RcDocumentHostSaved.read("RCSS".encodeToByteArray(), RcStreamOptions())
        }
        french.job.cancel()
        host.close()
      }
    }
  }

  /** A finished document keeps each display's final version for the players that come later. */
  test("a finished document keeps each displays final version") {
    runBlocking {
      withTimeout(60_000) {
        val scope = CoroutineScope(coroutineContext)
        val host =
          scope.rcDocumentHost(RemoteCreationDisplayInfo(400, 300, 160)) {
            val display = LocalRcStreamDisplay.current
            RemoteText(if (display?.locale?.startsWith("fr") == true) "Bonjour".rs else "Hello".rs)
          }
        val french = HostPlayer(host, this)
        french.awaitText("Hello")
        val display = RcStreamMessage.Display(800, 600, 2f, locale = "fr-FR")
        french.upstream.send(display)
        french.awaitText("Bonjour")

        // The French player's stream ends with the document; its display is not dropped for that.
        host.finish()
        french.job.join()
        assertEquals(RcStreamMessage.END_DONE, french.player.endReason)

        val late = RcStreamReceiver()
        host.connect(display = display).collect { late.receive(it) }
        assertEquals(RcStreamMessage.END_DONE, late.endReason)
        assertEquals(listOf("Bonjour"), late.current!!.texts())
      }
    }
  }

  /** [RcDocumentHost.forgetHistory] also drops the history of displays nobody is on now. */
  test("forgetting history also forgets displays nobody is on") {
    runBlocking {
      val count = mutableIntStateOf(0)
      withTimeout(60_000) {
        val scope = CoroutineScope(coroutineContext)
        val host =
          scope.rcDocumentHost(RemoteCreationDisplayInfo(400, 300, 160)) {
            RemoteText("Count ${count.intValue}".rs)
          }
        val french = HostPlayer(host, this)
        french.awaitText("Count 0")
        french.upstream.send(RcStreamMessage.Display(800, 600, 2f, locale = "fr-FR"))
        while (host.displays() != 2) delay(5)
        for (n in 1..3) {
          count.intValue = n
          french.awaitText("Count $n")
        }
        french.job.cancel()
        french.job.join()
        while (host.displays() != 1) delay(5)

        val before = RcDocumentHostSaved.read(host.save(), RcStreamOptions())
        assertTrue(before[1].second.keptVersions > 1, "the idle display kept its versions")
        host.forgetHistory()
        val after = RcDocumentHostSaved.read(host.save(), RcStreamOptions())
        assertEquals(listOf(1, 1), after.map { it.second.keptVersions })
        host.close()
      }
    }
  }

  test("a flattener is given the host's extensions, for other vendors' operations") {
    runBlocking {
      withTimeout(60_000) {
        val extension = FlattenedExtension()
        val known = RcWireExtensions(extension.wire, FlattenedExtension("com.example.other").wire)
        val host =
          CoroutineScope(coroutineContext).rcDocumentHost(
            RemoteCreationDisplayInfo(400, 300, 160),
            options = RcStreamOptions(extensions = known),
            extensions = listOf(extension),
          ) {
            RemoteText("Hello".rs)
          }
        HostPlayer(host, this).awaitText("Hello")
        assertEquals(setOf(known), extension.known.toSet())
        host.close()
      }
    }
  }

  test("an extension that a player stops reading is told and sent nothing more") {
    runBlocking {
      withTimeout(60_000) {
        val extension = FlattenedExtension()
        val host =
          CoroutineScope(coroutineContext).rcDocumentHost(
            RemoteCreationDisplayInfo(400, 300, 160),
            extensions = listOf(extension),
          ) {
            RemoteText("Hello".rs)
          }
        val reader = HostPlayer(host, this)
        reader.upstream.send(RcStreamMessage.Extensions(mapOf(extension.wire.id to 1)))
        reader.awaitText("Hello")
        reader.upstream.send(RcStreamMessage.FromExtension(extension.wire.id, byteArrayOf(1)))
        while (extension.talking.value != 1) delay(5)
        reader.upstream.send(RcStreamMessage.Extensions(emptyMap()))
        while (extension.talking.value != 0) delay(5)
        host.close()
      }
    }
  }

  test("an extension sees the end of what its player says") {
    runBlocking {
      withTimeout(60_000) {
        val extension = FlattenedExtension()
        val host =
          CoroutineScope(coroutineContext).rcDocumentHost(
            RemoteCreationDisplayInfo(400, 300, 160),
            extensions = listOf(extension),
          ) {
            RemoteText("Hello".rs)
          }
        val said =
          flowOf(
            RcStreamMessage.Extensions(mapOf(extension.wire.id to 1)),
            RcStreamMessage.Hello(0, 0),
            RcStreamMessage.FromExtension(extension.wire.id, byteArrayOf(1)),
          )
        val job = launch { host.connect(said).collect {} }
        extension.heardAll.await()
        job.cancel()
        host.close()
      }
    }
  }

  test("a flattener after another is told where that one's ids went, not the content's") {
    runBlocking {
      withTimeout(60_000) {
        val first = FlattenedExtension("com.example.first")
        val second = FlattenedExtension("com.example.second")
        val described = mutableStateOf(false)
        val host =
          CoroutineScope(coroutineContext).rcDocumentHost(
            RemoteCreationDisplayInfo(400, 300, 160),
            keyedComponentIds = false,
            extensions = listOf(first, second),
          ) {
            // Its text comes ahead of the next one, whose id it moves.
            val named =
              if (described.value) RemoteModifier.semantics { contentDescription = "All".rs }
              else RemoteModifier
            RemoteColumn(named) { RemoteText("Last".rs) }
          }
        val player = HostPlayer(host, this)
        player.awaitText("Last")
        described.value = true
        player.awaitText("All")
        assertTrue(first.moves.any { it.isNotEmpty() }, "the content's ids did not move")
        assertTrue(second.moves.all { it.isEmpty() }, "${second.moves}")
        player.job.cancel()
        host.close()
      }
    }
  }

  test("a document is flattened only while a player is sent it") {
    runBlocking {
      withTimeout(60_000) {
        val extension = FlattenedExtension()
        val host =
          CoroutineScope(coroutineContext).rcDocumentHost(
            RemoteCreationDisplayInfo(400, 300, 160),
            extensions = listOf(extension),
          ) {
            RemoteText("Hello".rs)
          }
        val reader = HostPlayer(host, this)
        reader.awaitText("Hello")
        extension.awaitFlattening(1)
        reader.upstream.send(RcStreamMessage.Extensions(mapOf(extension.wire.id to 1)))
        extension.awaitFlattening(0)

        val other = HostPlayer(host, this)
        other.awaitText("Hello")
        extension.awaitFlattening(1)
        other.job.cancel()
        extension.awaitFlattening(0)
        host.close()
      }
    }
  }
}

/** Flattens to the document as it is, saying no id moved; [changes] knows how many do. */
private class FlattenedExtension(private val name: String = "com.example.test") :
  RcStreamExtension {
  /** The ids that each version after the first was said to have moved. */
  val moves = java.util.concurrent.CopyOnWriteArrayList<Map<Int, Int>>()
  /** How many players it is talking to. */
  val talking = MutableStateFlow(0)
  val heardAll = CompletableDeferred<Unit>()

  val changes = MutableStateFlow(0)

  suspend fun awaitFlattening(count: Int) {
    while (changes.subscriptionCount.value != count) delay(5)
  }

  override val wire =
    object : RcWireExtension {
      override val id = name
      override val codecs = emptyList<RcOperationCodec<out RcExtensionOperation>>()
    }

  /** What its flatteners were told the host has. */
  val known = java.util.concurrent.CopyOnWriteArraySet<RcWireExtensions>()

  override fun createFlattener(extensions: RcWireExtensions): RcStreamFlattener {
    known += extensions
    return object : RcStreamFlattener {
      override val changes = this@FlattenedExtension.changes

      override fun flatten(document: RcDocument, moved: ((Int) -> Int)?): RcFlattenedDocument {
        if (moved != null) {
          moves += (1..500).associateWith(moved).filter { (from, to) -> from != to }
        }
        return RcFlattenedDocument(document, emptyMap())
      }
    }
  }

  override fun connect(player: Flow<ByteArray>?): Flow<ByteArray> = flow {
    talking.value++
    try {
      player?.collect {}
      heardAll.complete(Unit)
      awaitCancellation()
    } finally {
      talking.value--
    }
  }
}

private class HostPlayer(host: RcDocumentHost, scope: CoroutineScope) {
  val player = RcStreamReceiver()
  val upstream = Channel<RcStreamMessage.Upstream>(Channel.UNLIMITED)
  val received = java.util.concurrent.CopyOnWriteArrayList<RcStreamMessage.Downstream>()
  val job = scope.launch {
    host.connect(upstream.receiveAsFlow()).collect { message ->
      received += message
      val update = player.receive(message)
      update.upstream.forEach { upstream.send(it) }
      player.ack(update)?.let { upstream.send(it) }
    }
  }

  suspend fun awaitText(text: String) {
    while (player.current?.texts()?.contains(text) != true) delay(5)
  }

  private fun RcWireIndex.texts(): List<String> =
    document().operations.filterIsInstance<RcTextData>().map { it.text }
}

/** Connects [player] to [host] until it shows [until], then leaves; what it was sent. */
private suspend fun CoroutineScope.follow(
  host: RcDocumentHost,
  player: RcStreamReceiver,
  until: String,
): List<RcStreamMessage.Downstream> {
  val upstream = Channel<RcStreamMessage.Upstream>(Channel.UNLIMITED)
  val received = ArrayList<RcStreamMessage.Downstream>()
  val job = launch {
    host.connect(upstream.receiveAsFlow()).collect { message ->
      received += message
      val update = player.receive(message)
      update.upstream.forEach { upstream.send(it) }
      player.ack(update)?.let { upstream.send(it) }
    }
  }
  while (player.current?.texts()?.contains(until) != true) delay(5)
  job.cancel()
  job.join()
  return received
}

private fun RcWireIndex.texts(): List<String> =
  document().operations.filterIsInstance<RcTextData>().map { it.text }
