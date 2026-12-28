package ee.schimke.composeai.rctools

import ee.schimke.composeai.rcplayer.editstream.RcStreamEvent
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage
import ee.schimke.composeai.rcplayer.editstream.RcStreamReceiver
import ee.schimke.composeai.rcplayer.editstream.RcStreamRecorder
import ee.schimke.composeai.rcplayer.editstream.RcStreamRecordingFormat
import ee.schimke.composeai.rcplayer.editstream.RcStreamSource
import ee.schimke.composeai.rcplayer.editstream.RcWireIndex
import io.ktor.client.HttpClient
import io.ktor.client.engine.cio.CIO as ClientCIO
import io.ktor.client.plugins.websocket.WebSockets as ClientWebSockets
import io.ktor.client.plugins.websocket.webSocket
import io.ktor.client.request.header
import io.ktor.http.ContentType
import io.ktor.http.HttpHeaders
import io.ktor.http.HttpStatusCode
import io.ktor.network.selector.SelectorManager
import io.ktor.network.sockets.InetSocketAddress
import io.ktor.network.sockets.Socket
import io.ktor.network.sockets.SocketAddress
import io.ktor.network.sockets.UnixSocketAddress
import io.ktor.network.sockets.aSocket
import io.ktor.network.sockets.openReadChannel
import io.ktor.network.sockets.openWriteChannel
import io.ktor.server.application.install
import io.ktor.server.cio.CIO
import io.ktor.server.engine.applicationEnvironment
import io.ktor.server.engine.connector
import io.ktor.server.engine.embeddedServer
import io.ktor.server.request.queryString
import io.ktor.server.response.respond
import io.ktor.server.response.respondBytes
import io.ktor.server.routing.get
import io.ktor.server.routing.routing
import io.ktor.server.websocket.DefaultWebSocketServerSession
import io.ktor.server.websocket.WebSockets
import io.ktor.server.websocket.webSocket
import io.ktor.util.logging.Logger
import io.ktor.utils.io.readAvailable
import io.ktor.utils.io.writeFully
import io.ktor.websocket.CloseReason
import io.ktor.websocket.Frame
import io.ktor.websocket.close
import io.ktor.websocket.readBytes
import kotlin.coroutines.cancellation.CancellationException
import kotlin.time.TimeSource
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.channels.BufferOverflow
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.channels.ChannelResult
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.buffer
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.onSubscription
import kotlinx.coroutines.flow.takeWhile
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.selects.onTimeout
import kotlinx.coroutines.selects.select
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withTimeoutOrNull

internal val RCSOCAT =
  Tool(
    "rcsocat",
    "socat",
    "connect a document or stream to anything that shows, serves or keeps one",
    """
    usage: rcsocat [-v1] FROM TO

      -v  say on standard error what passes: each version, and each tap coming back
      -1  stop serving once the first player to connect has left

    Versions go from FROM to TO, and what a person does in a player comes back the other way.

    FROM
      card.rc              the document
      WATCH:card.rc        the document, and each new version when the file is saved
      demo.rcrec           a recording, played at the speed it was made once someone is there
      ws://HOST/PATH       a live server, followed as a player would
      TCP:HOST:PORT        a stream over TCP      UNIX:PATH   over a Unix socket
      -                    standard input: a stream, or documents one after another, such as
                           a loop makes: each is the next version

    TO
      WS-LISTEN:PORT       serve players at ws://127.0.0.1:PORT/ and the newest document over HTTP
      TCP-LISTEN:PORT      serve the stream to anyone who connects      UNIX-LISTEN:PATH
      session.rcrec        record every version       now.rc   keep the newest, each time whole
      TCP:HOST:PORT  UNIX:PATH                        connect, and send
      -                    the stream, to standard output

    Options follow an address after commas: bind=0.0.0.0 to serve other machines, path=/card for
    WS-LISTEN, speed=4 (or 0, no waiting) and track=2 for a recording. A stream over TCP, a Unix
    socket or a pipe is the bytes of a recording, so nc and cat can carry one. With -1, whoever
    closes its sending side has left.
    """,
  ) { args ->
    val options = Options.parse("v1", args)
    if (options.operands.size != 2) fail("two addresses: from, and to")
    val from = Endpoint.parse(options.operands[0])
    val to = Endpoint.parse(options.operands[1])
    connect(from, to, verbose = 'v' in options, once = '1' in options)
    0
  }

/** `KIND:where,option=value`, or a file's name, or `-`. */
internal class Endpoint(
  val kind: String,
  val where: String,
  private val options: Map<String, String>,
) {
  operator fun get(option: String): String? = options[option]

  val port: Int
    get() =
      where.substringAfterLast(':').toIntOrNull()?.takeIf { it in 0..65535 }
        ?: fail("$kind:$where has no port")

  val host: String
    get() = where.substringBeforeLast(':', "").removeSurrounding("[", "]").ifEmpty { "127.0.0.1" }

  /** What an address is, for messages. */
  override fun toString() =
    if (kind == "FILE") where else if (kind == "WS") where else "$kind:$where"

  companion object {
    private val KINDS =
      setOf("FILE", "WATCH", "TCP", "TCP-LISTEN", "UNIX", "UNIX-LISTEN", "WS-LISTEN")
    private val OPTIONS = setOf("bind", "path", "speed", "track")

    fun parse(text: String): Endpoint {
      // Only a known option after a comma is one: a file's name or a query may have commas.
      val parts = text.split(',')
      val given = parts.drop(1).takeLastWhile { it.substringBefore('=') in OPTIONS && '=' in it }
      val address = parts.dropLast(given.size).joinToString(",")
      val options = given.associate { it.substringBefore('=') to it.substringAfter('=') }
      val kind = address.substringBefore(':', "").uppercase()
      return when {
        address == "-" -> Endpoint("-", "-", options)
        kind == "WS" && address.startsWith("//", 3) -> Endpoint("WS", address, options)
        kind == "WSS" ->
          fail("wss:// is not supported yet: put a TLS proxy in front, such as stunnel")
        kind in KINDS -> Endpoint(kind, address.substringAfter(':'), options)
        else -> Endpoint("FILE", address, options)
      }
    }
  }
}

/** Where blocking reads run, so that they hold up nothing else. */
internal expect val blocking: CoroutineDispatcher

/** The server logs to standard output, which is not a tool's place for it: this says nothing. */
internal expect val quiet: Logger

/** Undoes the server's own handling of Ctrl-C, which would stop the server but not the tool. */
internal expect fun letSignalsStop()

/** Removes the socket at [path], which outlives the process that listened on it; no other file. */
internal expect fun removeSocket(path: String)

/** One version of the document, at [micros] from the stream's start. */
internal class Version(val number: Int, val micros: Long, val index: RcWireIndex)

/** What is passing between the two addresses. */
internal class Relay(private val io: Io, private val verbose: Boolean, val live: Boolean) {
  private val started = TimeSource.Monotonic.markNow()
  /** The newest version, for a player that comes late. */
  val latest = MutableStateFlow<Version?>(null)

  private val passing = MutableSharedFlow<Version?>(replay = 1, extraBufferCapacity = 256)

  /** Every version from the newest on, ending when there are no more. */
  val versions: Flow<Version> = flow {
    var last = 0
    passing
      // Whoever comes after the end still gets the last version.
      .onSubscription {
        latest.value?.let { emit(it) }
        watched.complete(Unit)
      }
      .takeWhile { it != null }
      .collect { version ->
        if (version!!.number > last) emit(version)
        last = maxOf(last, version.number)
      }
  }

  /** Done once somebody is there to see it, so that a recording is not played to nobody. */
  val watched = CompletableDeferred<Unit>()

  /** What people did, for the source; dropped when it takes nothing. */
  val events = MutableSharedFlow<RcStreamEvent>(extraBufferCapacity = 64)

  val now: Long
    get() = started.elapsedNow().inWholeMicroseconds

  suspend fun version(bytes: ByteArray, micros: Long? = null) {
    val before = latest.value
    val index =
      try {
        RcWireIndex.of(bytes)
      } catch (e: RuntimeException) {
        say("not a document, kept the one before: ${e.message}")
        return
      }
    if (before?.index?.contentHash64 == index.contentHash64) return
    val version =
      Version((before?.number ?: 0) + 1, maxOf(micros ?: now, before?.micros ?: 0), index)
    latest.value = version
    passing.emit(version)
    say("> version ${version.number}, ${bytes.size} bytes")
  }

  suspend fun event(event: RcStreamEvent) {
    say("< $event")
    events.emit(event)
  }

  /** Until when the last version is shown, once there are no more; versions have the same clock. */
  var until = 0L

  suspend fun end() = passing.emit(null)

  /** For `-v`. */
  fun say(text: String) {
    if (verbose) tell(text)
  }

  /** For everyone: something they are waiting to know. */
  fun tell(text: String) = io.error("rcsocat: ${seconds(now)} $text\n")
}

internal fun Io.connect(from: Endpoint, to: Endpoint, verbose: Boolean, once: Boolean) {
  val io = this
  if (to.kind == "-" && terminal) fail("not writing a stream to a terminal: pipe it into rccat")
  // Before the other side is opened, which may be the same file, and is emptied.
  val whole =
    if (from.kind != "FILE") null else readFile(from.where) ?: fail("${from.where}: cannot be read")
  try {
    runBlocking {
      val relay = Relay(io, verbose, live = from.kind != "FILE")
      val sinkReady = CompletableDeferred<Unit>()
      val sink = launch { io.serve(to, relay, once, sinkReady) }
      sinkReady.await()
      val source = launch {
        if (whole == null) io.follow(from, relay) else followFile(from, relay, whole)
        relay.end()
      }
      // A sink that listens goes on serving the last version; another is done when its source is.
      sink.join()
      source.cancelAndJoin()
    }
  } catch (e: ToolFailure) {
    throw e
  } catch (e: CancellationException) {
    throw e
  } catch (e: Exception) {
    fail(e.message ?: e::class.simpleName ?: "it failed")
  }
}

private suspend fun followFile(from: Endpoint, relay: Relay, bytes: ByteArray) {
  val whole = Channel<ByteArray>(1)
  whole.send(bytes)
  whole.close()
  followBytes(from, relay, paced = isRecording(bytes), whole)
}

private suspend fun Io.follow(from: Endpoint, relay: Relay) {
  when (from.kind) {
    "-" -> followBytes(from, relay, paced = from["speed"] != null, standardInput())
    "WATCH" -> {
      var last: ByteArray? = null
      if (readFile(from.where) == null) relay.tell("waiting for ${from.where}")
      while (true) {
        val bytes = readFile(from.where)
        // An editor may write in place, so a file is taken once it has stopped changing.
        if (bytes != null && last?.contentEquals(bytes) != true) {
          last = bytes
        } else if (bytes != null && bytes.isNotEmpty()) relay.version(bytes)
        delay(100)
      }
    }
    "WS" -> followSocket(from, relay)
    "TCP",
    "UNIX" ->
      withSocket(from) { socket ->
        val input = socket.openReadChannel()
        val chunks = Channel<ByteArray>(16)
        coroutineScope {
          val reading = launch {
            val buffer = ByteArray(1 shl 16)
            while (true) {
              val count = input.readAvailable(buffer)
              if (count < 0) break
              if (count > 0) chunks.send(buffer.copyOf(count))
            }
            chunks.close()
          }
          followBytes(from, relay, paced = false, chunks)
          // The stream may end before the connection does.
          reading.cancel()
        }
      }
    else -> fail("${from.kind} is where a stream goes, not where one comes from")
  }
}

private fun Io.standardInput(): Channel<ByteArray> {
  val chunks = Channel<ByteArray>(16)
  // Not a child of the relay: a read that waits cannot be cancelled, and ends with the process.
  CoroutineScope(blocking).launch {
    try {
      while (true) chunks.send(read() ?: break)
      chunks.close()
    } catch (e: Exception) {
      chunks.close(e)
    }
  }
  return chunks
}

/** Follows whole documents that come one after another, each a version after the one before. */
@OptIn(ExperimentalCoroutinesApi::class)
private suspend fun followDocuments(
  from: Endpoint,
  relay: Relay,
  first: ByteArray,
  chunks: Channel<ByteArray>,
) {
  val reader = DocumentReader()
  reader.take(first).forEach { relay.version(it) }
  while (true) {
    // The last one is whole when nothing more of it comes. Were that wrong, the rest replaces it.
    val quiet: ChannelResult<ByteArray>? = select {
      chunks.onReceiveCatching { it }
      onTimeout(QUIET_MILLIS) { null }
    }
    if (quiet == null) reader.settled()?.let { relay.version(it) }
    val next = quiet ?: chunks.receiveCatching()
    next.exceptionOrNull()?.let { throw it }
    reader.take(next.getOrNull() ?: break).forEach { relay.version(it) }
  }
  val last = reader.rest()
  if (relay.latest.value == null) decode(from.where, last)
  relay.version(last)
  if (from.kind != "FILE") relay.until = relay.now
}

private const val QUIET_MILLIS = 200L

/** Follows a stream's bytes, or, where they do not start as one, the documents they are. */
private suspend fun followBytes(
  from: Endpoint,
  relay: Relay,
  paced: Boolean,
  chunks: Channel<ByteArray>,
) {
  val speed =
    from["speed"]?.let {
      it.toDoubleOrNull()?.takeIf { s -> s >= 0 } ?: fail("speed=$it is not a speed")
    } ?: 1.0
  val asked = from["track"]?.let { it.toIntOrNull() ?: fail("track=$it is not a track") }
  val head = ArrayList<ByteArray>()
  val magic = RcStreamRecordingFormat.MAGIC
  while (head.sumOf { it.size } < magic.size) head += chunks.receiveCatching().getOrNull() ?: break
  val first = joined(head)
  if (!isRecording(first)) {
    followDocuments(from, relay, first, chunks)
    return
  }
  val records = RecordReader()
  val receiver = RcStreamReceiver()
  var track = asked
  if (paced) relay.watched.await()
  val start = relay.now
  fun time(micros: Long) = if (speed > 0) (micros / speed).toLong() else micros
  suspend fun await(micros: Long) {
    if (paced && speed > 0) delay(((start + time(micros) - relay.now) / 1000).coerceAtLeast(0))
  }
  suspend fun take(bytes: ByteArray): Boolean {
    for (record in records.take(bytes)) {
      val message = record.message as? RcStreamMessage.Downstream ?: continue
      if (track == null) track = record.track
      if (record.track != track) continue
      await(record.micros)
      val update = receiver.receive(message)
      update.version?.let { relay.version(it.bytes, time(record.micros)) }
      relay.until = time(record.micros)
      if (update.ended) return false
    }
    relay.until = time(records.micros)
    if (records.finished) await(records.micros)
    return !records.finished
  }
  if (!take(first)) return
  for (chunk in chunks) if (!take(chunk)) return
  if (records.left > 0) relay.tell("the stream was cut off; the last whole version stands")
}

private suspend fun followSocket(from: Endpoint, relay: Relay) {
  val client = HttpClient(ClientCIO) { install(ClientWebSockets) }
  try {
    client.webSocket(
      from.where,
      request = { header(HttpHeaders.SecWebSocketProtocol, SUBPROTOCOL) },
    ) {
      val receiver = RcStreamReceiver()
      val back = launch {
        relay.events.collect {
          outgoing.send(Frame.Binary(true, RcStreamMessage.Event(it).encode()))
        }
      }
      for (frame in incoming) {
        if (frame !is Frame.Binary) continue
        val message = RcStreamMessage.decodeDownstream(frame.readBytes()) ?: continue
        val update = receiver.receive(message)
        update.upstream.forEach { outgoing.send(Frame.Binary(true, it.encode())) }
        update.version?.let { relay.version(it.bytes) }
        receiver.ack(update)?.let { outgoing.send(Frame.Binary(true, it.encode())) }
        if (update.ended) break
      }
      relay.until = relay.now
      back.cancelAndJoin()
    }
  } finally {
    client.close()
  }
}

private const val SUBPROTOCOL = "rc-stream.1"

private suspend fun Io.serve(
  to: Endpoint,
  relay: Relay,
  once: Boolean,
  ready: CompletableDeferred<Unit>,
) {
  when (to.kind) {
    "-" -> {
      ready.complete(Unit)
      record(relay) { write(it) }
    }
    "FILE" -> {
      if (to.where.endsWith(".rcrec")) {
        writeFile(to.where, ByteArray(0))
        ready.complete(Unit)
        record(relay) { appendFile(to.where, it) }
      } else {
        ready.complete(Unit)
        relay.versions.collect { writeFile(to.where, it.index.bytes) }
      }
    }
    "WS-LISTEN" -> serveSockets(to, relay, once, ready)
    "TCP-LISTEN",
    "UNIX-LISTEN" -> {
      if (to.kind == "UNIX-LISTEN") removeSocket(to.where)
      val selector = SelectorManager(blocking)
      val server = aSocket(selector).tcp().bind(to.socketAddress())
      ready.complete(Unit)
      // Port 0 is any free one, so what matters is the one it got.
      val port = (server.localAddress as? InetSocketAddress)?.port
      relay.tell("listening on ${if (port == null) "$to" else "TCP-LISTEN:$port"}")
      coroutineScope {
        while (true) {
          val socket = server.accept()
          relay.say("+ someone connected")
          val serving = launch { send(socket, relay, untilLeft = once && relay.live) }
          if (once) {
            serving.join()
            break
          }
        }
      }
      server.close()
      selector.close()
      if (to.kind == "UNIX-LISTEN") removeSocket(to.where)
    }
    "TCP",
    "UNIX" ->
      withSocket(to) {
        ready.complete(Unit)
        send(it, relay)
      }
    else -> fail("${to.kind} is where a stream comes from, not where one goes")
  }
}

private fun Endpoint.socketAddress(): SocketAddress =
  if (kind.startsWith("UNIX")) UnixSocketAddress(where)
  else InetSocketAddress(this["bind"] ?: host, port)

private suspend fun withSocket(address: Endpoint, block: suspend (Socket) -> Unit) {
  val selector = SelectorManager(blocking)
  try {
    val socket = aSocket(selector).tcp().connect(address.socketAddress())
    try {
      block(socket)
    } finally {
      socket.close()
    }
  } finally {
    selector.close()
  }
}

/**
 * Sends the stream to one connection, until it ends or the other side goes away. That shows when a
 * version cannot be written; [untilLeft] also takes the other side closing its end for it, however
 * long the next version is in coming. Without it, one that only has nothing to say is still served.
 */
private suspend fun send(socket: Socket, relay: Relay, untilLeft: Boolean = false) {
  try {
    val output = socket.openWriteChannel()
    // One that reads too slowly misses versions, rather than holding up everyone else.
    // From a file nothing is missed, since a file can wait.
    val versions =
      if (relay.live) relay.versions.buffer(64, BufferOverflow.DROP_OLDEST) else relay.versions
    coroutineScope {
      val sending = launch {
        record(relay, versions) {
          output.writeFully(it)
          output.flush()
        }
        output.flushAndClose()
      }
      val leaving = launch {
        if (!untilLeft) return@launch
        socket.awaitClosed()
        relay.say("- it went away")
        sending.cancel()
      }
      sending.join()
      leaving.cancel()
    }
  } catch (e: CancellationException) {
    throw e
  } catch (e: Exception) {
    relay.say("- it went away")
  } finally {
    socket.close()
  }
}

/** Waits until the other side closes its end; what it says until then means nothing here. */
private suspend fun Socket.awaitClosed() {
  val input = openReadChannel()
  val ignored = ByteArray(1024)
  try {
    while (input.readAvailable(ignored) >= 0) {
      // Nothing to do with it.
    }
  } catch (e: CancellationException) {
    throw e
  } catch (_: Exception) {
    // It broke off, which is leaving too.
  }
}

/** Writes every version as a recording, each as soon as it comes. */
private suspend fun record(
  relay: Relay,
  versions: Flow<Version> = relay.versions,
  write: suspend (ByteArray) -> Unit,
) {
  val pending = ArrayList<ByteArray>()
  val recorder =
    RcStreamRecorder(pending::add, mapOf(RcStreamRecordingFormat.META_SOURCE to "rcsocat"))
  suspend fun flush() {
    val bytes = joined(pending)
    pending.clear()
    write(bytes)
  }
  flush()
  var track: RcStreamRecorder.Track? = null
  var start = 0L
  var last = 0L
  versions.collect { version ->
    // A recording starts with what it shows first, however long after the relay that was.
    if (track == null) start = version.micros
    last = version.micros - start
    val to = track ?: recorder.track(last).also { track = it }
    to.version(last, version.index.bytes)
    flush()
  }
  recorder.finish(maxOf(last, relay.until - start))
  flush()
}

private suspend fun serveSockets(
  to: Endpoint,
  relay: Relay,
  once: Boolean,
  ready: CompletableDeferred<Unit>,
) = coroutineScope {
  val path = to["path"] ?: "/"
  val source = RcStreamSource()
  val lock = Mutex()
  val left = CompletableDeferred<Unit>()
  var players = 0
  val ticks = MutableStateFlow(0)
  val updates = launch {
    relay.latest.collect { version ->
      if (version != null) lock.withLock { source.update(version.index) }
      ticks.value = version?.number ?: 0
    }
  }
  suspend fun DefaultWebSocketServerSession.play() {
    relay.watched.complete(Unit)
    relay.say(
      "+ a player connected, asking for ${call.request.queryString().ifEmpty { "no size" }}",
    )
    val oneWay = call.request.queryParameters["oneWay"] == "1"
    val (sender, isFirst) = lock.withLock { source.connect(oneWay) to (players++ == 0) }
    suspend fun send(messages: List<RcStreamMessage.Downstream>) = messages.forEach {
      outgoing.send(Frame.Binary(true, it.encode()))
    }
    try {
      send(lock.withLock { sender.start() })
      val following = launch { ticks.collect { send(lock.withLock { sender.pending() }) } }
      for (frame in incoming) {
        if (frame !is Frame.Binary) continue
        when (val message = RcStreamMessage.decodeUpstream(frame.readBytes())) {
          null -> {}
          is RcStreamMessage.Event -> relay.event(message.event)
          else -> send(lock.withLock { sender.onUpstream(message) })
        }
      }
      following.cancelAndJoin()
      close(CloseReason(CloseReason.Codes.NORMAL, ""))
    } finally {
      lock.withLock { sender.close() }
      relay.say("- a player left")
      if (isFirst) left.complete(Unit)
    }
  }
  val server =
    embeddedServer(
      CIO,
      environment = applicationEnvironment { log = quiet },
      configure = {
        connector {
          port = to.port
          host = to["bind"] ?: to.host
        }
      },
    ) {
      install(WebSockets)
      routing {
        get(path) {
          relay.watched.complete(Unit)
          val newest = withTimeoutOrNull(1000) { relay.latest.filterNotNull().first() }
          if (newest == null) call.respond(HttpStatusCode.NotFound)
          else call.respondBytes(newest.index.bytes, ContentType.Application.OctetStream)
        }
        webSocket(path, protocol = SUBPROTOCOL) { play() }
        webSocket(path) { play() }
      }
    }
  server.start(wait = false)
  letSignalsStop()
  val port = server.engine.resolvedConnectors().first().port
  ready.complete(Unit)
  relay.tell("serving ws://${to["bind"] ?: to.host}:$port$path")
  if (once) left.await() else awaitCancellation()
  server.stop(0, 500)
  updates.cancelAndJoin()
}
