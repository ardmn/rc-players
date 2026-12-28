package ee.schimke.composeai.rccreation.bridge

import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.snapshots.Snapshot
import ee.schimke.composeai.rccreation.common.PngBytes
import ee.schimke.composeai.rccreation.common.RemoteDocumentWriter
import ee.schimke.composeai.rccreation.common.RemoteWriter
import ee.schimke.composeai.rccreation.compose.capture.RemoteCapturePlatform
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.capture.RemoteDocumentSession
import ee.schimke.composeai.rccreation.compose.capture.captureCommonRemoteDocument
import ee.schimke.composeai.rccreation.compose.capture.captureCommonRemoteDocumentInto
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.modifier.LocalKeyedComponentIds
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rcplayer.protocol.RcBitmapData
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcDrawBitmap
import ee.schimke.composeai.rcplayer.protocol.RcDrawBitmapScaled
import ee.schimke.composeai.rcplayer.protocol.RcImageLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertTrue

private const val DOCUMENT_WIDTH = 400
private const val DOCUMENT_HEIGHT = 800
private const val DENSITY_DPI = 160

internal val sessionDisplay =
  RemoteCreationDisplayInfo(DOCUMENT_WIDTH, DOCUMENT_HEIGHT, DENSITY_DPI)

internal fun newDocumentWriter() = RemoteDocumentWriter(DOCUMENT_WIDTH, DOCUMENT_HEIGHT)

internal enum class SessionKind(val title: String, val copies: Boolean) {
  RendersAll("a session", copies = false),
  CopiesUnchanged("a copying session", copies = true),
}

internal enum class CaptureWay(val title: String) {
  OneShot("a one-shot capture"),
  IntoWriter("a capture into a writer"),
  FirstRender("a session's first render"),
  SecondRender("a session's second render"),
  CopyingSecondRender("a copying session's second render"),
}

internal suspend fun capturePicture(
  way: CaptureWay,
  platform: RemoteCapturePlatform,
  picture: @Composable () -> Unit,
): ByteArray =
  when (way) {
    CaptureWay.OneShot ->
      captureCommonRemoteDocument(
        creationDisplayInfo = sessionDisplay,
        platform = platform,
        content = picture,
      )
    CaptureWay.IntoWriter -> {
      val writer = newDocumentWriter()
      captureCommonRemoteDocumentInto(
        writer = writer,
        creationDisplayInfo = sessionDisplay,
        platform = platform,
        content = picture,
      )
      writer.encodeToByteArray()
    }
    CaptureWay.FirstRender,
    CaptureWay.SecondRender,
    CaptureWay.CopyingSecondRender -> captureInSession(way, platform, picture)
  }

/** Renders [picture] beside a text that changes before a second render. */
private fun captureInSession(
  way: CaptureWay,
  platform: RemoteCapturePlatform,
  picture: @Composable () -> Unit,
): ByteArray {
  val label = mutableStateOf("one")
  var document = ByteArray(0)
  withSession(
    platform = platform,
    copies = way == CaptureWay.CopyingSecondRender,
    content = {
      RemoteColumn {
        key(0) { RemoteText(label.value.rs) }
        key(1) { RemoteColumn { picture() } }
      }
    },
  ) { live ->
    document = live.render()
    if (way != CaptureWay.FirstRender) {
      Snapshot.withMutableSnapshot { label.value = "two" }
      document = live.render()
    }
    if (way == CaptureWay.CopyingSecondRender) {
      assertTrue(live.reusedComponentCount > 0, "nothing copied")
    }
  }
  return document
}

/** Writes into [writer] and hands [record] each picture's file and size. */
internal class FileRecordingWriter(
  private val writer: RemoteWriter,
  private val record: (PngBytes, ImageSize) -> Unit,
) : RemoteWriter by writer {
  override fun addBitmapPng(png: PngBytes, width: Int, height: Int): Int {
    record(png, ImageSize(width, height))
    return writer.addBitmapPng(png, width, height)
  }
}

internal class BitmapSession(
  private val session: RemoteDocumentSession,
  private val composer: ManualRecomposer,
) {
  val reusedComponentCount: Int
    get() = session.reusedComponentCount

  var reuseUnchangedComponents: Boolean by session::reuseUnchangedComponents

  /** The document after every change made so far. */
  fun render(): ByteArray {
    composer.settle()
    return session.render(newDocumentWriter()).encodeToByteArray()
  }

  /** Renders into the writer that [wrap] makes of a document's. */
  fun renderInto(wrap: (RemoteWriter) -> RemoteWriter) {
    composer.settle()
    session.render(wrap(newDocumentWriter()))
  }
}

internal fun withSession(
  platform: RemoteCapturePlatform,
  copies: Boolean,
  content: @Composable () -> Unit,
  block: (BitmapSession) -> Unit,
) =
  ManualRecomposer().use { composer ->
    val session =
      RemoteDocumentSession(
        creationDisplayInfo = sessionDisplay,
        parent = composer.recomposer,
        platform = platform,
      )
    session.reuseUnchangedComponents = copies
    try {
      session.setContent {
        CompositionLocalProvider(LocalKeyedComponentIds provides true, content = content)
      }
      block(BitmapSession(session, composer))
    } finally {
      session.dispose()
    }
  }

internal class BothSessions(val whole: BitmapSession, val copying: BitmapSession) {
  /** Renders both, checks they wrote the same bytes, and returns the copying one's. */
  fun render(): ByteArray {
    val expected = whole.render()
    val actual = copying.render()
    assertContentEquals(expected, actual)
    return actual
  }
}

internal fun withBothSessions(
  platform: RemoteCapturePlatform,
  content: @Composable () -> Unit,
  block: (BothSessions) -> Unit,
) =
  withSession(platform = platform, copies = false, content = content) { whole ->
    withSession(platform = platform, copies = true, content = content) { copying ->
      block(BothSessions(whole, copying))
    }
  }

/** [document] shows the one picture, and otherwise what a one-shot capture of [content] does. */
internal suspend fun assertShowsAsOneShot(content: @Composable () -> Unit, document: ByteArray) {
  val encoder = SizeEncoder()
  val oneShot =
    captureCommonRemoteDocument(
      creationDisplayInfo = sessionDisplay,
      platform = encoder.platform,
    ) {
      CompositionLocalProvider(LocalKeyedComponentIds provides true, content = content)
    }

  assertPictures(document, listOf(encoder.pictureOf(photoSize)), drawings = drawingsIn(oneShot))
  assertEquals(operationsWithoutIds(oneShot), operationsWithoutIds(document))
}

private fun drawingsIn(document: ByteArray) =
  RcDocumentCodec.decode(document).operations.count {
    it is RcImageLayout || it is RcDrawBitmap || it is RcDrawBitmapScaled
  }

/** Each operation's kind, and its text or picture. Ids differ from one composition to another. */
private fun operationsWithoutIds(document: ByteArray) =
  RcDocumentCodec.decode(document).operations.map { operation ->
    when (operation) {
      is RcTextData -> operation.text
      is RcBitmapData -> operation.data.toList()
      else -> operation::class.simpleName
    }
  }
