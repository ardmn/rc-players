package ee.schimke.composeai.rcplayer.runtime

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcValueFloatExpressionChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import kotlin.math.abs
import kotlin.math.sqrt
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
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
val RcFloatExpressionRuntimeTest by testSuite {
  testFixture {
    object {
      var source = 1f

      val runtime =
        RcFloatExpressionRuntime(
          RcFloatExpression(
            id = ANIMATED_ID,
            expression = listOf(RcFloatWord(SOURCE_REFERENCE)),
            animation = SPRING,
          ),
          arrays = { null },
        )

      fun at(seconds: Float): Float =
        runtime.evaluate(seconds) { word ->
          if (word.bits == SOURCE_REFERENCE) source else word.value
        }
    }
  } asContextForEach
    {
      test("a tween retargets from its current value") {
        var target = 0f
        val tween =
          RcFloatExpressionRuntime(
            RcFloatExpression(
              ANIMATED_ID,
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
        // Reversed halfway, it retraces half the range in half the duration.
        assertEquals(25f, at(1.75f), 0.01f)
        assertEquals(0f, at(2f))
      }

      test("a reversed tween returns in the share of the duration it retraces") {
        var target = 0f
        val tween = linearTween()
        fun at(time: Float) = tween.evaluate(time) { target }
        at(0f)
        target = 100f
        at(1f)
        assertEquals(90f, at(1.9f), 0.01f)
        target = 0f
        at(1.9f)
        // 90 of 100 to retrace: 0.9 s, not the whole second.
        assertEquals(45f, at(2.35f), 0.01f)
        assertEquals(0f, at(2.8f))
        assertFalse(tween.isAnimating(2.8f))
      }

      test("a tween reversed just after starting returns almost at once") {
        var target = 0f
        val tween = linearTween()
        fun at(time: Float) = tween.evaluate(time) { target }
        at(0f)
        target = 100f
        at(1f)
        assertEquals(10f, at(1.1f), 0.01f)
        target = 0f
        at(1.1f)
        assertEquals(0f, at(1.2f))
      }

      test("a retarget that keeps going runs the whole duration") {
        var target = 0f
        val tween = linearTween()
        fun at(time: Float) = tween.evaluate(time) { target }
        at(0f)
        target = 100f
        at(1f)
        assertEquals(50f, at(1.5f), 0.01f)
        target = 150f
        at(1.5f)
        assertEquals(100f, at(2f), 0.01f)
        assertEquals(150f, at(2.5f))
      }

      test("a retarget after the tween settled runs the whole duration") {
        var target = 0f
        val tween = linearTween()
        fun at(time: Float) = tween.evaluate(time) { target }
        at(0f)
        target = 100f
        at(1f)
        assertEquals(100f, at(2.5f))
        target = 0f
        at(3f)
        assertEquals(50f, at(3.5f), 0.01f)
        assertEquals(0f, at(4f))
      }

      test("a second reversal is measured against the shortened leg") {
        var target = 0f
        val tween = linearTween()
        fun at(time: Float) = tween.evaluate(time) { target }
        at(0f)
        target = 100f
        at(1f)
        assertEquals(80f, at(1.8f), 0.01f)
        target = 0f
        at(1.8f)
        // The way back runs 0.8 s. Turned again 0.4 s in, at 40, the climb covers 60 of the
        // interrupted leg's 80, so it runs 0.75 of the duration.
        assertEquals(40f, at(2.2f), 0.01f)
        target = 100f
        at(2.2f)
        assertEquals(64f, at(2.5f), 0.01f)
        assertEquals(100f, at(3f))
      }

      test("pinning one tween leaves the other tween requesting frames") {
        val sourceName = "target"
        val firstName = "first"
        val secondName = "second"
        val sourceId = 58
        val firstId = 59
        val secondId = 60
        val initial = 0f
        val target = 100f
        val pinned = 25f
        val linear = RcFloatWord(4)
        val animation = listOf(RcFloatWord.literal(1f), linear)
        val first = RcFloatExpression(firstId, listOf(RcFloatWord(SOURCE_REFERENCE)), animation)
        val second = RcFloatExpression(secondId, listOf(RcFloatWord(SOURCE_REFERENCE)), animation)
        val state =
          RcPlayerState(
            RcDocument(
              RcHeader(RcVersion(1, 0, 0)),
              listOf(
                RcFloatConstant(id = sourceId, value = RcFloatWord.literal(initial)),
                RcNamedVariable(
                  id = sourceId,
                  type = RcNamedVariable.FLOAT_TYPE,
                  name = sourceName,
                ),
                RcNamedVariable(id = firstId, type = RcNamedVariable.FLOAT_TYPE, name = firstName),
                RcNamedVariable(
                  id = secondId,
                  type = RcNamedVariable.FLOAT_TYPE,
                  name = secondName,
                ),
                first,
                second,
              ),
            ),
          )

        state.beginFrame(timeSeconds = 0f)
        state.applyFloatExpression(first)
        state.applyFloatExpression(second)
        state.setNamedValue(sourceName, RcNamedValue.FloatValue(target))
        state.beginFrame(timeSeconds = 1f)
        state.applyFloatExpression(first)
        state.applyFloatExpression(second)
        assertTrue(state.hasActiveFloatAnimations)
        state.setNamedValue(firstName, RcNamedValue.FloatValue(pinned))
        assertTrue(state.hasActiveFloatAnimations)
        state.beginFrame(timeSeconds = 1.5f)
        state.applyFloatExpression(first)
        state.applyFloatExpression(second)
        assertEquals(pinned, state.float(firstId))
        assertEquals(target / 2, state.float(secondId))
        assertFailsWith<IllegalArgumentException> {
          state.withNamedFloatOverride(name = secondName, value = pinned) {
            throw IllegalArgumentException("frame refused")
          }
        }
        assertTrue(state.hasActiveFloatAnimations)
        assertEquals(target / 2, state.float(secondId))

        state.setNamedValue(secondName, RcNamedValue.FloatValue(pinned))
        assertFalse(state.hasActiveFloatAnimations)
        state.clearNamedValue(firstName)
        assertTrue(state.hasActiveFloatAnimations)
        state.setNamedValue(firstName, RcNamedValue.FloatValue(pinned))
        assertFalse(state.hasActiveFloatAnimations)
        state.adoptFloat(id = firstId, value = pinned)
        assertTrue(state.hasActiveFloatAnimations)
      }

      test("a tween first evaluated by an action retains its existing pin") {
        val tweenName = "tween"
        val actionOutputId = 61
        val sourceId = 58
        val pinned = 10f
        val tween =
          RcFloatExpression(
            id = ANIMATED_ID,
            expression = listOf(RcFloatWord(SOURCE_REFERENCE)),
            animation = listOf(RcFloatWord.literal(1f), RcFloatWord(4)),
          )
        val state =
          RcPlayerState(
            RcDocument(
              RcHeader(RcVersion(1, 0, 0)),
              listOf(
                tween,
                RcNamedVariable(
                  id = ANIMATED_ID,
                  type = RcNamedVariable.FLOAT_TYPE,
                  name = tweenName,
                ),
                RcFloatConstant(id = sourceId, value = RcFloatWord.literal(0f)),
              ),
            ),
          )
        val action =
          RcClickActionBlock(
            children =
              listOf(
                RcLinkedNode.Operation(
                  RcValueFloatExpressionChangeAction(
                    targetValueId = actionOutputId,
                    expressionId = ANIMATED_ID,
                  ),
                ),
              ),
          )

        state.setNamedValue(tweenName, RcNamedValue.FloatValue(pinned))
        state.executeClick(action)
        state.setFloat(id = sourceId, value = pinned)
        state.beginFrame(timeSeconds = 1f)
        state.executeClick(action)

        assertFalse(state.hasActiveFloatAnimations)
        state.clearNamedValue(tweenName)
        assertTrue(state.hasActiveFloatAnimations)
      }

      test("a spring starts settled at its first target") {
        assertEquals(1f, at(0f))
        assertFalse(runtime.isAnimating(0f), "a spring at its first target has nothing to animate")
        assertEquals(1f, at(5f))
      }

      test("a spring converges at coarse frame intervals") {
        source = 0f
        at(0f)
        source = 1f
        // 100ms frames — a test clock's step, or a stalled device. Each step is ~3.7 radians of
        // this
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

      test("a retarget after idle springs from now rather than jumping") {
        at(0f)
        // Nothing evaluated the spring for ten seconds: it was settled, so no frames were
        // requested.
        source = 0f
        val first = at(10f)
        assertTrue(abs(first - 1f) < 0.01f, "the idle gap was integrated as one step: $first")
        assertTrue(runtime.isAnimating(10f))
        val next = at(10.016f)
        assertTrue(next < first && next > 0f, "the spring did not start moving: $next")
      }

      test("a spring NaN at startup settles on the first finite target") {
        val spring = SpringFrames(target = Float.NaN, firstFrameSeconds = FRAME_SECONDS)
        repeat(STARTUP_NAN_FRAMES - 1) { spring.nextFrame() }

        assertTrue(spring.animatedValue.isNaN(), "${spring.animatedValue}")
        assertFalse(spring.requestsFrames, "a spring towards NaN asks for frames")
        spring.target = HALF_DONE
        spring.assertSettlesQuietlyAt(HALF_DONE)
      }

      test("a spring NaN mid motion settles on the next finite target") {
        assertRecoversFromNonFiniteTargetMidMotion(Float.NaN)
      }

      test("a spring infinite mid motion settles on the next finite target") {
        assertRecoversFromNonFiniteTargetMidMotion(Float.POSITIVE_INFINITY)
      }

      test("a spring negative infinite mid motion settles on the next finite target") {
        assertRecoversFromNonFiniteTargetMidMotion(Float.NEGATIVE_INFINITY)
      }

      test("a settled spring NaN for two frames settles on the next finite target") {
        assertRecoversFromNonFiniteTargetsWhileSettled(Float.NaN)
      }

      test("a settled spring infinite for two frames settles on the next finite target") {
        assertRecoversFromNonFiniteTargetsWhileSettled(Float.POSITIVE_INFINITY)
      }

      test("a spring infinite at startup settles on the first finite target") {
        val spring = SpringFrames(target = Float.POSITIVE_INFINITY, firstFrameSeconds = 0f)

        assertEquals(Float.POSITIVE_INFINITY, spring.animatedValue)
        assertFalse(spring.requestsFrames, "a spring at infinity asks for frames")
        spring.target = HALF_DONE
        spring.assertSettlesQuietlyAt(HALF_DONE)
      }

      test("a settled spring infinite for one frame springs to the next finite target") {
        val spring = SpringFrames(target = 1f, firstFrameSeconds = FRAME_SECONDS)
        spring.target = Float.POSITIVE_INFINITY
        spring.nextFrame()
        assertEquals(1f, spring.animatedValue)

        spring.target = HALF_DONE
        spring.nextFrame()

        assertTrue(
          spring.animatedValue in HALF_DONE + MID_MOTION_MARGIN..<1f,
          "snapped to ${spring.animatedValue}",
        )
        spring.assertSettlesQuietlyAt(HALF_DONE)
      }

      test(
        "a settled spring towards NaN keeps its value on the first frame and asks for no frame",
      ) {
        val spring = SpringFrames(target = 1f, firstFrameSeconds = FRAME_SECONDS)

        spring.target = Float.NaN
        spring.nextFrame()

        assertEquals(1f, spring.animatedValue)
        assertFalse(spring.requestsFrames, "a spring towards NaN asks for frames")
      }
    }
}

/** The [SPRING] runtime over one host value, evaluated at [FRAME_SECONDS] steps from its first. */
private class SpringFrames(var target: Float, firstFrameSeconds: Float) {
  private val runtime =
    RcFloatExpressionRuntime(
      RcFloatExpression(
        id = ANIMATED_ID,
        expression = listOf(RcFloatWord(SOURCE_REFERENCE)),
        animation = SPRING,
      ),
      arrays = { null },
    )
  var seconds = firstFrameSeconds
    private set

  var animatedValue = evaluate()
    private set

  /** Whether the player must draw another frame: what `hasActiveFloatAnimations` reads. */
  val requestsFrames: Boolean
    get() = runtime.isAnimating(seconds)

  fun nextFrame() {
    seconds += FRAME_SECONDS
    animatedValue = evaluate()
  }

  private fun evaluate(): Float = runtime.evaluate(seconds) { target }
}

/** The animated value's id in the captured document. */
private const val ANIMATED_ID = 59

/** A NaN-boxed reference to id 58, the integer `checked` flag in the captured document. */
private const val SOURCE_REFERENCE: Int = 0xff80003a.toInt()

/** The spring's stiffness: `remote-m3`'s selection controls and the CL's spring spec. */
private const val STIFFNESS = 1400f

/** Critical damping for [STIFFNESS] at mass 1, as the CL derives it. */
private val CRITICAL_DAMPING = 2 * sqrt(STIFFNESS)

/** How close the spring must stay to its rest value to stop, in the spring spec. */
private const val STOP_THRESHOLD = 0.001f

/** AndroidX's five-word spring description: 0, stiffness, damping, threshold, boundary mode. */
private val SPRING =
  listOf(
    RcFloatWord.literal(0f),
    RcFloatWord.literal(STIFFNESS),
    RcFloatWord.literal(CRITICAL_DAMPING),
    RcFloatWord.literal(STOP_THRESHOLD),
    RcFloatWord(0),
  )

/** One frame at about 60 fps. */
private const val FRAME_SECONDS = 0.016f

/** Frames in about one second at [FRAME_SECONDS]. */
private const val FRAMES_PER_SECOND = 60

/** How far a value must be from both ends of a move to count as mid-motion, not snapped. */
private const val MID_MOTION_MARGIN = 0.05f

/** How close a value must be to its target after a second of frames. */
private const val SETTLED_TOLERANCE = 0.001f

/** How close a value must stay to its target while no frames are requested. */
private const val QUIET_TOLERANCE = 0.0001f

/** The CL's `done 1 / total 2`. */
private const val HALF_DONE = 0.5f

/** The CL's frames towards 1 before a move counts as mid-motion. */
private const val FRAMES_TO_MID_MOTION = 5

/** The CL's frames of `0 / 0` at startup. */
private const val STARTUP_NAN_FRAMES = 3

private fun linearTween() =
  RcFloatExpressionRuntime(
    RcFloatExpression(
      ANIMATED_ID,
      listOf(RcFloatWord(SOURCE_REFERENCE)),
      listOf(RcFloatWord.literal(1f), RcFloatWord(4)),
    ),
    { null },
  )

private fun assertRecoversFromNonFiniteTargetMidMotion(nonFinite: Float) {
  val spring = SpringFrames(target = 0f, firstFrameSeconds = FRAME_SECONDS)
  spring.target = 1f
  repeat(FRAMES_TO_MID_MOTION) { spring.nextFrame() }
  assertTrue(
    spring.animatedValue in MID_MOTION_MARGIN..1f - MID_MOTION_MARGIN,
    "${spring.animatedValue}",
  )

  spring.target = nonFinite
  spring.nextFrame()

  assertTrue(spring.animatedValue.isNaN(), "towards $nonFinite: ${spring.animatedValue}")
  assertFalse(spring.requestsFrames, "a spring towards $nonFinite asks for frames")
  spring.target = 1f
  spring.assertSettlesQuietlyAt(1f)
}

private fun assertRecoversFromNonFiniteTargetsWhileSettled(nonFinite: Float) {
  val spring = SpringFrames(target = 1f, firstFrameSeconds = FRAME_SECONDS)
  assertEquals(1f, spring.animatedValue)

  spring.target = nonFinite
  repeat(2) { spring.nextFrame() }

  assertTrue(spring.animatedValue.isNaN(), "towards $nonFinite: ${spring.animatedValue}")
  assertFalse(spring.requestsFrames, "a spring towards $nonFinite asks for frames")
  spring.target = HALF_DONE
  spring.assertSettlesQuietlyAt(HALF_DONE)
}

/**
 * CL 4474215's `assertSettlesQuietly`: after a second of frames the value is within
 * [SETTLED_TOLERANCE] of [expected]; through a further second it asks for no frame and stays within
 * [QUIET_TOLERANCE].
 */
private fun SpringFrames.assertSettlesQuietlyAt(expected: Float) {
  repeat(FRAMES_PER_SECOND) { nextFrame() }
  assertEquals(expected, animatedValue, SETTLED_TOLERANCE)
  repeat(FRAMES_PER_SECOND) {
    nextFrame()
    assertFalse(requestsFrames, "asked for a frame at t=$seconds")
    assertEquals(expected, animatedValue, QUIET_TOLERANCE)
  }
}
