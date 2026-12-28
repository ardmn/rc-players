package ee.schimke.composeai.rccreation.bridge

import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.graphics.ImageBitmap
import ee.schimke.composeai.rccreation.compose.capture.ComposeUiCapturePlatform
import ee.schimke.composeai.rccreation.compose.capture.RemoteCapturePlatform
import ee.schimke.composeai.rccreation.compose.capture.RemoteImageBitmap as remoteBitmapOfPng
import ee.schimke.composeai.rccreation.compose.capture.RemotePngImage
import ee.schimke.composeai.rccreation.compose.layout.RemoteCanvas
import ee.schimke.composeai.rccreation.compose.layout.RemoteImage
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxSize
import ee.schimke.composeai.rccreation.compose.state.MutableRemoteImageBitmap
import ee.schimke.composeai.rccreation.compose.state.RemoteImageBitmap
import ee.schimke.composeai.rccreation.compose.state.rememberNamedRemoteImageBitmap
import ee.schimke.composeai.rcplayer.protocol.RcBitmapData
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcDrawBitmap
import ee.schimke.composeai.rcplayer.protocol.RcDrawBitmapScaled
import ee.schimke.composeai.rcplayer.protocol.RcImageLayout
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import kotlin.test.assertEquals

internal const val PICTURE_NAME = "photo"
internal const val PICTURE_SIZE = 8
internal const val PICTURE_BYTES = 1_000_000

internal val photo = EmbeddedPicture(width = 8, height = 6, bytes = listOf<Byte>(1, 2, 3, 4))
internal val badge = EmbeddedPicture(width = 12, height = 10, bytes = listOf<Byte>(9, 8, 7, 6))

internal data class EmbeddedPicture(val width: Int, val height: Int, val bytes: List<Byte>)

internal enum class PictureSource(val title: String) {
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

internal enum class PictureUse(val title: String) {
  Image("RemoteImage"),
  Canvas("drawImage"),
}

internal class EncoderFailure : RuntimeException("encoder is broken")

/** Returns a new array for each picture, or [refilledArray] with the picture's bytes. */
internal class FakeEncoder(private val refilledArray: ByteArray? = null) {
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
internal fun ShowPicture(bitmap: RemoteImageBitmap, use: PictureUse) {
  when (use) {
    PictureUse.Image -> RemoteImage(bitmap = bitmap, contentDescription = null)
    PictureUse.Canvas -> RemoteCanvas(modifier = RemoteModifier.fillMaxSize()) { drawImage(bitmap) }
  }
}

internal fun embeddedPictures(operations: List<RcOperation>): List<EmbeddedPicture> =
  operations.filterIsInstance<RcBitmapData>().map {
    EmbeddedPicture(it.width, it.height, it.data.toList())
  }

/**
 * The document holds exactly [pictures] and an image variable for each of [names]. It draws them
 * [drawings] times, and [dropped] times a picture that is not there.
 */
internal fun assertPictures(
  document: ByteArray,
  pictures: List<EmbeddedPicture>,
  names: List<String> = emptyList(),
  drawings: Int = pictures.size,
  dropped: Int = 0,
) {
  val operations = RcDocumentCodec.decode(document).operations
  val bitmaps = operations.filterIsInstance<RcBitmapData>()
  val embedded = embeddedPictures(operations)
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
