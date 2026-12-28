package ee.schimke.composeai.rcmedia.compose

import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Canvas
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.ImageBitmapConfig
import androidx.compose.ui.graphics.Paint
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import ee.schimke.composeai.rcmedia.ExperimentalRcLiveMedia
import ee.schimke.composeai.rcmedia.RcDrawMedia
import ee.schimke.composeai.rcmedia.RcLiveMedia
import ee.schimke.composeai.rcmedia.RcMediaAge
import ee.schimke.composeai.rcmedia.RcMediaScale
import ee.schimke.composeai.rcmedia.RcMediaSource
import ee.schimke.composeai.rcmedia.RcMediaStatus
import ee.schimke.composeai.rcplayer.compose.RcExtensionDrawScope
import ee.schimke.composeai.rcplayer.compose.RcExtensionSession
import ee.schimke.composeai.rcplayer.compose.RcPlayerExtension
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcWireExtension
import ee.schimke.composeai.rcplayer.runtime.RcExtensionValues
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/** Plays the cameras and videos a document names, from [players]. */
@ExperimentalRcLiveMedia
public class RcMediaExtension(private val players: RcMediaPlayers) : RcPlayerExtension {
  override val wire: RcWireExtension
    get() = RcLiveMedia

  override fun createSession(document: RcDocument, state: RcPlayerState): RcExtensionSession =
    RcMediaSession(players)
}

private class RcMediaSession(private val players: RcMediaPlayers) : RcExtensionSession {
  /** What each media id is, as it was last evaluated. */
  private val sources = mutableMapOf<Int, RcMediaSource>()
  private val shown = mutableMapOf<Int, Shown>()

  /** One media that is drawn, and what of it this document follows. */
  private class Shown {
    var source: String? = null
    var follower: RcMediaPlayers.Follower? = null
    var paused = false
    /** The picture it was paused at. Another document may be playing the same source on. */
    var pausedAt: ImageBitmap? = null

    fun close() {
      follower?.close()
      follower = null
    }
  }

  private fun RcMediaSource.name(state: RcPlayerState) =
    state.text(sourceId)?.takeIf { it.isNotEmpty() }

  private fun RcMediaSource.plays(state: RcPlayerState) = (state.integer(playId) ?: 0) != 0

  override fun evaluate(operation: RcExtensionOperation, values: RcExtensionValues) {
    when (operation) {
      is RcMediaSource -> {
        sources[operation.mediaId] = operation
        val name = operation.name(values.state)
        val status =
          when {
            name == null -> RcMediaStatus.None
            !operation.plays(values.state) -> RcMediaStatus.Paused
            else -> players.status(name) ?: RcMediaStatus.Connecting
          }
        values.setInteger(operation.mediaId, status.wireValue)
      }
      is RcMediaAge -> {
        // The source may play on for another document, past the picture this one is paused at.
        val source = sources[operation.mediaId]?.takeIf { it.plays(values.state) }
        val name = source?.name(values.state)
        values.setInteger(operation.ageId, name?.let(players::ageSeconds) ?: -1)
      }
    }
  }

  // It starts to play here, once it is drawn, and not as it is evaluated: that is in composition,
  // which may be thrown away.
  override fun draw(operation: RcExtensionOperation, scope: RcExtensionDrawScope) {
    if (operation !is RcDrawMedia) return
    val source = sources[operation.mediaId] ?: return
    val picture = picture(source, scope.state) ?: return
    val size = IntSize(scope.size.width.roundToInt(), scope.size.height.roundToInt())
    scope.drawScope.drawPicture(picture, size, operation.scale, (scope.paintColor ushr 24) / 255f)
  }

  private fun picture(source: RcMediaSource, state: RcPlayerState): ImageBitmap? {
    val name = source.name(state)
    val now = shown.getOrPut(source.mediaId) { Shown() }
    if (now.source != name) {
      now.close()
      now.source = name
      now.paused = false
      now.pausedAt = null
    }
    if (name == null) return null
    if (!source.plays(state)) {
      if (!now.paused) {
        now.paused = true
        now.pausedAt = players.picture(name)?.kept()
        now.close()
      }
      return now.pausedAt
    }
    if (now.follower == null)
      now.follower = players.follow(name).also { if (now.paused) it.again() }
    now.paused = false
    now.pausedAt = null
    return players.picture(name)
  }

  override fun dispose() {
    shown.values.forEach { it.close() }
    shown.clear()
  }
}

/**
 * This picture, which stays as it is: the provider may put its next one in the same bitmap. One on
 * the GPU can't be changed, nor drawn into another.
 */
private fun ImageBitmap.kept(): ImageBitmap {
  if (config == ImageBitmapConfig.Gpu) return this
  val copy = ImageBitmap(width, height, hasAlpha = hasAlpha, colorSpace = colorSpace)
  Canvas(copy).drawImage(this, Offset.Zero, Paint())
  return copy
}

private fun DrawScope.drawPicture(
  picture: ImageBitmap,
  size: IntSize,
  scale: RcMediaScale,
  alpha: Float,
) {
  if (size.width <= 0 || size.height <= 0) return
  val drawn = scaled(picture.width, picture.height, size, scale)
  clipRect(right = size.width.toFloat(), bottom = size.height.toFloat()) {
    drawImage(
      picture,
      dstOffset = IntOffset((size.width - drawn.width) / 2, (size.height - drawn.height) / 2),
      dstSize = drawn,
      alpha = alpha,
    )
  }
}

/** How large a picture of [width] by [height] is drawn to fit [into] as [scale] says. */
internal fun scaled(width: Int, height: Int, into: IntSize, scale: RcMediaScale): IntSize {
  if (scale == RcMediaScale.FillBounds) return into
  val x = into.width.toFloat() / width
  val y = into.height.toFloat() / height
  val by =
    when (scale) {
      RcMediaScale.None -> 1f
      RcMediaScale.Inside -> min(1f, min(x, y))
      RcMediaScale.FillWidth -> x
      RcMediaScale.FillHeight -> y
      RcMediaScale.Fit -> min(x, y)
      else -> max(x, y)
    }
  return IntSize((width * by).roundToInt(), (height * by).roundToInt())
}
