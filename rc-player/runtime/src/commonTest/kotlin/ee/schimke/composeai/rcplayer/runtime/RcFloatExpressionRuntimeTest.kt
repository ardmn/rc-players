package ee.schimke.composeai.rcplayer.runtime

import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/**
 * A spring-animated `FloatExpression` behaves as AndroidX's does: settled at its first target,
 * springing toward later ones, and convergent at any frame interval.
 *
 * The spring parameters are the ones `remote-m3`'s selection controls record (stiffness 1400,
 * critically damped, 0.001 stop threshold): their `progress` is `remoteSpring` over the `checked`
 * flag, and a split switch row drew unchecked and greyed because this runtime started the spring at
 * 0 and then integrated it to ±infinity.
 */
class RcFloatExpressionRuntimeTest {
  @Test
  fun aTweenRetargetsFromItsCurrentValue() {
    var target = 0f
    val tween =
      RcFloatExpressionRuntime(
        RcFloatExpression(
          59,
          listOf(RcFloatWord(SOURCE_REFERENCE)),
          listOf(RcFloatWord.literal(1f), RcFloatWord(4)),
        ),
        { null },
      )
    fun at(time: Float) = tween.evaluate(time) { target }
    assertEquals(0f, at(0f))
    target = 100f
    at(1f)
    val middle = at(1.5f)
    assertEquals(50f, middle, 0.01f)
    target = 0f
    assertEquals(middle, at(1.5f), 0.01f)
    assertEquals(25f, at(2f), 0.01f)
    assertEquals(0f, at(2.5f))
  }

  private var source = 1f

  private val runtime = springRuntime()

  private fun at(seconds: Float): Float =
    runtime.evaluate(seconds) { word -> if (word.bits == SOURCE_REFERENCE) source else word.value }

  @Test
  fun aSpringStartsSettledAtItsFirstTarget() {
    assertEquals(1f, at(0f))
    assertFalse(runtime.isAnimating(0f), "a spring at its first target has nothing to animate")
    assertEquals(1f, at(5f))
  }

  @Test
  fun aSpringConvergesAtCoarseFrameIntervals() {
    source = 0f
    at(0f)
    source = 1f
    // 100ms frames — a test clock's step, or a stalled device. Each step is ~3.7 radians of this
    // spring's natural frequency, past the midpoint integrator's stability limit unless it
    // over-samples.
    var time = 0f
    repeat(20) {
      time += 0.1f
      val value = at(time)
      assertTrue(value in -0.01f..1.01f, "the spring left [0, 1] at t=$time: $value")
    }
    assertEquals(1f, at(time))
    assertFalse(runtime.isAnimating(time))
  }

  @Test
  fun aRetargetAfterIdleSpringsFromNowRatherThanJumping() {
    at(0f)
    // Nothing evaluated the spring for ten seconds: it was settled, so no frames were requested.
    source = 0f
    val first = at(10f)
    assertTrue(abs(first - 1f) < 0.01f, "the idle gap was integrated as one step: $first")
    assertTrue(runtime.isAnimating(10f))
    val next = at(10.016f)
    assertTrue(next < first && next > 0f, "the spring did not start moving: $next")
  }

  /**
   * A host's NaN or infinity as the target settles the spring, whose NaN energy never falls below
   * the stop threshold; the next finite target starts at rest, not with AndroidX's NaN velocity.
   */
  @Test
  fun aNonFiniteTargetSettlesTheSpring() {
    for ((nonFinite, midFlight) in NON_FINITE_CASES) {
      val label = "target $nonFinite, mid-flight $midFlight"
      val spring = springBefore(nonFinite, midFlight)

      spring.frame()

      assertFalse(spring.isAnimating(), "$label: the spring still asks for frames")
    }
  }

  @Test
  fun aFiniteTargetAfterANonFiniteOneStartsAtRest() {
    for ((nonFinite, midFlight) in NON_FINITE_CASES) {
      val label = "target $nonFinite, mid-flight $midFlight"
      val spring = springBefore(nonFinite, midFlight)
      spring.frame()

      val restingValue = spring.retarget(RESTING_TARGET)

      assertEquals(RESTING_TARGET, restingValue, "$label: not where it rests")
      assertFalse(spring.isAnimating(), "$label: the spring moves off its target")
      assertEquals(
        RESTING_TARGET,
        spring.after(seconds = 0.5f),
        "$label: the spring kept a velocity",
      )
    }
  }

  @Test
  fun aSpringRestartedAfterANonFiniteTargetSpringsRatherThanSnaps() {
    for ((nonFinite, midFlight) in NON_FINITE_CASES) {
      val label = "target $nonFinite, mid-flight $midFlight"
      val spring = springBefore(nonFinite, midFlight)
      spring.frame()
      spring.retarget(RESTING_TARGET)

      spring.retarget(0f)
      val moving = spring.frame()

      assertTrue(moving > 0f && moving < RESTING_TARGET, "$label: snapped to $moving")
      assertTrue(spring.isAnimating(), "$label: the spring is not animating")
    }
  }

  /**
   * A spring at rest on 1, or moving towards 0 when [midFlight], whose target then becomes
   * [nonFinite] (one frame evaluated).
   */
  private fun springBefore(nonFinite: Float, midFlight: Boolean): SpringDriver {
    val spring = SpringDriver(startTarget = 1f)
    if (midFlight) {
      spring.retarget(0f)
      assertTrue(spring.isAnimating(), "the spring did not start")
    }
    spring.retarget(nonFinite)
    return spring
  }

  /** A spring runtime driven frame by frame, its target written as a host writes the source. */
  private inner class SpringDriver(startTarget: Float) {
    private val spring = springRuntime()
    private var target = startTarget
    private var seconds = 0f

    init {
      evaluate()
    }

    /** Writes [newTarget] and evaluates one frame later. */
    fun retarget(newTarget: Float): Float {
      target = newTarget
      return frame()
    }

    /** Evaluates one [FRAME_SECONDS] frame later. */
    fun frame(): Float = after(FRAME_SECONDS)

    fun after(seconds: Float): Float {
      this.seconds += seconds
      return evaluate()
    }

    fun isAnimating(): Boolean = spring.isAnimating(seconds)

    private fun evaluate() =
      spring.evaluate(seconds) { word -> if (word.bits == SOURCE_REFERENCE) target else word.value }
  }

  private fun springRuntime() =
    RcFloatExpressionRuntime(
      RcFloatExpression(
        id = 59,
        expression = listOf(RcFloatWord(SOURCE_REFERENCE)),
        animation = SPRING,
      ),
      arrays = { null },
    )

  private companion object {
    /**
     * The captured document's spring: 0, stiffness, damping (critical for this stiffness: 2 *
     * sqrt(1400)), stop threshold, boundary mode.
     */
    val SPRING =
      listOf(
        RcFloatWord.literal(0f),
        RcFloatWord.literal(1400f),
        RcFloatWord.literal(74.83315f),
        RcFloatWord.literal(0.001f),
        RcFloatWord(0),
      )

    /** A 60 Hz frame. */
    const val FRAME_SECONDS = 0.016f

    val NON_FINITE_TARGETS = listOf(Float.NaN, Float.POSITIVE_INFINITY, Float.NEGATIVE_INFINITY)

    /** Each non-finite target, written to a spring at rest and to one in flight. */
    val NON_FINITE_CASES = NON_FINITE_TARGETS.flatMap { target ->
      listOf(target to false, target to true)
    }

    /** A finite target between the others, so a snap and a spring tell apart. */
    const val RESTING_TARGET = 0.5f

    /** A NaN-boxed reference to id 58, the integer `checked` flag in the captured document. */
    const val SOURCE_REFERENCE: Int = 0xff80003a.toInt()
  }
}
