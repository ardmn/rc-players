package ee.schimke.composeai.rcplayer.desktop

import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.wrapContentSize
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.ui.Alignment
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import ee.schimke.composeai.rcplayer.compose.LocalRcAnimationClock
import ee.schimke.composeai.rcplayer.compose.LocalRcTimeSource
import ee.schimke.composeai.rcplayer.compose.RcAnimationClock
import ee.schimke.composeai.rcplayer.compose.RcComposePlayer
import ee.schimke.composeai.rcplayer.compose.RcImageLoader
import ee.schimke.composeai.rcplayer.compose.RcPlayerTheme
import ee.schimke.composeai.rcplayer.compose.RcTypefaceLoader
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.runtime.RcTimeSource
import kotlin.math.roundToInt
import org.jetbrains.skia.EncodedImageFormat

/** A document as a PNG image, or why there is none, for a program that has only its bytes. */
public class RcPicture
internal constructor(
  /** The image, or null when the player cannot draw the document. */
  public val png: ByteArray?,
  /** What the player could not draw, or why it drew nothing. */
  public val problems: List<String>,
)

/**
 * Draws the document [bytes] as the desktop player shows it, [scale] times its size. [width] and
 * [height], in pixels before that, are the header's when null. [seconds] is how far its animations
 * have run, and [epochMillis] the time it reads, now when null. [network] lets it fetch the fonts
 * and images that the document names.
 */
public fun renderRcPicture(
  bytes: ByteArray,
  width: Int? = null,
  height: Int? = null,
  scale: Float = 1f,
  dark: Boolean = false,
  seconds: Float = 0f,
  epochMillis: Long? = null,
  network: Boolean = true,
): RcPicture {
  val load = loadRcViewerDocument("document", bytes, network)
  if (load !is RcViewerLoad.Loaded) {
    return RcPicture(null, (load as RcViewerLoad.Failed).message.lines())
  }
  val w = width ?: load.widthPx
  val h = height ?: load.heightPx
  if (w.toDouble() * h * scale * scale > MAX_PIXELS) {
    return RcPicture(null, listOf("$w by $h, $scale times, is too large an image"))
  }
  val png =
    renderRcPng(
      load.document,
      w,
      h,
      load.typefaces,
      if (dark) RcPlayerTheme.Dark else RcPlayerTheme.Light,
      RcPreloadedImages.of(load.document, network),
      scale,
      seconds,
      epochMillis,
    )
  return RcPicture(png, load.skipped.map { "${it.operation}[${it.operationIndex}]: ${it.detail}" })
}

/**
 * Draw [document] once, off screen, and encode it as PNG.
 *
 * The same player the window shows, over Skiko's software raster, so no display is needed. The
 * player has a definite size, which matters: with the default modifier its canvas measures 0×0 and
 * text sized from the draw scope lays out into nothing (see `RcProfileRunner`). [images] defaults
 * to the document's URL and file bitmaps fetched up front, so they are in the frame rather than
 * still loading when it is encoded. The image is [scale] times [width] by [height], drawn at that
 * size rather than enlarged. Animations have run for [seconds], or go by the clock when that is
 * null, and [epochMillis] is the time it reads throughout.
 */
internal fun renderRcPng(
  document: RcDocument,
  width: Int,
  height: Int,
  typefaces: RcTypefaceLoader = RcTypefaceLoader.Default,
  theme: RcPlayerTheme = RcPlayerTheme.Light,
  images: RcImageLoader = RcPreloadedImages.of(document, network = true),
  scale: Float = 1f,
  seconds: Float? = null,
  epochMillis: Long? = null,
): ByteArray {
  val density = document.header.density.takeIf { it > 0f } ?: 1f
  val elapsed = mutableFloatStateOf(0f)
  val end = seconds ?: 0f
  val clock = if (seconds != null) RcAnimationClock { elapsed.floatValue } else null
  val time =
    if (epochMillis == null) RcTimeSource.System
    else
      object : RcTimeSource by RcTimeSource.System {
        override fun currentTimeMillis() = epochMillis
      }
  val scene =
    ImageComposeScene(
      width = (width * scale).roundToInt().coerceAtLeast(1),
      height = (height * scale).roundToInt().coerceAtLeast(1),
      density = Density(density),
    ) {
      CompositionLocalProvider(
        LocalRcAnimationClock provides clock,
        LocalRcTimeSource provides time,
      ) {
        RcComposePlayer(
          document,
          images,
          Modifier.wrapContentSize(Alignment.TopStart, unbounded = true)
            .graphicsLayer(
              scaleX = scale,
              scaleY = scale,
              transformOrigin = TransformOrigin(0f, 0f),
            )
            .requiredSize((width / density).dp, (height / density).dp),
          theme = theme,
          typefaces = typefaces,
        )
      }
    }
  try {
    // Two frames: the first composes and lays out, the second draws what the first measured. Each
    // frame up to the one asked for is drawn, since one can start what the next continues.
    scene.render(0L)
    val frames = (end * FRAMES_PER_SECOND).roundToInt().coerceAtLeast(1)
    for (frame in 1 until frames) {
      elapsed.floatValue = frame.toFloat() / FRAMES_PER_SECOND
      Snapshot.sendApplyNotifications()
      scene.render(frame * FRAME_NANOS)
    }
    elapsed.floatValue = end
    Snapshot.sendApplyNotifications()
    val image = scene.render(frames * FRAME_NANOS)
    return requireNotNull(image.encodeToData(EncodedImageFormat.PNG)) { "PNG encoding failed" }
      .bytes
  } finally {
    scene.close()
  }
}

/** 400 MB of them, which is more than an A2 poster at 300 dots an inch. */
private const val MAX_PIXELS = 100e6
private const val FRAMES_PER_SECOND = 60
private const val FRAME_NANOS = 16_666_667L
