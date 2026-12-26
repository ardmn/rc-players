package ee.schimke.composeai.rcdata.compose

import androidx.compose.runtime.Composable
import androidx.compose.runtime.Stable
import androidx.compose.ui.Modifier
import ee.schimke.composeai.rcdata.ExperimentalRcStructuredData
import ee.schimke.composeai.rcdata.RcDataBinder
import ee.schimke.composeai.rcdata.RcDataEvent
import ee.schimke.composeai.rcdata.RcDataFormat
import ee.schimke.composeai.rcdata.RcDataNode
import ee.schimke.composeai.rcdata.RcDataScalar
import ee.schimke.composeai.rcplayer.compose.RcComposePlayer
import ee.schimke.composeai.rcplayer.compose.RcLiveDocument
import ee.schimke.composeai.rcplayer.compose.RcPlayerTheme
import ee.schimke.composeai.rcplayer.editstream.RcChangeset
import ee.schimke.composeai.rcplayer.editstream.RcWireIndex
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.runtime.RcHostActionValue
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent

/**
 * A document that uses `RcStructuredData`'s operations, and the data it shows. Hand it to
 * [RcDataPlayer] and call [update] with each new value: everything the document reads from it
 * changes, and what it does not keeps its state.
 */
@Stable
@ExperimentalRcStructuredData
public class RcDataDocument(
  bytes: ByteArray,
  data: Map<String, ByteArray> = emptyMap(),
  formats: List<RcDataFormat> = RcDataBinder.Formats,
) {
  private val binder =
    RcDataBinder(RcDataBinder.decode(bytes), formats).also {
      data.forEach { (source, value) -> it.update(source, value) }
    }
  private var index = RcWireIndex.of(RcDocumentCodec.encode(binder.bind()))

  internal val live = RcLiveDocument(index.bytes)

  /** The plain document now playing. Treat the array as read-only. */
  public val bound: ByteArray
    get() = live.bytes

  /** The current value of [source], with the document's own writes. */
  public fun data(source: String): RcDataNode? = binder.data(source)

  /** Replaces the value of [source] by [bytes], in the format the document declares for it. */
  public fun update(source: String, bytes: ByteArray) {
    binder.update(source, bytes)
    show()
  }

  public fun update(source: String, data: RcDataNode?) {
    binder.update(source, data)
    show()
  }

  private fun show() {
    val next = RcWireIndex.of(RcDocumentCodec.encode(binder.bind()))
    // The binder keeps every id's meaning, so none is looked for elsewhere.
    live.applyChangeset(RcChangeset.derive(index, next, remap = false))
    index = next
  }

  /** What [event] did to the data, or null when it is an ordinary event. */
  internal fun handle(event: RcPlayerEvent.HostNamedAction): RcDataEvent? {
    val value =
      when (val value = event.value) {
        is RcHostActionValue.TextValue -> RcDataScalar.Text(value.value)
        is RcHostActionValue.IntegerValue -> RcDataScalar.Integer(value.value)
        is RcHostActionValue.FloatValue -> RcDataScalar.Float(value.value)
        else -> null
      }
    return binder.event(event.name, value)?.also { if (it is RcDataEvent.Write) show() }
  }
}

/**
 * Plays [document]: [RcComposePlayer], for a document that uses structured data operations. This is
 * the opt-in: [RcComposePlayer] itself refuses such a document.
 *
 * [onDataEvent] hears what the document did with its data: a value it wrote, which is already shown
 * and in [RcDataDocument.data], or a part of the data it called the host with. [onEvent] hears
 * every other event.
 */
@Composable
@ExperimentalRcStructuredData
public fun RcDataPlayer(
  document: RcDataDocument,
  modifier: Modifier = Modifier,
  theme: RcPlayerTheme = RcPlayerTheme.System,
  onEvent: (RcPlayerEvent) -> Unit = {},
  onDataEvent: (RcDataEvent) -> Unit = {},
) {
  RcComposePlayer(
    document.live,
    modifier,
    theme,
    onEvent = { event ->
      val data = (event as? RcPlayerEvent.HostNamedAction)?.let(document::handle)
      if (data != null) onDataEvent(data) else onEvent(event)
    },
  )
}
