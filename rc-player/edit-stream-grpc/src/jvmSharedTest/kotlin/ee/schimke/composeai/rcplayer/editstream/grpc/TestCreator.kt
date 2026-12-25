package ee.schimke.composeai.rcplayer.editstream.grpc

import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage
import ee.schimke.composeai.rcplayer.editstream.RcStreamSender
import ee.schimke.composeai.rcplayer.editstream.RcStreamSource
import ee.schimke.composeai.rcplayer.editstream.RcWireIndex
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcDrawText
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.channelFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

/** [rows] labelled rows and a clock: a document for the creator to publish. */
fun screen(rows: Int, clock: String = "10:41"): ByteArray {
  val operations = ArrayList<RcOperation>()
  var id = 42
  fun label(text: String, y: Float) {
    operations += RcTextData(id, text)
    operations +=
      RcDrawText(
        id,
        0,
        text.length,
        0,
        text.length,
        RcFloatWord.literal(0f),
        RcFloatWord.literal(y),
        false,
      )
    id++
  }
  for (row in 0 until rows) label("Row $row", 10f * row)
  label(clock, 500f)
  return RcDocumentCodec.encode(RcDocument(RcHeader(RcVersion(1, 1, 0)), operations))
}

/**
 * A creator with no Compose: an [RcStreamSource] driven from one thread, with a sender per
 * connected player, as `RcDocumentHost` drives its own.
 */
class TestCreator {
  private val thread = Dispatchers.Default.limitedParallelism(1)
  val source = RcStreamSource()
  private val wakes = HashMap<RcStreamSender, Channel<Unit>>()
  @Volatile var connections = 0
  @Volatile var documents = 0
  @Volatile var changesets = 0
  /** The content hash of the last version a player acknowledged, once its sender has read it. */
  @Volatile private var acknowledged = 0L

  suspend fun publish(document: ByteArray) =
    withContext(thread) {
      if (source.update(RcWireIndex.of(document))) wakes.values.forEach { it.trySend(Unit) }
    }

  /**
   * Waits until a player has acknowledged [document]. A stream that ends sooner sends its last
   * version again, whole, because it can't know that the player holds it.
   */
  suspend fun awaitAcknowledged(document: ByteArray) {
    val hash = RcWireIndex.of(document).contentHash64
    while (acknowledged != hash) delay(5)
  }

  suspend fun close() =
    withContext(thread) {
      source.end()
      wakes.values.forEach { it.trySend(Unit) }
    }

  /** One player's messages; with [dropAfter], the connection drops after that many versions. */
  fun connect(
    upstream: Flow<RcStreamMessage.Upstream>,
    dropAfter: Int? = null,
  ): Flow<RcStreamMessage.Downstream> = channelFlow {
    connections++
    val wake = Channel<Unit>(Channel.CONFLATED)
    val sender = withContext(thread) { source.connect().also { wakes[it] = wake } }
    val outbound = Mutex()
    var versions = 0
    // Made and sent under one lock, so messages leave in the order the sender numbered them.
    suspend fun deliver(messages: () -> List<RcStreamMessage.Downstream>): Boolean =
      outbound.withLock {
        val batch = withContext(thread) { messages() }
        batch.forEach { send(it) }
        documents += batch.count { it is RcStreamMessage.Document }
        changesets += batch.count { it is RcStreamMessage.Changeset }
        versions += batch.count {
          it is RcStreamMessage.Document || it is RcStreamMessage.Changeset
        }
        batch.none { it is RcStreamMessage.End } && (dropAfter == null || versions < dropAfter)
      }
    try {
      val reader = launch {
        upstream.collect { message ->
          if (!deliver { sender.onUpstream(message) }) wake.close()
          if (message is RcStreamMessage.Ack) acknowledged = message.version
        }
      }
      if (deliver { sender.start() }) {
        for (signal in wake) if (!deliver { sender.pending() }) break
      }
      reader.cancel()
    } finally {
      withContext(NonCancellable + thread) {
        wakes.remove(sender)
        sender.close()
      }
    }
  }
}
