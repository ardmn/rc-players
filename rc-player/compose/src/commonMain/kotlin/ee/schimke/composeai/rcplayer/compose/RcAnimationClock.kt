package ee.schimke.composeai.rcplayer.compose

import androidx.compose.runtime.ProvidableCompositionLocal
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.platform.InfiniteAnimationPolicy
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive

/**
 * The document's animation time, when a host wants to set it rather than let frames advance it.
 *
 * A document's `ANIMATION_TIME` — and everything computed from it: expressions, marquees, particle
 * clocks — normally counts from the document's first frame. A preview, a screenshot test that
 * renders a document "at 2.5 s", or a conformance run replaying a timeline needs that value
 * exactly, which a frame clock stepping in whole frames cannot give.
 *
 * Components' size and position changes animate on this time too, as AndroidX `AnimateMeasure`
 * animates them on its context's current time (which each AndroidX host sets its own way: the View
 * player from the wall clock, the embedded Compose player from its frames). Without this clock they
 * run on frames, stretched by the platform's animation duration scale; with it they follow it
 * exactly, so a clock that stands still holds them. Visibility transitions (and an `AFTER` one's
 * delay), shared-element and alternative morphs, a host-eased layer value and click ripples still
 * run on the composition's frame clock.
 */
public fun interface RcAnimationClock {
  /** The animation time the next frame reads, in seconds. */
  public fun seconds(): Float
}

/** Overrides the document's animation time; null — the default — counts it from frames. */
public val LocalRcAnimationClock: ProvidableCompositionLocal<RcAnimationClock?> =
  staticCompositionLocalOf {
    null
  }

/**
 * The [InfiniteAnimationPolicy] for the players under it: what decides whether their never-ending
 * frame loops run.
 *
 * A player asks for a frame every frame for as long as its document reads the continuous clock
 * (`CONTINUOUS_SEC`, `ANIMATION_TIME`), and for a frame every second while it reads the clock in
 * whole seconds. Those are infinite animations, asked for through the coroutine context's policy,
 * which a host sets for the whole app, if at all. This sets one for a part of the tree: a preview
 * held at a fixed time can pause them, so it draws its first frame and then idles, while tweens and
 * springs, which end, still run to their end.
 *
 * Null, the default, leaves it to the context's policy.
 */
@ExperimentalRcPlayerApi
public val LocalRcInfiniteAnimationPolicy: ProvidableCompositionLocal<InfiniteAnimationPolicy?> =
  staticCompositionLocalOf {
    null
  }

/**
 * A frame for one of the player's never-ending loops, asked for as an infinite animation: through
 * the context's `InfiniteAnimationPolicy` when there is one, as `withInfiniteAnimationFrameNanos`
 * does.
 *
 * A policy may refuse a frame by throwing `CancellationException` (a Compose UI test does while its
 * clock advances on its own). That refusal is not the loop's own cancellation, and treating it as
 * one would end the loop for good, leaving the document frozen even once the policy allows frames
 * again. So a refused frame is asked for again a little later, and only a real cancellation of the
 * calling coroutine ends the loop.
 */
internal suspend fun withInfiniteFrameNanos(onFrame: (Long) -> Unit) {
  while (true) {
    val policy =
      currentCoroutineContext()[InfiniteAnimationPolicy] ?: return withFrameNanos(onFrame)
    try {
      return policy.onInfiniteOperation { withFrameNanos(onFrame) }
    } catch (refused: CancellationException) {
      currentCoroutineContext().ensureActive()
      delay(REFUSED_FRAME_RETRY_MILLIS)
    }
  }
}

/** How long a refused infinite-animation frame waits before it is asked for again. */
private const val REFUSED_FRAME_RETRY_MILLIS = 100L
