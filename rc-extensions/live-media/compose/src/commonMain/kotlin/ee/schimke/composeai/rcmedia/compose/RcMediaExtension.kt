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
import ee.schimke.composeai.rcmedia.RcMediaCommandAction
import ee.schimke.composeai.rcmedia.RcMediaCommandEnabled
import ee.schimke.composeai.rcmedia.RcMediaCustomCommandAction
import ee.schimke.composeai.rcmedia.RcMediaCustomCommandEnabled
import ee.schimke.composeai.rcmedia.RcMediaCustomState
import ee.schimke.composeai.rcmedia.RcMediaProperty
import ee.schimke.composeai.rcmedia.RcMediaScale
import ee.schimke.composeai.rcmedia.RcMediaSource
import ee.schimke.composeai.rcmedia.RcMediaStatus
import ee.schimke.composeai.rcmedia.RcMediaValue
import ee.schimke.composeai.rcplayer.compose.RcExtensionDrawScope
import ee.schimke.composeai.rcplayer.compose.RcExtensionPlacement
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

    /** Where it is drawn, and whether that is on the screen; null until the player says. */
    var placements: MutableMap<RcExtensionPlacement, Boolean>? = null

    /** A document drawn without components has no placements: its media plays once it is drawn. */
    private val onScreen: Boolean
      get() = placements?.containsValue(true) ?: true

    /** Follows the source while there is one, it is to play and it is on the screen. */
    fun follow(players: RcMediaPlayers) {
      val name = source
      if (name == null || paused || !onScreen) close()
      else if (follower == null) follower = players.follow(name)
    }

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
      is RcMediaCommandEnabled -> {
        val name = playing(operation.mediaId, values.state)
        val enabled = name?.let(players::playback)?.isEnabled(operation.command) == true
        values.setInteger(operation.enabledId, if (enabled) 1 else 0)
      }
      is RcMediaCustomCommandEnabled -> {
        val playback = playing(operation.mediaId, values.state)?.let(players::playback)
        val enabled = values.state.text(operation.actionId) in playback?.customCommands.orEmpty()
        values.setInteger(operation.enabledId, if (enabled) 1 else 0)
      }
      is RcMediaCustomState -> {
        val playback = playing(operation.mediaId, values.state)?.let(players::playback)
        val value = playback?.customState?.get(values.state.text(operation.keyId))
        values.set(operation.valueId, operation.type, value)
      }
      is RcMediaValue -> evaluate(operation, playing(operation.mediaId, values.state), values)
    }
  }

  /** The source of [mediaId], unless this document has it stopped. */
  private fun playing(mediaId: Int, state: RcPlayerState): String? =
    sources[mediaId]?.takeIf { it.plays(state) }?.name(state)

  private fun evaluate(operation: RcMediaValue, source: String?, values: RcExtensionValues) {
    val playback = source?.let(players::playback) ?: RcMediaPlayback.None
    val id = operation.valueId
    fun set(value: Boolean) = values.setInteger(id, if (value) 1 else 0)
    when (operation.property) {
      RcMediaProperty.PlaybackState -> values.setInteger(id, playback.playbackState.wireValue)
      RcMediaProperty.ShowPause -> set(!playback.showPlay)
      RcMediaProperty.Position -> values.setFloat(id, source?.let(players::positionSeconds) ?: 0f)
      RcMediaProperty.Duration -> values.setFloat(id, playback.duration?.seconds() ?: -1f)
      RcMediaProperty.BufferedPosition -> values.setFloat(id, playback.bufferedPosition.seconds())
      RcMediaProperty.SeekBackIncrement -> values.setFloat(id, playback.seekBackIncrement.seconds())
      RcMediaProperty.SeekForwardIncrement ->
        values.setFloat(id, playback.seekForwardIncrement.seconds())
      RcMediaProperty.Speed -> values.setFloat(id, playback.speed)
      RcMediaProperty.Volume -> values.setFloat(id, playback.volume)
      RcMediaProperty.ShuffleModeEnabled -> set(playback.shuffleModeEnabled)
      RcMediaProperty.RepeatMode -> values.setInteger(id, playback.repeatMode.wireValue)
      RcMediaProperty.Title -> values.setText(id, playback.title)
      RcMediaProperty.Artist -> values.setText(id, playback.artist)
    }
  }

  override fun perform(operation: RcExtensionOperation, values: RcExtensionValues) {
    when (operation) {
      is RcMediaCommandAction -> {
        val source = sourceNow(operation.mediaId, values.state) ?: return
        players.perform(source, operation.command, operation.value?.let(values.state::resolve))
      }
      is RcMediaCustomCommandAction -> {
        val state = values.state
        val source = sourceNow(operation.mediaId, state) ?: return
        val action = state.currentText(operation.actionId) ?: return
        players.performCustom(source, action) {
          operation.arguments.associate {
            state.currentText(it.keyId).orEmpty() to state.customValue(it.valueId, it.type)
          }
        }
      }
    }
  }

  /**
   * As [playing], for an action: it runs between frames, when a computed text may not have been
   * worked out again.
   */
  private fun sourceNow(mediaId: Int, state: RcPlayerState): String? =
    sources[mediaId]?.takeIf { it.plays(state) }?.let { state.currentText(it.sourceId) }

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
        now.follow(players)
      }
      return now.pausedAt
    }
    val again = now.paused
    now.paused = false
    now.pausedAt = null
    now.follow(players)
    if (again) now.follower?.again()
    return players.picture(name)
  }

  override val tracksPlacement: Boolean
    get() = true

  override fun placed(placement: RcExtensionPlacement) {
    place(placement) { it[placement] = !placement.visible.isEmpty }
  }

  override fun removed(placement: RcExtensionPlacement) {
    place(placement) { it -= placement }
  }

  // What comes back on the screen may not be drawn again, so it is followed from here too.
  private fun place(
    placement: RcExtensionPlacement,
    change: (MutableMap<RcExtensionPlacement, Boolean>) -> Unit,
  ) {
    for (operation in placement.operations) {
      if (operation !is RcDrawMedia) continue
      val media = shown.getOrPut(operation.mediaId) { Shown() }
      change(
        media.placements
          ?: mutableMapOf<RcExtensionPlacement, Boolean>().also { media.placements = it },
      )
      media.follow(players)
    }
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
internal fun ImageBitmap.kept(): ImageBitmap {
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
