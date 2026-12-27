package ee.schimke.composeai.rccreation.bridge

import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.ui.graphics.ImageBitmap
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.common.PngBytes
import ee.schimke.composeai.rccreation.common.RcRenderJournal
import ee.schimke.composeai.rccreation.common.RemoteDocumentWriter
import ee.schimke.composeai.rccreation.common.RemoteWriter
import ee.schimke.composeai.rccreation.compose.capture.ComposeUiCapturePlatform
import ee.schimke.composeai.rccreation.compose.capture.RemoteCapturePlatform
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.capture.RemoteDocumentSession
import ee.schimke.composeai.rccreation.compose.capture.RemoteImageBitmap as remoteBitmapOfPng
import ee.schimke.composeai.rccreation.compose.capture.RemotePngImage
import ee.schimke.composeai.rccreation.compose.capture.captureCommonRemoteDocument
import ee.schimke.composeai.rccreation.compose.capture.captureCommonRemoteDocumentInto
import ee.schimke.composeai.rccreation.compose.layout.RemoteCanvas
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteImage
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.modifier.LocalKeyedComponentIds
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxSize
import ee.schimke.composeai.rccreation.compose.state.MutableRemoteImageBitmap
import ee.schimke.composeai.rccreation.compose.state.RemoteImageBitmap
import ee.schimke.composeai.rccreation.compose.state.rememberNamedRemoteImageBitmap
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rcplayer.protocol.RcBitmapData
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcDrawBitmap
import ee.schimke.composeai.rcplayer.protocol.RcDrawBitmapScaled
import ee.schimke.composeai.rcplayer.protocol.RcImageLayout
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNotEquals
import kotlin.test.assertSame
import kotlin.test.assertTrue

private const val DOCUMENT_WIDTH = 400
private const val DOCUMENT_HEIGHT = 800
private const val DENSITY_DPI = 160
private const val PICTURE_NAME = "photo"
private const val LONG_PICTURE_BYTES = 120

private val photo = EmbeddedPicture(width = 8, height = 6, bytes = listOf<Byte>(1, 2, 3, 4))
private val badge = EmbeddedPicture(width = 12, height = 10, bytes = listOf<Byte>(9, 8, 7, 6))
private val display = RemoteCreationDisplayInfo(DOCUMENT_WIDTH, DOCUMENT_HEIGHT, DENSITY_DPI)

val RemoteDocumentSessionBitmapTest by
  testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    for (source in PictureSource.entries) {
      for (use in PictureUse.entries) {
        for (way in CaptureWay.entries) {
          test("${source.title} shown by ${use.title} is embedded by ${way.title}") {
            val encoder = FakeEncoder()
            val bitmap = encoder.bitmapOf(photo)
            val platform =
              if (source == PictureSource.Png) RemoteCapturePlatform.None else encoder.platform

            val document = capture(way, platform) { Show(source.remoteBitmap(bitmap), use) }

            val names = if (source == PictureSource.Named) listOf(PICTURE_NAME) else emptyList()
            assertPictures(document, listOf(photo), names)
          }
        }
      }
    }

    test("one picture drawn twice is embedded once") {
      val encoder = FakeEncoder()
      val bitmap = encoder.bitmapOf(photo)

      val document =
        captureCommonRemoteDocument(creationDisplayInfo = display, platform = encoder.platform) {
          RemoteColumn {
            Show(RemoteImageBitmap(bitmap), PictureUse.Image)
            Show(RemoteImageBitmap(bitmap), PictureUse.Canvas)
          }
        }

      assertPictures(document, listOf(photo), drawings = 2)
    }

    test("pictures that differ in any one byte are different bitmaps") {
      val picture = ByteArray(LONG_PICTURE_BYTES) { it.toByte() }
      val variants = picture.indices.map { at -> picture.copyOf().also { it[at] = -1 } }
      val writer = RemoteDocumentWriter(DOCUMENT_WIDTH, DOCUMENT_HEIGHT)

      val idsOfVariants = variants.map { writer.addBitmapPng(it, photo.width, photo.height) }
      val idsOfCopies = variants.map { writer.addBitmapPng(it.copyOf(), photo.width, photo.height) }

      assertEquals(variants.size, idsOfVariants.toSet().size)
      assertEquals(idsOfVariants, idsOfCopies)
    }

    for (changedByte in 0 until LONG_PICTURE_BYTES) {
      test("an array refilled with a picture that differs in byte $changedByte is another bitmap") {
        val png = ByteArray(LONG_PICTURE_BYTES) { it.toByte() }
        val writer = RemoteDocumentWriter(DOCUMENT_WIDTH, DOCUMENT_HEIGHT)

        val firstId = writer.addBitmapPng(png, photo.width, photo.height)
        png[changedByte] = -1
        val secondId = writer.addBitmapPng(png, photo.width, photo.height)

        assertNotEquals(firstId, secondId)
      }
    }

    test("a copied part keeps its picture's id after the array was refilled") {
      val journal = RcRenderJournal()
      fun newRender() =
        RemoteDocumentWriter(DOCUMENT_WIDTH, DOCUMENT_HEIGHT).also { it.journal = journal }
      val png = photo.bytes.toByteArray()
      val firstRender = newRender()
      journal.open()
      val firstId = firstRender.addBitmapPng(png, photo.width, photo.height)
      val part = checkNotNull(journal.close())

      badge.bytes.toByteArray().copyInto(png)
      val secondRender = newRender()
      assertTrue(journal.replay(part))
      val secondId = secondRender.addBitmapPng(png, badge.width, badge.height)

      assertNotEquals(firstId, secondId)
    }

    for (source in listOf(PictureSource.Plain, PictureSource.Png)) {
      test("${source.title} is hashed once for all its uses and renders") {
        val encoder = FakeEncoder()
        val bitmap = encoder.bitmapOf(photo)
        val label = mutableStateOf("one")
        val files = mutableListOf<PngBytes>()

        withSession(
          platform = encoder.platform,
          copies = false,
          content = {
            val picture = remember { source.remoteBitmapOf(bitmap) }
            RemoteColumn {
              repeat(2) { part ->
                key(part) {
                  RemoteText(label.value.rs)
                  Show(picture, PictureUse.Image)
                }
              }
            }
          },
        ) { live ->
          live.renderInto { FileRecordingWriter(it, files) }
          Snapshot.withMutableSnapshot { label.value = "two" }
          live.renderInto { FileRecordingWriter(it, files) }
        }

        assertTrue(files.size > 1, "written once")
        files.forEach { assertSame(files.first(), it) }
      }
    }

    for (use in PictureUse.entries) {
      test("a picture of ${use.title} that cannot be encoded is asked for once and copied") {
        val encoder = FakeEncoder()
        val bitmap = encoder.bitmapOf(photo, returnsNull = true)
        val label = mutableStateOf("one")

        withSession(
          platform = encoder.platform,
          copies = true,
          content = {
            RemoteColumn {
              key(0) { RemoteText(label.value.rs) }
              key(1) { RemoteColumn { Show(RemoteImageBitmap(bitmap), use) } }
            }
          },
        ) { copying ->
          assertPictures(copying.render(), emptyList(), dropped = 1)
          Snapshot.withMutableSnapshot { label.value = "two" }
          assertPictures(copying.render(), emptyList(), dropped = 1)
          assertTrue(copying.reusedComponentCount > 0, "nothing copied")
        }

        assertEquals(mapOf(bitmap to 1), encoder.calls)
      }

      test("sessions agree on a picture of ${use.title} their encoder returned null for once") {
        val encoder = FakeEncoder()
        val bitmap = encoder.bitmapOf(photo, returnsNull = true)
        val label = mutableStateOf("one")

        withBothSessions(
          platform = encoder.platform,
          content = {
            RemoteColumn {
              key(0) { RemoteText(label.value.rs) }
              key(1) { RemoteColumn { Show(RemoteImageBitmap(bitmap), use) } }
            }
          },
        ) { both ->
          assertPictures(both.render(), emptyList(), dropped = 1)
          encoder.encodesTo(bitmap, photo)
          Snapshot.withMutableSnapshot { label.value = "two" }
          assertPictures(both.render(), emptyList(), dropped = 1)
        }
      }
    }

    for (copies in listOf(false, true)) {
      val kind = if (copies) "a copying session" else "a session"

      test("$kind encodes each picture once over several renders") {
        val encoder = FakeEncoder()
        val first = encoder.bitmapOf(photo)
        val second = encoder.bitmapOf(badge)
        val label = mutableStateOf("one")

        withSession(
          platform = encoder.platform,
          copies = copies,
          content = {
            RemoteColumn {
              RemoteText(label.value.rs)
              Show(RemoteImageBitmap(first), PictureUse.Image)
              Show(RemoteImageBitmap(second), PictureUse.Canvas)
            }
          },
        ) { live ->
          live.render()
          Snapshot.withMutableSnapshot { label.value = "two" }
          live.render()
          live.render()
        }

        assertEquals(mapOf(first to 1, second to 1), encoder.calls)
      }

      test("$kind drops a picture its encoder returns null for") {
        val encoder = FakeEncoder()
        val dropped = encoder.bitmapOf(photo, returnsNull = true)
        val kept = encoder.bitmapOf(badge)

        withSession(
          platform = encoder.platform,
          copies = copies,
          content = {
            RemoteColumn {
              Show(RemoteImageBitmap(dropped), PictureUse.Image)
              Show(RemoteImageBitmap(kept), PictureUse.Canvas)
            }
          },
        ) { live ->
          assertPictures(live.render(), listOf(badge), dropped = 1)
        }
      }

      test("$kind fails a first render its encoder throws in and completes the next") {
        val encoder = FakeEncoder()
        val bitmap = encoder.bitmapOf(photo)
        encoder.broken = true

        withSession(
          platform = encoder.platform,
          copies = copies,
          content = { Show(RemoteImageBitmap(bitmap), PictureUse.Image) },
        ) { live ->
          assertFailsWith<EncoderFailure> { live.render() }
          encoder.broken = false

          assertPictures(live.render(), listOf(photo))
        }
      }

      test("$kind keeps each picture of an encoder that refills one array") {
        val encoder = FakeEncoder(refilledArray = ByteArray(photo.bytes.size))
        val first = encoder.bitmapOf(photo)
        val second = encoder.bitmapOf(badge)
        val shown = mutableStateOf(first)

        withSession(
          platform = encoder.platform,
          copies = copies,
          content = { Show(RemoteImageBitmap(shown.value), PictureUse.Image) },
        ) { live ->
          assertPictures(live.render(), listOf(photo))
          Snapshot.withMutableSnapshot { shown.value = second }
          assertPictures(live.render(), listOf(badge))
          Snapshot.withMutableSnapshot { shown.value = first }
          assertPictures(live.render(), listOf(photo))
        }
      }

      for (use in PictureUse.entries) {
        test("$kind fails a later render on a new picture from ${use.title} and recovers") {
          val encoder = FakeEncoder()
          val first = encoder.bitmapOf(photo)
          val second = encoder.bitmapOf(badge)
          val shown = mutableStateOf(first)

          withSession(
            platform = encoder.platform,
            copies = copies,
            content = { Show(RemoteImageBitmap(shown.value), use) },
          ) { live ->
            live.render()
            encoder.broken = true
            Snapshot.withMutableSnapshot { shown.value = second }
            assertFailsWith<EncoderFailure> { live.render() }
            encoder.broken = false

            assertPictures(live.render(), listOf(badge))
          }
        }

        for (source in PictureSource.entries) {
          test("$kind follows ${source.title} of ${use.title} replaced, removed and put back") {
            val encoder = FakeEncoder()
            val bitmaps = listOf(photo, badge).associateWith { encoder.bitmapOf(it) }
            val shown = mutableStateOf<EmbeddedPicture?>(photo)
            val names = if (source == PictureSource.Named) listOf(PICTURE_NAME) else emptyList()

            withSession(
              platform = encoder.platform,
              copies = copies,
              content = {
                RemoteColumn {
                  RemoteText("caption".rs)
                  shown.value?.let { picture ->
                    // A named value keeps the default it began with, so a new one needs a new key.
                    key(if (source == PictureSource.Named) picture else source) {
                      Show(source.remoteBitmap(bitmaps.getValue(picture), picture), use)
                    }
                  }
                }
              },
            ) { live ->
              assertPictures(live.render(), listOf(photo), names)
              Snapshot.withMutableSnapshot { shown.value = badge }
              assertPictures(live.render(), listOf(badge), names)
              Snapshot.withMutableSnapshot { shown.value = null }
              assertPictures(live.render(), emptyList())
              Snapshot.withMutableSnapshot { shown.value = photo }
              assertPictures(live.render(), listOf(photo), names)
            }
          }
        }
      }
    }

    for (source in PictureSource.entries) {
      for (use in PictureUse.entries) {
        test("copying ${source.title} of ${use.title} beside a changed text writes the same") {
          val encoder = FakeEncoder()
          val bitmap = encoder.bitmapOf(photo)
          val label = mutableStateOf("one")
          val names = if (source == PictureSource.Named) listOf(PICTURE_NAME) else emptyList()

          withBothSessions(
            platform = encoder.platform,
            content = {
              RemoteColumn {
                key(0) { RemoteText(label.value.rs) }
                key(1) { RemoteColumn { Show(source.remoteBitmap(bitmap), use) } }
              }
            },
          ) { both ->
            assertPictures(both.render(), listOf(photo), names)
            for (text in listOf("two", "three")) {
              Snapshot.withMutableSnapshot { label.value = text }
              assertPictures(both.render(), listOf(photo), names)
              assertTrue(both.copying.reusedComponentCount > 0, "nothing copied at $text")
            }
          }
        }
      }
    }

    for (use in PictureUse.entries) {
      test("copying one picture of ${use.title} in two components writes the same") {
        val encoder = FakeEncoder()
        val shared = encoder.bitmapOf(photo)
        val other = encoder.bitmapOf(badge)
        val caption = mutableStateOf("first")
        val firstPicture = mutableStateOf(shared)
        val showsFirst = mutableStateOf(true)

        withBothSessions(
          platform = encoder.platform,
          content = {
            RemoteColumn {
              if (showsFirst.value) {
                key(1) {
                  RemoteColumn {
                    RemoteText(caption.value.rs)
                    Show(RemoteImageBitmap(firstPicture.value), use)
                  }
                }
              }
              key(2) { RemoteColumn { Show(RemoteImageBitmap(shared), use) } }
            }
          },
        ) { both ->
          assertPictures(both.render(), listOf(photo), drawings = 2)
          Snapshot.withMutableSnapshot { caption.value = "changed" }
          assertPictures(both.render(), listOf(photo), drawings = 2)
          assertTrue(both.copying.reusedComponentCount > 0, "nothing copied")
          Snapshot.withMutableSnapshot { firstPicture.value = other }
          assertPictures(both.render(), listOf(photo, badge))
          Snapshot.withMutableSnapshot { firstPicture.value = shared }
          assertPictures(both.render(), listOf(photo), drawings = 2)
          Snapshot.withMutableSnapshot { showsFirst.value = false }
          assertPictures(both.render(), listOf(photo))
        }
      }
    }

    test("a one-shot capture drops a picture its encoder returns null for") {
      val encoder = FakeEncoder()
      val dropped = encoder.bitmapOf(photo, returnsNull = true)
      val kept = encoder.bitmapOf(badge)

      val document =
        captureCommonRemoteDocument(creationDisplayInfo = display, platform = encoder.platform) {
          RemoteColumn {
            Show(RemoteImageBitmap(dropped), PictureUse.Image)
            Show(RemoteImageBitmap(kept), PictureUse.Canvas)
          }
        }

      assertPictures(document, listOf(badge), dropped = 1)
    }

    for (way in listOf(CaptureWay.OneShot, CaptureWay.IntoWriter)) {
      for (use in PictureUse.entries) {
        test("${way.title} fails on a throwing encoder of ${use.title} and then completes") {
          val encoder = FakeEncoder()
          val bitmap = encoder.bitmapOf(photo)
          encoder.broken = true

          assertFailsWith<EncoderFailure> {
            capture(way, encoder.platform) { Show(RemoteImageBitmap(bitmap), use) }
          }
          encoder.broken = false
          val document = capture(way, encoder.platform) { Show(RemoteImageBitmap(bitmap), use) }

          assertPictures(document, listOf(photo))
        }
      }
    }
  }

private data class EmbeddedPicture(val width: Int, val height: Int, val bytes: List<Byte>)

private enum class PictureSource(val title: String) {
  Plain("an ImageBitmap"),
  Named("a named ImageBitmap"),
  Mutable("a mutable ImageBitmap"),
  Png("a RemotePngImage with no encoder");

  /** Of the sources that need no composition. */
  fun remoteBitmapOf(bitmap: ImageBitmap): RemoteImageBitmap =
    if (this == Png) {
      remoteBitmapOfPng(RemotePngImage(photo.bytes.toByteArray(), photo.width, photo.height))
    } else {
      RemoteImageBitmap(bitmap)
    }

  @Composable
  fun remoteBitmap(
    bitmap: ImageBitmap,
    picture: EmbeddedPicture = photo,
  ): RemoteImageBitmap =
    when (this) {
      Plain -> RemoteImageBitmap(bitmap)
      Named -> rememberNamedRemoteImageBitmap(name = PICTURE_NAME, defaultValue = bitmap)
      Mutable -> remember(bitmap) { MutableRemoteImageBitmap(bitmap) }
      Png ->
        remoteBitmapOfPng(
          RemotePngImage(picture.bytes.toByteArray(), picture.width, picture.height),
        )
    }
}

private enum class PictureUse(val title: String) {
  Image("RemoteImage"),
  Canvas("drawImage"),
}

private enum class CaptureWay(val title: String) {
  OneShot("a one-shot capture"),
  IntoWriter("a capture into a writer"),
  FirstRender("a session's first render"),
  SecondRender("a session's second render"),
  CopyingSecondRender("a copying session's second render"),
}

/** Writes into [writer] and adds each picture's file to [files]. */
private class FileRecordingWriter(
  private val writer: RemoteWriter,
  private val files: MutableList<PngBytes>,
) : RemoteWriter by writer {
  override fun addBitmapPng(png: PngBytes, width: Int, height: Int): Int {
    files += png
    return writer.addBitmapPng(png, width, height)
  }
}

private class EncoderFailure : RuntimeException("encoder is broken")

/** Returns a new array for each picture, or [refilledArray] with the picture's bytes. */
private class FakeEncoder(private val refilledArray: ByteArray? = null) {
  private val encodings = mutableMapOf<ImageBitmap, ByteArray?>()
  val calls = mutableMapOf<ImageBitmap, Int>()
  var broken = false

  val platform: RemoteCapturePlatform =
    ComposeUiCapturePlatform(
      encodePng = { bitmap ->
        calls[bitmap] = (calls[bitmap] ?: 0) + 1
        if (broken) throw EncoderFailure()
        val png = encodings.getValue(bitmap)
        if (refilledArray == null) png else png?.copyInto(refilledArray)
      },
    )

  /** A new bitmap of [picture]'s size that encodes to its bytes, or to null. */
  fun bitmapOf(picture: EmbeddedPicture, returnsNull: Boolean = false): ImageBitmap {
    val bitmap = ImageBitmap(picture.width, picture.height)
    encodings[bitmap] = if (returnsNull) null else picture.bytes.toByteArray()
    return bitmap
  }

  fun encodesTo(bitmap: ImageBitmap, picture: EmbeddedPicture) {
    encodings[bitmap] = picture.bytes.toByteArray()
  }
}

@Composable
private fun Show(bitmap: RemoteImageBitmap, use: PictureUse) {
  when (use) {
    PictureUse.Image -> RemoteImage(bitmap = bitmap, contentDescription = null)
    PictureUse.Canvas -> RemoteCanvas(modifier = RemoteModifier.fillMaxSize()) { drawImage(bitmap) }
  }
}

/**
 * The document holds exactly [pictures] and an image variable for each of [names]. It draws them
 * [drawings] times, and [dropped] times a picture that is not there.
 */
private fun assertPictures(
  document: ByteArray,
  pictures: List<EmbeddedPicture>,
  names: List<String> = emptyList(),
  drawings: Int = pictures.size,
  dropped: Int = 0,
) {
  val operations = RcDocumentCodec.decode(document).operations
  val bitmaps = operations.filterIsInstance<RcBitmapData>()
  val embedded = bitmaps.map { EmbeddedPicture(it.width, it.height, it.data.toList()) }
  assertEquals(pictures.sortedBy { it.width }, embedded.sortedBy { it.width })

  val drawnIds = operations.mapNotNull {
    when (it) {
      is RcDrawBitmap -> it.imageId
      is RcDrawBitmapScaled -> it.imageId
      is RcImageLayout -> it.bitmapId
      else -> null
    }
  }
  val embeddedIds = bitmaps.map { it.imageId }.toSet()
  val (embeddedDrawings, droppedDrawings) = drawnIds.partition { it in embeddedIds }
  assertEquals(embeddedIds, embeddedDrawings.toSet())
  assertEquals(drawings, embeddedDrawings.size)
  assertEquals(dropped, droppedDrawings.size)

  val variables =
    operations.filterIsInstance<RcNamedVariable>().filter {
      it.type == RcNamedVariable.IMAGE_TYPE
    }
  assertEquals(names.map { "USER:$it" }.sorted(), variables.map { it.name }.sorted())
  if (names.isNotEmpty()) {
    // Every name in these tests belongs to the only bitmap.
    val imageId = bitmaps.single().imageId
    assertEquals(names.map { imageId }, variables.map { it.id })
  }
}

private suspend fun capture(
  way: CaptureWay,
  platform: RemoteCapturePlatform,
  picture: @Composable () -> Unit,
): ByteArray =
  when (way) {
    CaptureWay.OneShot ->
      captureCommonRemoteDocument(
        creationDisplayInfo = display,
        platform = platform,
        content = picture,
      )
    CaptureWay.IntoWriter -> {
      val writer = RemoteDocumentWriter(DOCUMENT_WIDTH, DOCUMENT_HEIGHT)
      captureCommonRemoteDocumentInto(
        writer = writer,
        creationDisplayInfo = display,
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

private class BitmapSession(
  private val session: RemoteDocumentSession,
  private val composer: ManualRecomposer,
) {
  val reusedComponentCount: Int
    get() = session.reusedComponentCount

  /** The document after every change made so far. */
  fun render(): ByteArray {
    composer.settle()
    return session.render(RemoteDocumentWriter(DOCUMENT_WIDTH, DOCUMENT_HEIGHT)).encodeToByteArray()
  }

  /** Renders into the writer that [wrap] makes of a document's. */
  fun renderInto(wrap: (RemoteWriter) -> RemoteWriter) {
    composer.settle()
    session.render(wrap(RemoteDocumentWriter(DOCUMENT_WIDTH, DOCUMENT_HEIGHT)))
  }
}

private fun withSession(
  platform: RemoteCapturePlatform,
  copies: Boolean,
  content: @Composable () -> Unit,
  block: (BitmapSession) -> Unit,
) =
  ManualRecomposer().use { composer ->
    val session =
      RemoteDocumentSession(
        creationDisplayInfo = display,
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

private class BothSessions(val whole: BitmapSession, val copying: BitmapSession) {
  /** Renders both, checks they wrote the same bytes, and returns the copying one's. */
  fun render(): ByteArray {
    val expected = whole.render()
    val actual = copying.render()
    assertContentEquals(expected, actual)
    return actual
  }
}

private fun withBothSessions(
  platform: RemoteCapturePlatform,
  content: @Composable () -> Unit,
  block: (BothSessions) -> Unit,
) =
  withSession(platform = platform, copies = false, content = content) { whole ->
    withSession(platform = platform, copies = true, content = content) { copying ->
      block(BothSessions(whole, copying))
    }
  }
