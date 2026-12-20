package ee.schimke.composeai.rcplayer.runtime

import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord

/** Stateful frame evaluator for one AndroidX `FloatExpression`. */
internal class RcFloatExpressionRuntime(
  private val operation: RcFloatExpression,
  arrays: (Int) -> FloatArray?,
) {
  private val evaluator = RcFloatExpressionEvaluator(arrays)
  private val tween = operation.animation?.takeUnless(::isSpring)?.let(::RcFloatAnimation)
  private val spring = operation.animation?.takeIf(::isSpring)?.let(::RcSpringAnimation)
  private var lastTarget = Float.NaN
  private var lastChange = Float.NaN

  fun evaluate(timeSeconds: Float, resolve: (RcFloatWord) -> Float): Float {
    val target = evaluator.evaluate(operation.expression, resolve = resolve)
    if (tween == null && spring == null) return target
    if (target != lastTarget) {
      if (lastTarget.isNaN()) {
        tween?.let { animation ->
          animation.setTarget(target)
          if (animation.initialValue.isNaN()) animation.setInitial(target)
        }
        // AndroidX `FloatExpression` starts a spring *settled* at its first target and only springs
        // toward later ones. Starting it from rest at 0 instead animated every spring-driven value
        // in from zero on the first frame: a `remote-m3` split toggle row, whose selection progress
        // is a spring over a constant `checked` flag, drew unchecked and dimmed in a still.
        spring?.settleAt(target, timeSeconds)
      } else {
        // A reactive target can change before the previous tween settles. Continue from the
        // displayed value, as the embedded player's Animatable does, rather than jumping to the
        // target of the interrupted animation; a reversal runs only for the share it retraces.
        tween?.retarget(timeSeconds - lastChange, target)
        spring?.retarget(target, timeSeconds)
      }
      lastTarget = target
      lastChange = timeSeconds
    }
    if (lastChange.isNaN()) lastChange = timeSeconds
    return tween?.value(timeSeconds - lastChange) ?: spring!!.value(timeSeconds)
  }

  /**
   * Takes over [previous]'s animation, a runtime of the version before this one whose expression is
   * this one's: a tween or spring under way carries on from where it was rather than restarting.
   */
  fun adopt(previous: RcFloatExpressionRuntime) {
    lastTarget = previous.lastTarget
    lastChange = previous.lastChange
    val tween = tween
    val before = previous.tween
    if (tween != null && before != null) tween.adopt(before)
    val spring = spring
    val springBefore = previous.spring
    if (spring != null && springBefore != null) spring.adopt(springBefore)
  }

  val hasAnimation: Boolean
    get() = tween != null || spring != null

  fun isAnimating(timeSeconds: Float): Boolean =
    tween?.let { !lastChange.isNaN() && it.isRunning(timeSeconds - lastChange) }
      ?: spring?.isRunning()
      ?: false

  private fun isSpring(words: List<RcFloatWord>): Boolean = words.size > 4 && words[0].value == 0f
}
