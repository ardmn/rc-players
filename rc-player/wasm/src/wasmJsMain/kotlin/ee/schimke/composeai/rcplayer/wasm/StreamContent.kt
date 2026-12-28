package ee.schimke.composeai.rcplayer.wasm

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.ImageBitmap
import ee.schimke.composeai.rcplayer.compose.ExperimentalRcPlayerApi
import ee.schimke.composeai.rcplayer.compose.LocalRcImageLoader
import ee.schimke.composeai.rcplayer.compose.RcImageLoader
import ee.schimke.composeai.rcplayer.compose.RcPlayerTheme
import ee.schimke.composeai.rcplayer.compose.RcStreamPlayer
import ee.schimke.composeai.rcplayer.compose.RcTypefaceLoader
import ee.schimke.composeai.rcplayer.compose.rememberCoilRcImageLoader
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage
import ee.schimke.composeai.rcplayer.protocol.RcBitmapData
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.withTimeout

/** A JavaScript `Uint8Array`: how a socket's frames cross into the player. */
private external class Uint8Array : JsAny {
  val length: Int
}

private external class WebSocket : JsAny

private fun newUint8Array(length: Int): Uint8Array = js("new Uint8Array(length)")

private fun byteAt(array: Uint8Array, index: Int): Byte = js("array[index]")

private fun setByte(array: Uint8Array, index: Int, value: Byte): Unit = js("array[index] = value")

private fun Uint8Array.toByteArray(): ByteArray = ByteArray(length) { byteAt(this, it) }

private fun ByteArray.toUint8Array(): Uint8Array {
  val out = newUint8Array(size)
  for (i in indices) setByte(out, i, this[i])
  return out
}

private fun openSocket(
  url: String,
  onFrame: (Uint8Array) -> Unit,
  onClose: (Int) -> Unit,
): WebSocket =
  js(
    """{
      var ws = new WebSocket(url);
      ws.binaryType = 'arraybuffer';
      ws.onmessage = function (e) {
        if (e.data instanceof ArrayBuffer) onFrame(new Uint8Array(e.data));
      };
      ws.onclose = function (e) { onClose(e.code); };
      return ws;
    }""",
  )

private fun send(socket: WebSocket, frame: Uint8Array): Unit =
  js("{ if (socket.readyState === 1) socket.send(frame); }")

/**
 * What the stream has done, for a page that measures it: `window.rcPlayerStream` counts the
 * documents and changesets that came, their bytes, and each version drawn (`drawn`, with the time
 * of the latest in `drawnAt`, `performance.now()`).
 */
private fun publishStreamStats(): Unit =
  js(
    """window.rcPlayerStream = { documents: 0, changesets: 0, bytes: 0, drawn: 0, drawnAt: 0,
      ended: -1, errors: 0 }""",
  )

private fun countFrame(first: Int, size: Int): Unit =
  js(
    """{
      var s = window.rcPlayerStream;
      if (first === 2) s.documents++; else if (first === 3) s.changesets++;
      s.bytes += size;
    }""",
  )

private fun countDrawn(): Unit =
  js("{ var s = window.rcPlayerStream; s.drawn++; s.drawnAt = performance.now(); }")

private fun countEnded(reason: Int): Unit = js("{ window.rcPlayerStream.ended = reason; }")

private fun countError(): Unit = js("{ window.rcPlayerStream.errors++; }")

/**
 * `?stream=<ws url>`: plays an RC stream (docs/design/RC_STREAM.md) from a WebSocket whose binary
 * frames are the stream's messages, both ways, rather than a document. Each version is shown with
 * what it shares with the one before carried over ([RcStreamPlayer]), so a changeset rebuilds only
 * the groups it wrote. The creator pushes new versions as it has them (android-simulator's service
 * does, for a device's screen): the player sends only the stream's own upstream on the socket.
 */
@OptIn(ExperimentalRcPlayerApi::class)
@Composable
internal fun StreamContent(url: String, theme: RcPlayerTheme) {
  var typefaces by remember { mutableStateOf<RcTypefaceLoader?>(null) }
  LaunchedEffect(Unit) {
    typefaces =
      runCatching { withTimeout(8_000) { loadHostTypefaces() } }.getOrNull()
        ?: RcTypefaceLoader.Default
  }
  val downstream = remember { Channel<RcStreamMessage.Downstream>(Channel.UNLIMITED) }
  val socket = remember {
    publishStreamStats()
    openSocket(
      url,
      onFrame = { frame ->
        val bytes = frame.toByteArray()
        if (bytes.isNotEmpty()) countFrame(bytes[0].toInt(), bytes.size)
        val message = runCatching { RcStreamMessage.decodeDownstream(bytes) }.getOrNull()
        if (message == null) countError() else downstream.trySend(message)
      },
      onClose = { downstream.close() },
    )
  }
  val flow = remember { downstream.receiveAsFlow() }
  val coil = rememberCoilRcImageLoader()
  val images = remember(coil, url) { RelativeUrlImageLoader(coil, httpBase(url)) }
  val loader = typefaces ?: return
  CompositionLocalProvider(LocalRcImageLoader provides images) {
    RcStreamPlayer(
      flow,
      onUpstream = { message ->
        if (message is RcStreamMessage.Ack) countDrawn()
        send(socket, message.encode().toUint8Array())
      },
      extensions = playerExtensions,
      modifier = Modifier.fillMaxSize(),
      theme = theme,
      onEvent = ::postPlayerEvent,
      typefaces = loader,
      customComponents = inputComponents,
      onEnd = ::countEnded,
    )
  }
}

/**
 * A stream's URL images may be relative to the creator (android-simulator's service writes
 * `/simulator/api/…` paths), as a page's would be to the page. Coil reads a URL without a scheme as
 * a file path, which a browser cannot load, so each is resolved against the stream's own address,
 * as `http(s)`, before Coil sees it. Absolute URLs pass through unchanged.
 */
private class RelativeUrlImageLoader(
  private val delegate: RcImageLoader,
  private val base: String,
) : RcImageLoader {
  override suspend fun load(bitmap: RcBitmapData): ImageBitmap? = delegate.load(resolve(bitmap))

  override fun cached(bitmap: RcBitmapData): ImageBitmap? = delegate.cached(resolve(bitmap))

  private fun resolve(bitmap: RcBitmapData): RcBitmapData {
    if (bitmap.encoding != RcBitmapData.ENCODING_URL) return bitmap
    val source = bitmap.data.decodeToString()
    if (source.isBlank() || SCHEME.containsMatchIn(source)) return bitmap
    val resolved = runCatching { resolveUrl(source, base) }.getOrNull() ?: return bitmap
    return bitmap.copy(data = resolved.encodeToByteArray())
  }

  private companion object {
    val SCHEME = Regex("^[A-Za-z][A-Za-z0-9+.-]*:")
  }
}

/** The stream's address as the `http(s)` origin its relative URLs belong to. */
private fun httpBase(url: String): String =
  url.replaceFirst(Regex("^ws", RegexOption.IGNORE_CASE), "http")

private fun resolveUrl(source: String, base: String): String = js("new URL(source, base).href")
