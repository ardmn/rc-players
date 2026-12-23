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

// Fixtures for the click router tests: AndroidX 6640f95471fa tests drive a 100x100 box at the
// origin with the `ViewConfiguration` values below (`MultiClickModifierOperationTest.kt`).

/** `ViewConfiguration` values the AndroidX View player reads, in px and ms at density 1. */
internal const val DOUBLE_TAP_SLOP_PX = 100f
internal const val LONG_PRESS_TIMEOUT_MILLIS = 500L
internal const val DOUBLE_TAP_TIMEOUT_MILLIS = 300L

/** Player uptime is far above the double-tap timeout, unlike AndroidX's initial last-up of 0. */
internal const val PLAYER_UPTIME_MILLIS = 9_000L

/** Down-to-up time of a tap in AndroidX's `dispatchSingleTap` helper. */
internal const val TAP_HOLD_MILLIS = 10L

/** A hold well past the long-press timeout, as AndroidX's `dispatchLongPress` default (600 ms). */
internal const val LONG_HOLD_MILLIS = 600L

/** The pause between two taps of a double tap in AndroidX's `dispatchDoubleTap`. */
internal const val QUICK_GAP_MILLIS = 50L

/** Where AndroidX's tests tap inside a 100x100 box at the origin. */
internal const val INSIDE_X = 25f
internal const val INSIDE_Y = 35f
internal const val BOX_SIZE_PX = 100f

/** Inside both a 50x50 and a 100x100 box at the origin. */
internal const val INSIDE_NARROW_BOX_PX = 25f

/** Past the 50x50 box but inside a 100x100 one. */
internal const val BEYOND_NARROW_BOX_X = 75f

/** Just inside / just past the right edge of the 100x100 box, within the 200x200 outer one. */
internal const val NEAR_INNER_EDGE_X = 95f
internal const val BEYOND_INNER_EDGE_PX = 105f

/** Margin around the long-press timeout, and the delay of a press nested in an action. */
internal const val TIMEOUT_MARGIN_MILLIS = 100L

/** How far a frame shifts between a down and its up. */
internal const val FRAME_SHIFT_PX = 10f

/** Inside the 200x200 outer box of [nested] and outside its 100x100 inner box. */
internal const val OUTER_ONLY_PX = 150f

/** Where a second box starts: far enough right of the first one not to overlap it. */
internal const val SECOND_BOX_LEFT_PX = 200f

/** A point on the root only, outside every box the tests build. */
internal const val OUTSIDE_EVERY_BOX_PX = 300f

/** Where AndroidX's drag tests release: outside the 100x100 box. */
internal const val OUTSIDE_X = 175f

/** Inside the 100x100 box and far past the touch slop from [INSIDE_X], [INSIDE_Y]. */
internal const val FAR_INSIDE_X = 90f
internal const val FAR_INSIDE_Y = 90f

/** The document root: big enough that every point the tests use is on the hit path's root. */
internal const val DOCUMENT_SIZE_PX = 400f

internal val androidxDefaultConfig =
  RcTapConfig(
    doubleTapSlop = DOUBLE_TAP_SLOP_PX,
    longPressTimeoutMillis = LONG_PRESS_TIMEOUT_MILLIS,
    doubleTapTimeoutMillis = DOUBLE_TAP_TIMEOUT_MILLIS,
  )

/** A square in window coordinates: [left] and [top] are where it starts. */
internal fun boxFrame(
  size: Float = BOX_SIZE_PX,
  left: Float = 0f,
  top: Float = 0f,
): RectFrame = RectFrame(left = left, top = top, width = size, height = size)

internal fun modifier(type: RcClickActionType, name: String, frame: RectFrame = boxFrame()) =
  RectModifier(type = type, name = name, frame = frame)

/** A node whose bounds are [frame]; its modifiers answer in their own frames. */
internal fun node(
  key: String,
  frame: RectFrame = boxFrame(),
  vararg modifiers: RectModifier,
  children: List<RectNode> = emptyList(),
  visible: Boolean = true,
  otherHandlerFrames: List<RectFrame> = emptyList(),
  paintOrder: List<RectNode>? = null,
) =
  RectNode(
    key = key,
    frame = frame,
    visible = visible,
    modifiers = modifiers.toList(),
    children = children,
    otherHandlerFrames = otherHandlerFrames,
    paintOrder = paintOrder,
  )

internal fun document(vararg children: RectNode) =
  node("document", boxFrame(DOCUMENT_SIZE_PX), children = children.toList())

/** Node keys of [nested]. */
internal const val OUTER_NODE_KEY = "outer"
internal const val INNER_NODE_KEY = "inner"

/** An outer box (0..200) holding an inner one (0..100); a null type leaves that box plain. */
internal fun nested(outer: RcClickActionType?, inner: RcClickActionType?): RectNode {
  val outerFrame = boxFrame(size = 2 * BOX_SIZE_PX)
  val innerNode =
    node(
      INNER_NODE_KEY,
      boxFrame(),
      *listOfNotNull(inner?.let { modifier(it, "inner") }).toTypedArray(),
    )
  return node(
    OUTER_NODE_KEY,
    outerFrame,
    *listOfNotNull(outer?.let { modifier(it, "outer", outerFrame) }).toTypedArray(),
    children = listOf(innerNode),
  )
}

/**
 * A box with `onSingleClick`, `onLongClick` and `onDoubleClick` in `combinedClickable`'s order
 * (`compose/remote/remote-core/doc/POINTER_INPUT.md:382`). Modifier names are `single`, `long`,
 * `double`, or `aSingle` and so on for a box with a [namePrefix].
 */
internal fun combinedBox(
  key: String = "box",
  frame: RectFrame = boxFrame(),
  namePrefix: String = "",
) =
  node(
    key,
    frame,
    modifier(RcClickActionType.SINGLE, named(namePrefix, "single"), frame),
    modifier(RcClickActionType.LONG, named(namePrefix, "long"), frame),
    modifier(RcClickActionType.DOUBLE, named(namePrefix, "double"), frame),
  )

private fun named(prefix: String, base: String) =
  if (prefix.isEmpty()) base else prefix + base.replaceFirstChar { it.uppercase() }

/** One modifier that ran: its node, name, kind, and position local to its frame. */
internal data class Fired(
  val nodeKey: String,
  val name: String,
  val type: RcClickActionType,
  val localX: Float,
  val localY: Float,
)

/**
 * One document on one [RcPointerRouter] with the adapter's job: after each call it records the
 * returned clicks in [fired] and runs their [onFired] actions, which may call [relayout]. With
 * [deliverWakes] false a long press is found by the next event; with true at its deadline.
 */
internal class TapFlow(
  root: RectNode,
  config: RcTapConfig = androidxDefaultConfig,
  private val deliverWakes: Boolean = false,
) {
  private val layout = RectLayout(root, config)
  private var lastEventMillis = Long.MIN_VALUE
  val fired = mutableListOf<Fired>()
  private val actions = mutableMapOf<Pair<Any, Any>, (localX: Float, localY: Float) -> Unit>()
  private val router = RcPointerRouter(layout.targetOf(root))

  val wakeAtMillis: Long?
    get() = router.wakeAtMillis

  /** Runs [action] each time modifier [name] of node [nodeKey] fires, after the call that fired. */
  fun onFired(nodeKey: String, name: String, action: (localX: Float, localY: Float) -> Unit) {
    actions[nodeKey to name] = action
  }

  /** [pointer] is the finger, 0..31. */
  fun down(
    timeMillis: Long,
    x: Float = INSIDE_X,
    y: Float = INSIDE_Y,
    consumedAt: String? = null,
    consumerPosition: Int = LISTED_AFTER_ALL_MODIFIERS,
    pointer: Int = 0,
  ): Boolean {
    deliverWakeBefore(timeMillis)
    val result =
      router.down(
        timeMillis = timeMillis,
        x = x,
        y = y,
        pointer = pointer,
        consumedAt = consumedAt,
        consumerPosition = consumerPosition,
      )
    run(result.fired)
    return result.isClaimed
  }

  fun move(timeMillis: Long, x: Float, y: Float, consumed: Boolean = false, pointer: Int = 0) {
    deliverWakeBefore(timeMillis)
    run(
      router.move(timeMillis = timeMillis, x = x, y = y, pointer = pointer, consumed = consumed),
    )
  }

  fun up(
    timeMillis: Long,
    x: Float = INSIDE_X,
    y: Float = INSIDE_Y,
    consumedAt: String? = null,
    consumerPosition: Int = LISTED_AFTER_ALL_MODIFIERS,
    pointer: Int = 0,
  ) {
    deliverWakeBefore(timeMillis)
    run(
      router.up(
        timeMillis = timeMillis,
        x = x,
        y = y,
        pointer = pointer,
        consumedAt = consumedAt,
        consumerPosition = consumerPosition,
      ),
    )
  }

  /** Moves, and returns how many local points each component was asked for during the move. */
  fun moveCountingLocalPoints(
    timeMillis: Long,
    x: Float,
    y: Float,
    pointer: Int = 0,
  ): Map<String, Int> {
    layout.takeLocalPointCalls()
    move(timeMillis = timeMillis, x = x, y = y, pointer = pointer)
    return layout.takeLocalPointCalls()
  }

  fun cancel(timeMillis: Long) {
    deliverWakeBefore(timeMillis)
    run(router.cancel(timeMillis = timeMillis))
  }

  /** The adapter's delay fired at [timeMillis]. */
  fun wake(timeMillis: Long) {
    lastEventMillis = maxOf(lastEventMillis, timeMillis)
    run(router.onDeadline(timeMillis = timeMillis))
  }

  fun tap(
    downAt: Long,
    x: Float = INSIDE_X,
    y: Float = INSIDE_Y,
    holdMillis: Long = TAP_HOLD_MILLIS,
    pointer: Int = 0,
  ) {
    down(downAt, x, y, pointer = pointer)
    up(downAt + holdMillis, x, y, pointer = pointer)
  }

  fun relayout(root: RectNode) = layout.set(root)

  fun replaceDocument(root: RectNode) {
    layout.startNewDocument(root)
    router.replaceDocument(layout.targetOf(root))
  }

  /** Whether the click found a modifier to run. */
  fun semanticClick(node: RectNode): Boolean {
    val clicks = router.semanticClick(node.key)
    run(clicks)
    return clicks.isNotEmpty()
  }

  /** Wakes due by [timeMillis], each once: a wake the router keeps asking for is unreachable. */
  private fun deliverWakeBefore(timeMillis: Long) {
    var lastWakeAt: Long? = null
    while (deliverWakes) {
      val wakeAt = router.wakeAtMillis?.takeIf { it <= timeMillis && it != lastWakeAt } ?: break
      lastWakeAt = wakeAt
      run(router.onDeadline(timeMillis = maxOf(wakeAt, lastEventMillis)))
    }
    lastEventMillis = maxOf(lastEventMillis, timeMillis)
  }

  private fun run(clicks: List<RcFiredClick>) {
    clicks.forEach { click ->
      fired +=
        Fired(
          nodeKey = click.nodeKey.toString(),
          name = click.modifierKey.toString(),
          type = click.type,
          localX = click.at.x,
          localY = click.at.y,
        )
      actions[click.nodeKey to click.modifierKey]?.invoke(click.at.x, click.at.y)
    }
  }
}

/** The names of the modifiers that ran, in order. */
internal val TapFlow.ran: List<String>
  get() = fired.map { it.name }

/** A router over a live layout of [root]. */
internal fun routerOn(config: RcTapConfig, root: RectNode) =
  RcPointerRouter(RectLayout(root, config).let { it.targetOf(root) })

internal fun rcHitPath(root: RectNode, x: Float, y: Float) =
  rcHitPath(RectLayout(root).let { it.targetOf(root) }, x, y)

/** A target whose [modifiers] is the caller's list, which the caller changes in place. */
internal class InPlaceModifiersTarget(override val modifiers: List<RcClickModifier>) :
  RcClickTarget {
  override val key = "box"
  override val isAttached = true
  override val isVisible = true
  override val hitOrderChildren = emptyList<RcClickTarget>()
  override val paintOrderChildren = emptyList<RcClickTarget>()
  override val semanticOrderChildren = emptyList<RcClickTarget>()

  override fun contains(x: Float, y: Float) = true

  override fun localPoint(modifierIndex: Int, x: Float, y: Float) = RcLocalPoint(x = x, y = y)

  override fun isInside(modifierIndex: Int, point: RcLocalPoint) = true

  override fun semanticPoint(modifierIndex: Int) = RcLocalPoint(x = 0f, y = 0f)
}
