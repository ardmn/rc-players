package ee.schimke.composeai.rccreation.bridge

import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshots.Snapshot
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.layout.RemoteBox
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteRow
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.clickable
import ee.schimke.composeai.rccreation.compose.modifier.padding
import ee.schimke.composeai.rccreation.compose.state.rf
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rcplayer.editstream.RcStreamEvent
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage
import ee.schimke.composeai.rcplayer.editstream.RcStreamReceiver
import ee.schimke.composeai.rcplayer.editstream.RcStreamValue
import ee.schimke.composeai.rcplayer.editstream.grpc.RcStreamGrpcService
import ee.schimke.composeai.rcplayer.editstream.grpc.followRcStream
import ee.schimke.composeai.rcplayer.protocol.RcHostNamedAction
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.runtime.RcClickActionBlock
import ee.schimke.composeai.rcplayer.runtime.RcLinkedNode
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import io.grpc.Status
import io.grpc.StatusException
import io.grpc.netty.shaded.io.grpc.netty.NettyChannelBuilder
import io.grpc.netty.shaded.io.grpc.netty.NettyServerBuilder
import io.ktor.client.HttpClient
import io.ktor.client.engine.cio.CIO as ClientCIO
import io.ktor.client.plugins.websocket.WebSockets as ClientWebSockets
import io.ktor.client.plugins.websocket.webSocket
import io.ktor.server.application.install
import io.ktor.server.cio.CIO
import io.ktor.server.engine.embeddedServer
import io.ktor.server.routing.routing
import io.ktor.server.websocket.WebSockets as ServerWebSockets
import io.ktor.server.websocket.webSocket
import io.ktor.websocket.CloseReason
import io.ktor.websocket.Frame
import io.ktor.websocket.close
import io.ktor.websocket.readBytes
import java.net.InetSocketAddress
import java.util.concurrent.atomic.AtomicInteger
import kotlin.random.Random
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.fail
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.cancel
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.channelFlow
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.job
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.coroutines.withTimeoutOrNull

/**
 * A player and a recomposing creator, interacting for a few hundred random steps: two players tap
 * the document's buttons (the player runtime performs each click, and the creator's lambda runs),
 * change their display, drop off and come back, while the creator edits its own state, makes bursts
 * of changes and restarts, continuing its stream. After every step each player holds exactly the
 * version the creator rendered last for its display, and that version shows exactly what the app's
 * state says.
 *
 * Run with the players connected directly to the host, through a WebSocket server and client in
 * between (docs/design/RC_STREAM.md, "Over a WebSocket"), and through a gRPC server and channel
 * over HTTP/2 (`:rc-player-edit-stream-grpc`).
 */
@OptIn(ExperimentalRcCreationApi::class)
class RcStreamInteractionTest {
  private enum class Transport {
    DIRECT,
    WEBSOCKET,
    GRPC,
  }

  @Test fun playersInteractDirectly() = interact(Transport.DIRECT)

  @Test fun playersInteractOverAWebSocket() = interact(Transport.WEBSOCKET)

  @Test fun playersInteractOverGrpc() = interact(Transport.GRPC)

  private class Task(val id: Int, name: String) {
    var name by mutableStateOf(name)
    var done by mutableStateOf(false)
  }

  private class App {
    val tasks = mutableStateListOf<Task>()
    var count by mutableIntStateOf(0)
    val nextId = AtomicInteger()
    /** How many of the players' taps the content has handled. */
    val handled = AtomicInteger()

    fun add() {
      val id = nextId.getAndIncrement()
      tasks += Task(id, "Task $id")
    }

    /** What a player on [display] must show: every text the document carries. */
    fun texts(display: RcStreamMessage.Display?): Set<String> = buildSet {
      add(title(display))
      add("Count $count")
      add("Add")
      add("add")
      add("increment")
      for (task in tasks) {
        add(label(task))
        add("x")
        add("toggle-${task.id}")
        add("remove-${task.id}")
      }
    }

    fun title(display: RcStreamMessage.Display?) =
      if (display?.locale?.startsWith("de") == true) "Aufgaben" else "Tasks"

    fun label(task: Task) = (if (task.done) "[x] " else "[ ] ") + task.name
  }

  @Composable
  private fun Screen(app: App) {
    val bridge = LocalRcHostBridge.current
    val display = LocalRcStreamDisplay.current
    val columns = if ((display?.widthPx ?: 400) >= 600) 2 else 1
    val add =
      bridge.action("add") {
        app.add()
        app.handled.incrementAndGet()
      }
    val increment =
      bridge.action("increment") {
        app.count++
        app.handled.incrementAndGet()
      }
    RemoteColumn {
      RemoteText(app.title(display).rs)
      RemoteBox(RemoteModifier.clickable(increment)) { RemoteText("Count ${app.count}".rs) }
      RemoteBox(RemoteModifier.clickable(add).padding(4.rf)) { RemoteText("Add".rs) }
      for (row in app.tasks.chunked(columns)) {
        key(row.first().id) { RemoteRow { for (task in row) key(task.id) { TaskRow(app, task) } } }
      }
    }
  }

  @Composable
  private fun TaskRow(app: App, task: Task) {
    val bridge = LocalRcHostBridge.current
    val toggle =
      bridge.action("toggle-${task.id}") {
        task.done = !task.done
        app.handled.incrementAndGet()
      }
    val remove =
      bridge.action("remove-${task.id}") {
        app.tasks.remove(task)
        app.handled.incrementAndGet()
      }
    RemoteRow {
      RemoteBox(RemoteModifier.clickable(toggle)) { RemoteText(app.label(task).rs) }
      RemoteBox(RemoteModifier.clickable(remove).padding(2.rf)) { RemoteText("x".rs) }
    }
  }

  /** A player: one version held across connections, and the display it renders at. */
  private class Player(val name: String, var display: RcStreamMessage.Display) {
    val receiver = RcStreamReceiver()
    var upstream = Channel<RcStreamMessage.Upstream>(Channel.UNLIMITED)
    var job: Job? = null
    @Volatile var documents = 0
    @Volatile var changesets = 0
    @Volatile var ended: Int? = null
    @Volatile var step = "connecting"
    val documentSteps = mutableListOf<String>()

    fun connect(
      scope: CoroutineScope,
      transport: (Flow<RcStreamMessage.Upstream>) -> Flow<RcStreamMessage.Downstream>,
    ) {
      val up = Channel<RcStreamMessage.Upstream>(Channel.UNLIMITED)
      upstream = up
      job = scope.launch {
        transport(up.receiveAsFlow()).collect { message ->
          when (message) {
            is RcStreamMessage.Document -> {
              documents++
              documentSteps += step
            }
            is RcStreamMessage.Changeset -> changesets++
            is RcStreamMessage.End -> ended = message.reason
            else -> Unit
          }
          val update = receiver.receive(message)
          update.upstream.forEach { up.send(it) }
          // As RcStreamPlayer does: the display goes with every hello.
          if (message is RcStreamMessage.Start) up.send(display)
          receiver.ack(update)?.let { up.send(it) }
        }
      }
    }

    suspend fun disconnect() {
      job?.cancelAndJoin()
      job = null
    }

    fun changeDisplay(next: RcStreamMessage.Display) {
      display = next
      upstream.trySend(next)
    }

    /**
     * The player's runtime performing the click that reports [action]; false if it is not shown.
     */
    fun tap(action: String): Boolean {
      val document = receiver.current?.document() ?: return false
      val texts = document.operations.filterIsInstance<RcTextData>().associate { it.id to it.text }
      val operation =
        document.operations.filterIsInstance<RcHostNamedAction>().firstOrNull {
          texts[it.nameTextId] == action
        } ?: return false
      val state =
        RcPlayerState(
          document,
          eventSink = { event ->
            if (event is RcPlayerEvent.HostNamedAction) {
              upstream.trySend(
                RcStreamMessage.Event(
                  RcStreamEvent.HostNamedAction(event.name, RcStreamValue.None),
                ),
              )
            }
          },
        )
      state.executeClick(RcClickActionBlock(listOf(RcLinkedNode.Operation(operation))))
      return true
    }

    fun texts(): Set<String> =
      receiver.current
        ?.document()
        ?.operations
        ?.filterIsInstance<RcTextData>()
        ?.map { it.text }
        ?.toSet() ?: emptySet()
  }

  private val displays =
    listOf(
      RcStreamMessage.Display(400, 800, 1f),
      RcStreamMessage.Display(420, 800, 1f),
      RcStreamMessage.Display(800, 400, 1f),
      RcStreamMessage.Display(400, 800, 2f, fontScale = 1.3f),
      RcStreamMessage.Display(640, 800, 1f, locale = "de-DE"),
      RcStreamMessage.Display(400, 800, 1f, dark = true),
    )

  private fun interact(via: Transport, steps: Int = 240, seed: Int = 11) = runBlocking {
    val webSocket = via == Transport.WEBSOCKET
    val random = Random(seed)
    val app = App()
    repeat(3) { app.add() }
    val content: @Composable () -> Unit = { Screen(app) }
    val display = RemoteCreationDisplayInfo(400, 800, 160)
    var hostScope = CoroutineScope(coroutineContext + Job())
    var host = hostScope.rcDocumentHost(display, maxDisplays = 8, content = content)
    val restarts = AtomicInteger()

    // The transport: the host itself, or a WebSocket server in front of whichever host is current
    // and a client to it, each message one binary frame.
    val server =
      if (!webSocket) null
      else
        embeddedServer(CIO, port = 0) {
            install(ServerWebSockets)
            routing {
              webSocket("/rc/tasks") {
                val upstream = channelFlow {
                  for (frame in incoming) {
                    if (frame is Frame.Binary) {
                      RcStreamMessage.decodeUpstream(frame.readBytes())?.let { send(it) }
                    }
                  }
                }
                var end: Int? = null
                host.connect(upstream).collect { message ->
                  if (message is RcStreamMessage.End) end = message.reason
                  outgoing.send(Frame.Binary(true, message.encode()))
                }
                close(
                  if (end != null) CloseReason(CloseReason.Codes.NORMAL, "end")
                  else CloseReason(CloseReason.Codes.GOING_AWAY, "creator went away"),
                )
              }
            }
          }
          .start(wait = false)
    // Or a gRPC server (HTTP/2) and a channel to it, each message one `Frame`; a host that restarts
    // fails its calls with UNAVAILABLE, and the player reconnects.
    val grpcServer =
      if (via != Transport.GRPC) null
      else
        NettyServerBuilder.forAddress(InetSocketAddress("127.0.0.1", 0))
          .addService(
            RcStreamGrpcService { name, upstream ->
              if (name == "tasks") host.connect(upstream) else null
            },
          )
          .build()
          .start()
    val grpcChannel = grpcServer?.let {
      NettyChannelBuilder.forAddress("127.0.0.1", it.port).usePlaintext().build()
    }
    val client = if (webSocket) HttpClient(ClientCIO) { install(ClientWebSockets) } else null
    val port = server?.engine?.resolvedConnectors()?.first()?.port
    val transport: (Flow<RcStreamMessage.Upstream>) -> Flow<RcStreamMessage.Downstream> =
      if (via == Transport.DIRECT) { up -> host.connect(up) }
      else if (via == Transport.GRPC)
        { up ->
          grpcChannel!!.followRcStream("tasks", up).catch { failure ->
            // A drop: the creator restarted. The player reconnects as it does after any drop.
            if ((failure as? StatusException)?.status?.code != Status.Code.UNAVAILABLE)
              throw failure
          }
        }
      else
        { up ->
          channelFlow {
            client!!.webSocket(host = "127.0.0.1", port = port!!, path = "/rc/tasks") {
              val writer = launch { up.collect { outgoing.send(Frame.Binary(true, it.encode())) } }
              for (frame in incoming) {
                if (frame is Frame.Binary) {
                  RcStreamMessage.decodeDownstream(frame.readBytes())?.let {
                    this@channelFlow.send(it)
                  }
                }
              }
              writer.cancel()
            }
          }
        }

    val players = listOf(Player("phone", displays[0]), Player("tablet", displays[2]))
    players.forEach { it.connect(this, transport) }

    /** Every connected player holds the creator's newest version for its display, showing [app]. */
    suspend fun settle(step: String) {
      for (player in players) {
        if (player.job == null) continue
        val settled =
          withTimeoutOrNull(20_000) {
            while (true) {
              val latest = host.latest(player.display)
              val held = player.receiver.current?.bytes
              if (latest != null && held != null && held.contentEquals(latest)) {
                val expected = Snapshot.withMutableSnapshot { app.texts(player.display) }
                if (player.texts() == expected) break
              }
              delay(10)
            }
          }
        if (settled == null) {
          val expected = Snapshot.withMutableSnapshot { app.texts(player.display) }
          fail(
            "After $step, ${player.name} (${player.display}) holds " +
              "${player.receiver.current?.contentHash64}, the creator ${host.latest(player.display)?.size} bytes; " +
              "shows ${player.texts() - expected} more and ${expected - player.texts()} fewer than it should",
          )
        }
      }
    }

    withTimeout(600_000) {
      settle("connecting")
      repeat(steps) { step ->
        val player = players[random.nextInt(players.size)]
        val ids = Snapshot.withMutableSnapshot { app.tasks.map { it.id } }
        val handled = app.handled.get()
        var tapped = false
        val what =
          (when (random.nextInt(100)) {
              in 0..14 -> "${player.name} taps add".also { tapped = player.tap("add") }
              in 15..34 ->
                ids.randomOrNull(random)?.let { id ->
                  "${player.name} toggles $id".also { tapped = player.tap("toggle-$id") }
                } ?: "nothing to toggle"
              in 35..44 ->
                if (ids.size > 1) {
                  val id = ids.random(random)
                  "${player.name} removes $id".also { tapped = player.tap("remove-$id") }
                } else "nothing to remove"
              in 45..54 -> "${player.name} taps increment".also { tapped = player.tap("increment") }
              in 55..64 ->
                ids.randomOrNull(random)?.let { id ->
                  "the creator renames $id"
                    .also {
                      Snapshot.withMutableSnapshot {
                        app.tasks.firstOrNull { it.id == id }?.name =
                          "Renamed ${random.nextInt(1000)}"
                      }
                    }
                } ?: "nothing to rename"
              in 65..71 ->
                "the creator makes a burst of changes"
                  .also {
                    repeat(5) { Snapshot.withMutableSnapshot { app.count++ } }
                  }
              in 72..81 -> {
                val next = displays.random(random)
                "${player.name} changes display to $next".also { player.changeDisplay(next) }
              }
              in 82..93 -> {
                player.disconnect()
                if (random.nextBoolean()) {
                  Snapshot.withMutableSnapshot { app.count += 3 }
                  app.add()
                }
                player.connect(this, transport)
                "${player.name} drops off and comes back"
              }
              else -> {
                // The creator restarts, continuing its stream; its players' connections drop. It
                // stops before it saves, so no version it sends is missing from what it saved.
                hostScope.coroutineContext.job.cancelAndJoin()
                val saved = host.save()
                players.forEach { it.disconnect() }
                hostScope = CoroutineScope(coroutineContext + Job())
                host =
                  hostScope.rcDocumentHost(
                    display,
                    maxDisplays = 8,
                    resume = saved,
                    content = content,
                  )
                players.forEach { it.connect(this, transport) }
                restarts.incrementAndGet()
                "the creator restarts"
              }
            })
            .also { w -> players.forEach { it.step = "$step $w" } }
        // A tap reaches the content as an event: wait for it to be handled, so the step's checks
        // and the next step see what it did.
        if (tapped) {
          withTimeoutOrNull(20_000) { while (app.handled.get() == handled) delay(5) }
            ?: fail("After step $step: $what, the content never handled the tap")
        }
        settle("step $step: $what")
      }

      // The document ends: every player is told, and its connection closes.
      // A player whose ack of the last version has not arrived is sent that version whole, since it
      // could not ask for it again.
      players.forEach { it.step = ENDING }
      host.close()
      players.forEach { it.job?.join() }
    }
    client?.close()
    grpcChannel?.shutdownNow()
    grpcServer?.shutdownNow()
    server?.stop(100, 1_000)
    hostScope.cancel()

    for (player in players) {
      assertEquals(
        RcStreamMessage.END_DONE,
        player.ended,
        "${player.name} was told the document ended",
      )
      println(
        "INTERACTION ${via.name.lowercase()} ${player.name}: " +
          "${player.changesets} changesets, ${player.documents} documents, ${restarts.get()} restarts",
      )
      // A player is sent the document whole when it first connects, and never after: not when
      // it reconnects, changes display or its creator restarts. The end may repeat the last
      // version.
      assertEquals(
        listOf("connecting"),
        player.documentSteps - ENDING,
        "${player.name}: whole documents",
      )
    }
  }

  private companion object {
    const val ENDING = "ending"
  }
}
