/*
 * Copyright 2026 The Android Open Source Project
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *      http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */
package ee.schimke.composeai.rcplayer.runtime

// lint-ok: R37 attribution. Ported from AndroidX compose/remote at 6640f95471fa (Apache 2.0, see
// the notice above), because the Kotlin and Swift players must click as the View player does:
// https://cs.android.com/androidx/platform/frameworks/support/+/6640f95471fa:compose/remote/remote-core/src/main/java/androidx/compose/remote/core/operations/layout/ClickModifierOperation2.java
// https://cs.android.com/androidx/platform/frameworks/support/+/6640f95471fa:compose/remote/remote-core/src/main/java/androidx/compose/remote/core/operations/layout/MultiClickModifierOperation2.java

/**
 * The `RemoteContext` values the click machines read (`getDoubleTapSlop` and the like,
 * `MultiClickModifierOperation2.java:398`). The router has no default; every value must be
 * positive, and the slop finite.
 */
internal data class RcTapConfig(
  val doubleTapSlop: Float,
  val longPressTimeoutMillis: Long,
  val doubleTapTimeoutMillis: Long,
) {
  init {
    require(doubleTapSlop.isFinite() && doubleTapSlop > 0f) { "doubleTapSlop: $doubleTapSlop" }
    require(longPressTimeoutMillis > 0) { "longPressTimeoutMillis: $longPressTimeoutMillis" }
    require(doubleTapTimeoutMillis > 0) { "doubleTapTimeoutMillis: $doubleTapTimeoutMillis" }
  }
}

/** [to] minus [from], saturating at the `Long` range instead of wrapping to the other sign. */
private fun elapsedMillis(from: Long, to: Long): Long {
  val difference = to - from
  val overflowed = ((to xor from) and (to xor difference)) < 0
  return when {
    !overflowed -> difference
    to >= 0 -> Long.MAX_VALUE
    else -> Long.MIN_VALUE
  }
}

/** A position in the coordinates of one click modifier's frame. */
internal data class RcLocalPoint(val x: Float, val y: Float)

/**
 * What a machine did with an event: whether it [consumes] it for the modifiers after it, and where
 * its actions must run ([firedAt]), or null when they must not.
 */
internal class RcClickStep(val consumes: Boolean, val firedAt: RcLocalPoint? = null)

/**
 * The press and first-tap state of one click modifier. It decides and returns; it never runs an
 * action. A CLICK decides as a SINGLE does (`ClickModifierOperation2.java:207-218`), except that it
 * may press again while pressed.
 */
internal class RcClickMachine(val type: RcClickActionType, private val config: RcTapConfig) {
  private var press: Press? = null
  private var firstTap: Tap? = null

  /** Whether a press is in flight, from its down to its up, cancel or move out. */
  private val isPressed: Boolean
    get() = press != null

  /**
   * When to look at a pending long press, or null when none is pending. It is due when the elapsed
   * time reaches the timeout (`MultiClickModifierOperation2.java:476-478`); this saturates.
   */
  var wakeAtMillis: Long? = null
    private set

  /** The pointer that pressed, or null when not pressed. */
  val pointer: Int?
    get() = press?.pointer

  /**
   * Starts a press by [pointer] unless [consumed] or pressed; CLICK has no pressed guard
   * (`MultiClickModifierOperation2.java:375-377` against `ClickModifierOperation2.java:207-211`).
   */
  fun onDown(timeMillis: Long, point: RcLocalPoint, consumed: Boolean, pointer: Int): Boolean {
    if (consumed || (isPressed && type != RcClickActionType.CLICK)) return false
    val isSecondTap =
      type == RcClickActionType.DOUBLE &&
        firstTap?.pairsWith(downTimeMillis = timeMillis, point = point) == true
    press =
      Press(
        downTimeMillis = timeMillis,
        downPoint = point,
        isSecondTap = isSecondTap,
        pointer = pointer,
      )
    if (type == RcClickActionType.LONG) {
      // A sum that overflows wraps below the down time: no press reaches that deadline.
      wakeAtMillis =
        (timeMillis + config.longPressTimeoutMillis).takeIf { it >= timeMillis } ?: Long.MAX_VALUE
    }
    return when (type) {
      RcClickActionType.SINGLE,
      RcClickActionType.CLICK -> true
      RcClickActionType.DOUBLE -> isSecondTap
      RcClickActionType.LONG -> false
    }
  }

  /**
   * Ends the press (`MultiClickModifierOperation2.java:408-457`); no click if [consumed] or not
   * [visible]; a LONG up only consumes. Only the pressing pointer ends a SINGLE, LONG or DOUBLE
   * (`:415`), any a CLICK. A null [point] (component gone) clicks nothing.
   */
  fun onUp(
    timeMillis: Long,
    point: RcLocalPoint?,
    consumed: Boolean,
    visible: Boolean,
    pointer: Int,
  ): RcClickStep {
    val current = press ?: return NOTHING
    if (type != RcClickActionType.CLICK && current.pointer != pointer) return NOTHING
    val isLongPressDue = wakeAtMillis != null && current.isLongPressDue(timeMillis)
    press = null
    wakeAtMillis = null
    val clickPoint = point?.takeUnless { consumed || !visible }
    return when (type) {
      RcClickActionType.SINGLE,
      RcClickActionType.CLICK -> clickAt(clickPoint)
      RcClickActionType.LONG -> upOfLongPress(press = current, isLongPressDue = isLongPressDue)
      RcClickActionType.DOUBLE ->
        if (current.isSecondTap) {
          firstTap = null
          clickAt(clickPoint)
        } else {
          firstTap = point?.let { Tap(upTimeMillis = timeMillis, upPoint = it) }
          NOTHING
        }
    }
  }

  /**
   * Cancels the press on a [consumed] move of any pointer (`MultiClickModifierOperation2.java:330`)
   * or a move of its own pointer out of the frame (`:351`; any pointer for a CLICK), unless its
   * long press already fired.
   */
  fun onMove(inBounds: Boolean, consumed: Boolean, pointer: Int) {
    if (press?.longPressPerformed == true) return
    if (consumed || (!inBounds && (type == RcClickActionType.CLICK || press?.pointer == pointer))) {
      cancelPress()
    }
  }

  /**
   * Ends the press without a click and keeps an earlier first tap
   * (`MultiClickModifierOperation2.java:489-498`).
   */
  fun cancelPress() {
    press = null
    wakeAtMillis = null
  }

  /** Forgets the first tap, which a long press elsewhere has made no longer a first tap. */
  fun forgetFirstTap() {
    firstTap = null
  }

  /**
   * Performs a pending long press when it is due at [timeMillis] and the component is [visible]
   * (`MultiClickModifierOperation2.java:465-487, :546-551`); returns where its down was, or null
   * when it did not run. One that is not visible stays pending.
   */
  fun onDeadline(timeMillis: Long, visible: Boolean): RcLocalPoint? {
    val current = press ?: return null
    if (wakeAtMillis == null || !current.isLongPressDue(timeMillis) || !visible) return null
    current.longPressPerformed = true
    wakeAtMillis = null
    return current.downPoint
  }

  private fun upOfLongPress(press: Press, isLongPressDue: Boolean) =
    if (press.longPressPerformed || isLongPressDue) RcClickStep(consumes = true) else NOTHING

  private fun clickAt(point: RcLocalPoint?) =
    if (point == null) NOTHING else RcClickStep(consumes = true, firedAt = point)

  private inner class Press(
    val downTimeMillis: Long,
    val downPoint: RcLocalPoint,
    val isSecondTap: Boolean,
    val pointer: Int,
    var longPressPerformed: Boolean = false,
  ) {
    /** The elapsed time reaches the timeout (`MultiClickModifierOperation2.java:476-478`). */
    fun isLongPressDue(timeMillis: Long) =
      elapsedMillis(from = downTimeMillis, to = timeMillis) >= config.longPressTimeoutMillis
  }

  /** The up of a DOUBLE's first tap (`MultiClickModifierOperation2.java:132-142`). */
  private inner class Tap(val upTimeMillis: Long, val upPoint: RcLocalPoint) {
    /**
     * Inclusive timeout (`MultiClickModifierOperation2.java:398`), strict distance from the last up
     * (`MultiClickModifierOperation2.java:512-517`).
     */
    fun pairsWith(downTimeMillis: Long, point: RcLocalPoint): Boolean {
      val dx = point.x - upPoint.x
      val dy = point.y - upPoint.y
      return elapsedMillis(from = upTimeMillis, to = downTimeMillis) <=
        config.doubleTapTimeoutMillis &&
        dx * dx + dy * dy < config.doubleTapSlop * config.doubleTapSlop
    }
  }

  private companion object {
    val NOTHING = RcClickStep(consumes = false)
  }
}
