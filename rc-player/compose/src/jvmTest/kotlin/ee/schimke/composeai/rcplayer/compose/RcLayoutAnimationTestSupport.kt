package ee.schimke.composeai.rcplayer.compose

import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.MotionDurationScale
import androidx.compose.ui.platform.InfiniteAnimationPolicy
import androidx.compose.ui.unit.Density
import ee.schimke.composeai.rcplayer.protocol.RcAnimationSpec
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import kotlin.coroutines.CoroutineContext
import kotlin.coroutines.EmptyCoroutineContext
import kotlin.time.Duration.Companion.milliseconds
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import org.jetbrains.skia.Image

/**
 * A square [ImageComposeScene] of [sizePx] that plays [content] under [hostClock], rendered by hand
 * on frames [frameStepMillis] apart from 0, and counting its layout animations in [activity].
 *
 * @param coroutineContext added to the scene's, e.g. a [MotionDurationScale].
 */
internal class RcLayoutAnimationScene(
  sizePx: Int,
  hostClock: RcAnimationClock? = null,
  coroutineContext: CoroutineContext = EmptyCoroutineContext,
  private val frameStepMillis: Long = RC_SCENE_FRAME_MILLIS,
  content: @Composable () -> Unit,
) : AutoCloseable {
  /** The clock the host provides; null leaves the player on frames. */
  var hostClock by mutableStateOf(hostClock)
  val activity = RcLayoutAnimationActivity()
  private var frameMillis = 0L

  private val scene =
    ImageComposeScene(
      width = sizePx,
      height = sizePx,
      density = Density(SCENE_DENSITY),
      // ImageComposeScene's own default dispatcher, plus what the test adds.
      coroutineContext = Dispatchers.Unconfined + coroutineContext,
    ) {
      CompositionLocalProvider(
        LocalRcLayoutAnimationActivity provides activity,
        LocalRcAnimationClock provides this@RcLayoutAnimationScene.hostClock,
        content = content,
      )
    }

  /** Delivers the state written since the last frame, renders the next frame and returns it. */
  fun renderFrame(): Image {
    // Written outside composition: deliver it now, or the frame may not see it.
    Snapshot.sendApplyNotifications()
    val image = scene.render(frameMillis.milliseconds.inWholeNanoseconds)
    frameMillis += frameStepMillis
    return image
  }

  /** Renders [millis] of frames, at least one; returns the last. */
  fun renderFramesFor(millis: Long): Image {
    val frames = (millis / frameStepMillis).toInt()
    require(frames > 0) { "$millis ms is shorter than a frame" }

    return List(frames) { renderFrame() }.last()
  }

  override fun close() = scene.close()

  private companion object {
    const val SCENE_DENSITY = 1f
  }
}

/**
 * The frame step of an [RcLayoutAnimationScene]: three frames to a [RC_LINEAR_SPEC_MILLIS] move.
 */
internal const val RC_SCENE_FRAME_MILLIS = 100L

/** A 60 Hz display's frame, rounded as Compose's test clock rounds it. */
internal const val RC_DISPLAY_FRAME_MILLIS = 16L

/** AndroidX's default motion and visibility duration (`DefaultRcAnimationSpec`'s 300 ms). */
internal const val RC_LINEAR_SPEC_MILLIS = 300L
internal const val RC_LINEAR_SPEC_SECONDS = RC_LINEAR_SPEC_MILLIS.toFloat() / MILLIS_PER_SECOND

/** A still host clock's time: any time after the document's start, as a paused preview holds. */
internal const val RC_FROZEN_HOST_CLOCK_SECONDS = 2.5f

/** One step of an 8-bit pixel channel: a value read back from a pixel is rounded to it. */
internal const val RC_PIXEL_CHANNEL_STEP = 1f / 255

/** Long past every spec these tests use: what a still clock must hold a change for. */
internal const val RC_HELD_FOR_MILLIS = 1_000L

/**
 * One display frame's share of a linear [RC_LINEAR_SPEC_MILLIS] transition, plus a pixel step: a
 * clock change lands on a frame, and a value is read back in 8 bits.
 */
internal const val RC_ONE_DISPLAY_FRAME_TOLERANCE =
  RC_DISPLAY_FRAME_MILLIS.toFloat() / RC_LINEAR_SPEC_MILLIS + RC_PIXEL_CHANNEL_STEP

/**
 * The frames after a clock swap checked one by one: a swap that restarts shows its start on two,
 * then runs ahead.
 */
internal const val RC_FRAMES_A_CLOCK_SWAP_SETTLES_IN = 3

/**
 * A spec whose motion and visibility both run linearly, over [motionMillis] and [visibilityMillis].
 */
internal fun linearRcAnimationSpec(
  motionMillis: Long = RC_LINEAR_SPEC_MILLIS,
  visibilityMillis: Long = motionMillis,
): RcAnimationSpec =
  DefaultRcAnimationSpec.copy(
    motionDurationMillis = RcFloatWord.literal(motionMillis.toFloat()),
    motionEasingType = RcAndroidxEasing.CUBIC_LINEAR,
    visibilityDurationMillis = RcFloatWord.literal(visibilityMillis.toFloat()),
    visibilityEasingType = RcAndroidxEasing.CUBIC_LINEAR,
  )

/**
 * A component's visibility values in androidx-main `Component.Visibility`:
 * `compose/remote/remote-core/src/main/java/androidx/compose/remote/core/operations/layout/Component.java`.
 */
internal object RcAndroidxVisibility {
  const val GONE = 0
  const val VISIBLE = 1
  const val INVISIBLE = 2
}

/** A [MotionDurationScale] of [scaleFactor], as Android's animator duration setting sets one. */
internal fun motionDurationScale(scaleFactor: Float): MotionDurationScale =
  object : MotionDurationScale {
    override val scaleFactor: Float = scaleFactor
  }

/**
 * The ids androidx-main gives the curves these tests use:
 * `compose/remote/remote-core/src/main/java/androidx/compose/remote/core/operations/utilities/easing/Easing.java`.
 */
internal object RcAndroidxEasing {
  const val CUBIC_LINEAR = 4
  /** Dips below its start first. */
  const val CUBIC_ANTICIPATE = 5
  /** Passes its end, then comes back. */
  const val CUBIC_OVERSHOOT = 6
}

/** A host policy that refuses every infinite animation's frame, as a paused preview does. */
internal val RefusedInfiniteAnimations =
  object : InfiniteAnimationPolicy {
    override suspend fun <R> onInfiniteOperation(block: suspend () -> R): R =
      throw CancellationException("infinite animations are paused")
  }
