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
// the notice above), because the Kotlin and Swift players must route a press as the View player
// does; click modifiers only. Sources:
// https://cs.android.com/androidx/platform/frameworks/support/+/6640f95471fa:compose/remote/remote-core/src/main/java/androidx/compose/remote/core/input/PointerInputRouter.java
// https://cs.android.com/androidx/platform/frameworks/support/+/6640f95471fa:compose/remote/remote-core/src/main/java/androidx/compose/remote/core/input/HitPathTracker.java
// https://cs.android.com/androidx/platform/frameworks/support/+/6640f95471fa:compose/remote/remote-core/src/main/java/androidx/compose/remote/core/operations/layout/Component.java
// https://cs.android.com/androidx/platform/frameworks/support/+/6640f95471fa:compose/remote/remote-core/src/main/java/androidx/compose/remote/core/operations/layout/LayoutComponent.java
// https://cs.android.com/androidx/platform/frameworks/support/+/6640f95471fa:compose/remote/remote-core/src/main/java/androidx/compose/remote/core/operations/layout/MultiClickModifierOperation2.java
// https://cs.android.com/androidx/platform/frameworks/support/+/6640f95471fa:compose/remote/remote-core/src/main/java/androidx/compose/remote/core/operations/layout/modifiers/ComponentModifiers.java

/**
 * One click modifier of a [RcClickTarget]: [key] is unique in its target. It owns its press and
 * first-tap state, as AndroidX's modifier operations do, so the layout hands out the same object
 * for as long as the component keeps the modifier, and a new one for a new modifier.
 */
internal class RcClickModifier(val key: Any, type: RcClickActionType, config: RcTapConfig) {
  val machine = RcClickMachine(type = type, config = config)
  val type: RcClickActionType
    get() = machine.type
}

/**
 * A component as the router sees it: the layout answers geometry and child order, as `Component`
 * does. A detached one answers only [key] and [modifiers], as `HitPathTracker` keeps it.
 */
internal interface RcClickTarget {
  /**
   * Identifies the component in its document. The layout keeps one live target object per component
   * for the component's lifetime, as AndroidX's `Component`; the router keeps the object it met at
   * a down for the whole press.
   */
  val key: Any

  /**
   * The click modifiers, outer to inner, read at each event as `PointerInputRouter.java:300-321`
   * does. A modifier no longer listed is gone with its press, as an AndroidX operation removed from
   * the list; one that is new has none. A detached target answers the list it had when it left.
   */
  val modifiers: List<RcClickModifier>

  /** False once the layout no longer has the component; it may become true again. */
  val isAttached: Boolean

  /** Whether the component and every ancestor is drawn (`Component.java:930-931`). */
  val isVisible: Boolean

  /**
   * Children in the order a hit test tries them, last on top (`LayoutComponent.java:217-218`, which
   * `HitPathTracker.java:218-240` walks).
   */
  val hitOrderChildren: List<RcClickTarget>

  /**
   * Children in the order a frame paints them, last on top, which is the order long presses fire
   * in. Legacy measure compares `(int) (a.z - b.z)` (`LayoutComponent.java:849-856`), so it can
   * differ from [hitOrderChildren].
   */
  val paintOrderChildren: List<RcClickTarget>

  /** Children in the order `Component.onClick` offers them a click, first offered first. */
  val semanticOrderChildren: List<RcClickTarget>

  /** Whether the component holds the point at a down: its bounds or any interactive frame. */
  fun contains(x: Float, y: Float): Boolean

  /** The point in the frame of modifier [modifierIndex] (`PointerInputRouter.java:265-329`). */
  fun localPoint(modifierIndex: Int, x: Float, y: Float): RcLocalPoint

  /** Whether [point] is inside the current size of modifier [modifierIndex], as a move tests. */
  fun isInside(modifierIndex: Int, point: RcLocalPoint): Boolean

  /** Where a click without geometry reaches modifier [modifierIndex] (`Component.onClick`). */
  fun semanticPoint(modifierIndex: Int): RcLocalPoint
}

/**
 * The components a press at ([x], [y]) reaches, root first (`HitPathTracker.java:168-181` and
 * `:218-256`): the root if it holds the point, drawn or not (`HitPathTracker.java:169` only asks it
 * to contain the point), then at each level the last child that is drawn and holds it.
 */
internal fun rcHitPath(root: RcClickTarget, x: Float, y: Float): List<RcClickTarget> =
  if (!root.isAttached || !root.contains(x = x, y = y)) {
    emptyList()
  } else {
    generateSequence(root) { target ->
        target.hitOrderChildren.lastOrNull { it.isShown && it.contains(x = x, y = y) }
      }
      .toList()
  }

private val RcClickTarget.isShown: Boolean
  get() = isAttached && isVisible

private fun requireValidPointer(pointer: Int) {
  require(pointer in 0 until Int.SIZE_BITS) { "pointer: $pointer" }
}

/** The bit of [pointer] in a pointer bitmask. */
private fun pointerBit(pointer: Int): Int = 1 shl pointer

/** `consumerPosition` of a consumer listed after every click modifier: it blocks all of them. */
internal const val LISTED_AFTER_ALL_MODIFIERS = Int.MAX_VALUE

/**
 * A click modifier whose action must run: the caller finds it by [nodeKey] and [modifierKey], and
 * passes [at] (local to the modifier's frame) to its action.
 */
internal class RcFiredClick(
  val nodeKey: Any,
  val modifierKey: Any,
  val type: RcClickActionType,
  val at: RcLocalPoint,
)

/** What a down did: whether the held path has a click modifier, and the long presses it fired. */
internal class RcDownResult(val isClaimed: Boolean, val fired: List<RcFiredClick>)

/**
 * Routes every pointer (0..31) to the click modifiers, each along its own path, as
 * `PointerInputRouter` does. It runs no action: calls return the clicks to run; call [onDeadline]
 * at [wakeAtMillis]. An earlier event time reads as the last. Confined to the caller's thread.
 */
internal class RcPointerRouter(private var root: RcClickTarget) {
  private val pressPath = ArrayList<PressedNode>()

  /** The pointers whose path fired a long press; only that path forgets its first taps. */
  private var longPressFiredPointers = 0
  private var lastEventMillis = Long.MIN_VALUE

  /**
   * When to call [onDeadline] for the earliest pending long press of a shown modifier, or null
   * (`MultiClickModifierOperation2.java:231`). Never before the last event. Read it after every
   * call and layout change; a modifier change reaches the router at its next call.
   */
  val wakeAtMillis: Long?
    get() = earliestWake()?.let { maxOf(it, lastEventMillis) }

  /**
   * A new document starts with no press (`PointerInputRouter.java:125-129`): a press in flight ends
   * without a click, and its modifiers are new objects, so no first tap carries over.
   */
  fun replaceDocument(root: RcClickTarget) {
    this.root = root
    endPress()
  }

  /**
   * Starts a press of [pointer], joining the held path (`HitPathTracker.java:168-181`). A consumer
   * blocks the modifiers bubbling meets after it. Throws [IllegalArgumentException], with no
   * change, when [consumedAt] is off the joined path.
   */
  fun down(
    timeMillis: Long,
    x: Float,
    y: Float,
    pointer: Int,
    consumedAt: Any? = null,
    consumerPosition: Int = LISTED_AFTER_ALL_MODIFIERS,
  ): RcDownResult {
    requireValidConsumerPosition(consumerPosition)
    requireValidPointer(pointer)
    val hitPath = rcHitPath(root = root, x = x, y = y)
    requireConsumerOnPath(consumedAt = consumedAt, joinedWith = hitPath, pointer = pointer)
    val now = advanceClockTo(timeMillis)
    val fired =
      withDeadlineDeliveredAt(now) {
        if (pressPath.none { it.hasPointer(pointer) }) {
          longPressFiredPointers = longPressFiredPointers and pointerBit(pointer).inv()
        }
        join(hitPath = hitPath, pointer = pointer)
        var consumed = false
        walkHeldPath(
          pointer = pointer,
          consumedAt = consumedAt,
          consumerPosition = consumerPosition,
        ) { node, index, isConsumerMet ->
          if (isConsumerMet) consumed = true
          val point = node.localPointOrNull(modifierIndex = index, x = x, y = y)
          val isPressing =
            point != null &&
              node.modifiers[index]
                .machine
                .onDown(
                  timeMillis = now,
                  point = point,
                  consumed = consumed,
                  pointer = pointer,
                )
          if (isPressing) consumed = true
        }
      }
    return RcDownResult(
      isClaimed = pressPath.any { it.hasPointer(pointer) && it.modifiers.isNotEmpty() },
      fired = fired,
    )
  }

  /** [consumed] is whether a handler that is not a click modifier consumed the move. */
  fun move(
    timeMillis: Long,
    x: Float,
    y: Float,
    pointer: Int,
    consumed: Boolean = false,
  ): List<RcFiredClick> {
    requireValidPointer(pointer)
    return withDeadlineDeliveredAt(advanceClockTo(timeMillis)) {
      walkHeldPath(pointer = pointer) { node, index, _ ->
        val point = node.localPointOrNull(modifierIndex = index, x = x, y = y)
        node.modifiers[index]
          .machine
          .onMove(
            inBounds = point != null && node.isInside(index, point),
            consumed = consumed,
            pointer = pointer,
          )
      }
    }
  }

  /**
   * Ends the press of [pointer]. [consumerPosition] is the consumer's index in its component's
   * modifier list (outer first): it blocks lower indexes and the ancestors. Nothing held: no
   * clicks, no check.
   */
  fun up(
    timeMillis: Long,
    x: Float,
    y: Float,
    pointer: Int,
    consumedAt: Any? = null,
    consumerPosition: Int = LISTED_AFTER_ALL_MODIFIERS,
  ): List<RcFiredClick> {
    requireValidConsumerPosition(consumerPosition)
    requireValidPointer(pointer)
    if (pressPath.any { it.hasPointer(pointer) }) {
      requireConsumerOnPath(consumedAt = consumedAt, pointer = pointer)
    }
    val now = advanceClockTo(timeMillis)
    return withDeadlineDeliveredAt(now) { fired ->
      var consumed = false
      walkHeldPath(
        pointer = pointer,
        consumedAt = consumedAt,
        consumerPosition = consumerPosition,
      ) { node, index, isConsumerMet ->
        if (isConsumerMet) consumed = true
        val machine = node.modifiers[index].machine
        val result =
          machine.onUp(
            timeMillis = now,
            point = node.localPointOrNull(modifierIndex = index, x = x, y = y),
            consumed = consumed,
            visible = node.isShown,
            pointer = pointer,
          )
        result.firedAt?.let { fired += firedClick(node = node, index = index, at = it) }
        if (result.consumes) consumed = true
      }
      if (longPressFiredPointers and pointerBit(pointer) != 0) {
        forgetFirstTapsOfHeldPath(pointerBit(pointer))
      }
      for (node in pressPath) node.removePointer(pointer)
      pressPath.removeAll { it.pointers == 0 }
    }
  }

  /** The platform took every pointer away: every press ends without a click. */
  fun cancel(timeMillis: Long): List<RcFiredClick> =
    withDeadlineDeliveredAt(advanceClockTo(timeMillis)) { endPress() }

  /** Delivers the deadline requested by [wakeAtMillis]; returns nothing when none is due. */
  fun onDeadline(timeMillis: Long): List<RcFiredClick> =
    withDeadlineDeliveredAt(advanceClockTo(timeMillis)) {}

  /**
   * A click with no geometry on the component [key] of the current document, as
   * `CoreDocument.performClick(id)` does (`:1898-1904`): the first child that handles it, else its
   * own CLICK and SINGLE modifiers, last first (`Component.java:1610-1665`).
   */
  fun semanticClick(key: Any): List<RcFiredClick> {
    val fired = ArrayList<RcFiredClick>()
    root.findAttached(key)?.let { offerSemanticClick(target = it, fired = fired) }
    return fired
  }

  private fun RcClickTarget.findAttached(key: Any): RcClickTarget? =
    when {
      !isAttached -> null
      this.key == key -> this
      else -> semanticOrderChildren.firstNotNullOfOrNull { it.findAttached(key) }
    }

  private fun offerSemanticClick(target: RcClickTarget, fired: MutableList<RcFiredClick>): Boolean {
    if (!target.isShown) return false
    if (target.semanticOrderChildren.any { offerSemanticClick(target = it, fired = fired) }) {
      return true
    }
    val modifiers = target.modifiers
    var isClicked = false
    for (index in modifiers.indices.reversed()) {
      val modifier = modifiers[index]
      val isSingle =
        modifier.type == RcClickActionType.SINGLE || modifier.type == RcClickActionType.CLICK
      if (!isSingle) continue
      fired +=
        RcFiredClick(
          nodeKey = target.key,
          modifierKey = modifier.key,
          type = modifier.type,
          at = target.semanticPoint(index),
        )
      isClicked = true
    }
    return isClicked
  }

  private fun requireValidConsumerPosition(consumerPosition: Int) {
    require(consumerPosition >= 0) { "consumerPosition: $consumerPosition" }
  }

  /** The time the event is read at: [timeMillis], or the last one seen when it is earlier. */
  private fun advanceClockTo(timeMillis: Long): Long {
    lastEventMillis = maxOf(timeMillis, lastEventMillis)
    return lastEventMillis
  }

  /**
   * The consumer, when there is one, is on [pointer]'s held path, or on it joined with
   * [joinedWith].
   */
  private fun requireConsumerOnPath(
    consumedAt: Any?,
    pointer: Int,
    joinedWith: List<RcClickTarget> = emptyList(),
  ) {
    require(
      consumedAt == null ||
        pressPath.any { it.key == consumedAt && it.hasPointer(pointer) } ||
        joinedWith.any { it.key == consumedAt },
    ) {
      "The consumer $consumedAt is not on the held path"
    }
  }

  /**
   * Adds [hitPath] to the held path for [pointer] as `HitPathTracker.java:268-299` does: a node
   * already below its parent stays, a new one goes right after its parent.
   */
  private fun join(hitPath: List<RcClickTarget>, pointer: Int) {
    var parent: PressedNode? = null
    for (target in hitPath) {
      val key = target.key
      val held = pressPath.firstOrNull {
        it.parent === parent && it.key == key // lint-ok: R15 a hit path has a few nodes
      }
      val node =
        held
          ?: PressedNode(key = key, target = target, parent = parent).also {
            pressPath.add(pressPath.indexOf(parent) + 1, it) // lint-ok: R15 a few held nodes
          }
      node.addPointer(pointer)
      parent = node
    }
  }

  /**
   * Follows the layout's modifier lists: a dropped modifier ends its press with no click and takes
   * no part in the gesture; a new one has no press. A component the layout no longer has answers
   * the list it had when it left, so a removal made before the component left is still seen.
   */
  private fun refreshHeldModifiers() {
    for (node in pressPath) node.refreshModifiers()
  }

  /**
   * Delivers the due deadlines of every pointer, then runs [event], which may add to the clicks.
   */
  private inline fun withDeadlineDeliveredAt(
    timeMillis: Long,
    event: (FiredClicks) -> Unit,
  ): List<RcFiredClick> {
    val fired = FiredClicks()
    refreshHeldModifiers()
    deliverDeadline(timeMillis, fired)
    event(fired)
    return fired.toList()
  }

  /**
   * Fires the long presses that are due as a frame's paint does: components in paint order, a
   * component's modifiers in list order (`MultiClickModifierOperation2.java:230-231, :465-486`,
   * `LayoutComponent.java:826-873`). One that is not shown stays pending.
   */
  private fun deliverDeadline(timeMillis: Long, fired: FiredClicks) {
    val wakeAt = earliestWake()
    if (wakeAt == null || timeMillis < wakeAt) return
    var pointers = 0
    for (node in heldPathInPaintOrder()) {
      node.modifiers.indices.forEach { index ->
        val machine = node.modifiers[index].machine
        val downPoint = machine.onDeadline(timeMillis = timeMillis, visible = node.isShown)
        if (downPoint != null) {
          fired += firedClick(node = node, index = index, at = downPoint)
          machine.pointer?.let { pointers = pointers or pointerBit(it) }
        }
      }
    }
    longPressFiredPointers = longPressFiredPointers or pointers
    forgetFirstTapsOfHeldPath(pointers)
  }

  /** The held nodes parent first, a parent's children in its `paintOrderChildren` order. */
  private fun heldPathInPaintOrder(): List<PressedNode> {
    val childrenOf = pressPath.groupBy { it.parent }
    val ordered = ArrayList<PressedNode>(pressPath.size)
    fun add(node: PressedNode) {
      ordered += node
      val paintOrderKeys =
        if (node.target.isAttached) {
          node.target.paintOrderChildren.filter { it.isAttached }.map { it.key }
        } else {
          emptyList()
        }
      childrenOf[node]
        ?.sortedBy { child -> // lint-ok: R15 a few held children, in layout paint order
          paintOrderKeys.indexOf(child.key)
        }
        ?.forEach(::add)
    }
    childrenOf[null]?.forEach(::add)
    return ordered
  }

  /**
   * A fired long press ends the first tap of each DOUBLE on its pointer's path, so the next tap is
   * not the second half of a double (Compose `TapGestureDetector.kt:147-151, :206-210`; AndroidX
   * has no such rule). One pass over the nodes of the [pointers] bitmask; taps elsewhere stay.
   */
  private fun forgetFirstTapsOfHeldPath(pointers: Int) {
    if (pointers == 0) return
    for (node in pressPath) {
      if (node.pointers and pointers != 0) node.modifiers.forEach { it.machine.forgetFirstTap() }
    }
  }

  /** Ends every pointer's press without a click. */
  private fun endPress() {
    pressPath.forEach { node -> node.modifiers.forEach { it.machine.cancelPress() } }
    pressPath.clear()
  }

  /**
   * Visits each click modifier on [pointer]'s path of the held path, deepest node and last modifier
   * first (`PointerInputRouter.java:189-205`). `isConsumerMet`: bubbling met the consumer first
   * (`PointerInputRouter.java:308`).
   */
  private inline fun walkHeldPath(
    pointer: Int,
    consumedAt: Any? = null,
    consumerPosition: Int = LISTED_AFTER_ALL_MODIFIERS,
    visit: (node: PressedNode, modifierIndex: Int, isConsumerMet: Boolean) -> Unit,
  ) {
    val consumerPathIndex = pressPath.indexOfFirst {
      consumedAt != null && it.key == consumedAt && it.hasPointer(pointer)
    }
    for (pathIndex in pressPath.indices.reversed()) {
      val node = pressPath[pathIndex]
      if (!node.hasPointer(pointer)) continue
      for (modifierIndex in node.modifiers.indices.reversed()) {
        val isConsumerMet =
          consumerPathIndex >= 0 &&
            (pathIndex < consumerPathIndex ||
              (pathIndex == consumerPathIndex && modifierIndex < consumerPosition))
        visit(node, modifierIndex, isConsumerMet)
      }
    }
  }

  /** The earliest wake of a shown modifier; a hidden or gone one has none. */
  private fun earliestWake(): Long? {
    var earliest: Long? = null
    for (node in pressPath) {
      if (!node.isShown) continue
      for (modifier in node.modifiers) {
        val wake = modifier.machine.wakeAtMillis ?: continue
        earliest = earliest?.let { minOf(it, wake) } ?: wake
      }
    }
    return earliest
  }

  private fun firedClick(node: PressedNode, index: Int, at: RcLocalPoint): RcFiredClick {
    val modifier = node.modifiers[index]
    return RcFiredClick(
      nodeKey = node.key,
      modifierKey = modifier.key,
      type = modifier.type,
      at = at,
    )
  }

  /** The clicks of one call; a move that fires nothing allocates no list. */
  private class FiredClicks {
    private var clicks: ArrayList<RcFiredClick>? = null

    operator fun plusAssign(click: RcFiredClick) {
      val list = clicks ?: ArrayList<RcFiredClick>().also { clicks = it }
      list.add(click)
    }

    fun toList(): List<RcFiredClick> = clicks ?: emptyList()
  }

  /**
   * A component of the held path, below [parent] as the hit that added it had it. [key] is read at
   * the down, as the layout may drop the component. [modifiers] are the ones the walk visits.
   */
  private class PressedNode(val key: Any, val target: RcClickTarget, val parent: PressedNode?) {
    var modifiers: List<RcClickModifier> = target.modifiers.toList()
      private set

    /** The pointers whose hit path holds this node, as [pointerBit]s. */
    var pointers = 0
      private set

    fun hasPointer(pointer: Int): Boolean = pointers and pointerBit(pointer) != 0

    fun addPointer(pointer: Int) {
      pointers = pointers or pointerBit(pointer)
    }

    fun removePointer(pointer: Int) {
      pointers = pointers and pointerBit(pointer).inv()
    }

    /**
     * Hidden or dropped components run no action and wait
     * (`MultiClickModifierOperation2.java:231`).
     */
    val isShown: Boolean
      get() = target.isShown

    /** The point in the frame of modifier [modifierIndex], or null when the layout dropped it. */
    fun localPointOrNull(modifierIndex: Int, x: Float, y: Float): RcLocalPoint? =
      if (target.isAttached) target.localPoint(modifierIndex = modifierIndex, x = x, y = y)
      else null

    fun isInside(modifierIndex: Int, point: RcLocalPoint): Boolean =
      target.isAttached && target.isInside(modifierIndex = modifierIndex, point = point)

    /** Follows the layout's list; see [refreshHeldModifiers]. */
    fun refreshModifiers() {
      val listed = target.modifiers
      // RcClickModifier has no equals, so this compares the objects, in order; O(n) and no copy.
      if (listed == modifiers) return
      val stillListed = listed.toHashSet()
      for (modifier in modifiers) if (modifier !in stillListed) modifier.machine.cancelPress()
      modifiers = listed.toList()
    }
  }
}
