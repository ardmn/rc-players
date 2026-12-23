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

/** A rectangle in window coordinates: [left] and [top] are where it starts. */
internal data class RectFrame(
  val left: Float,
  val top: Float,
  val width: Float,
  val height: Float,
) {
  fun contains(x: Float, y: Float) = x >= left && x < left + width && y >= top && y < top + height
}

/** A click modifier named [name] that answers inside [frame]. */
internal class RectModifier(val type: RcClickActionType, val name: String, val frame: RectFrame)

/**
 * A component of a test document: [frame] is its bounds, [modifiers] outer to inner, [children] in
 * hit order, [paintOrder] their paint order when it differs, [otherHandlerFrames] frames of other
 * handlers (a ripple), [consumerPosition] the click modifiers before a consumer (oracle only).
 */
internal data class RectNode(
  val key: String,
  val frame: RectFrame,
  val visible: Boolean,
  val modifiers: List<RectModifier>,
  val children: List<RectNode>,
  val otherHandlerFrames: List<RectFrame>,
  val paintOrder: List<RectNode>? = null,
  val consumerPosition: Int? = null,
)

/**
 * A document of [RectNode]s that tests change with [set], and the live [RcClickTarget]s that read
 * it. A detached target answers its key and last modifier list, anything else throws. A dropped
 * modifier listed again is a new object.
 */
internal class RectLayout(root: RectNode, private val config: RcTapConfig = androidxDefaultConfig) {
  private class Placed(val node: RectNode, val isVisible: Boolean)

  private var placed = emptyMap<String, Placed>()
  private val lastNodes = HashMap<String, RectNode>()
  private val targets = HashMap<String, Target>()
  private val clickModifiers = HashMap<Triple<String, String, RcClickActionType>, RcClickModifier>()
  private val localPointCalls = HashMap<String, Int>()

  var root: RectNode = root
    private set

  init {
    set(root)
  }

  fun set(root: RectNode) {
    this.root = root
    placed = buildMap { place(root, parentVisible = true) }
    placed.forEach { (key, place) -> lastNodes[key] = place.node }
    val listed =
      placed.values.flatMapTo(HashSet()) { place ->
        place.node.modifiers.map { Triple(place.node.key, it.name, it.type) }
      }
    // A modifier dropped from a component the layout still has is gone with its state; a component
    // the layout lacks keeps its modifiers, as the router keeps its list.
    clickModifiers.keys.removeAll { modifier -> modifier.first in placed && modifier !in listed }
  }

  /** A new document hands out new modifiers, with no press and no first tap. */
  fun startNewDocument(root: RectNode) {
    clickModifiers.clear()
    lastNodes.clear()
    set(root)
  }

  /** How many times the router asked each component for a local point since the last call. */
  fun takeLocalPointCalls(): Map<String, Int> =
    localPointCalls.toMap().also { localPointCalls.clear() }

  fun targetOf(node: RectNode): RcClickTarget = targets.getOrPut(node.key) { Target(node.key) }

  private fun MutableMap<String, Placed>.place(node: RectNode, parentVisible: Boolean) {
    val isVisible = parentVisible && node.visible
    put(node.key, Placed(node, isVisible))
    node.children.forEach { place(it, parentVisible = isVisible) }
  }

  private fun target(node: RectNode) = targetOf(node)

  private inner class Target(private val nodeKey: String) : RcClickTarget {
    private val current: Placed
      get() = checkNotNull(placed[nodeKey]) { "$nodeKey is detached" }

    override val key: Any
      get() = nodeKey

    override val modifiers
      get() =
        checkNotNull(lastNodes[nodeKey]).modifiers.map {
          clickModifiers.getOrPut(Triple(nodeKey, it.name, it.type)) {
            RcClickModifier(key = it.name, type = it.type, config = config)
          }
        }

    override val isAttached
      get() = nodeKey in placed

    override val isVisible
      get() = current.isVisible

    override val hitOrderChildren
      get() = current.node.children.map(::target)

    override val paintOrderChildren
      get() = (current.node.paintOrder ?: current.node.children).map(::target)

    override val semanticOrderChildren
      get() = hitOrderChildren.asReversed()

    override fun contains(x: Float, y: Float): Boolean {
      val node = current.node
      return node.frame.contains(x, y) ||
        node.modifiers.any { it.frame.contains(x, y) } ||
        node.otherHandlerFrames.any { it.contains(x, y) }
    }

    override fun localPoint(modifierIndex: Int, x: Float, y: Float): RcLocalPoint {
      localPointCalls[nodeKey] = localPointCalls.getOrElse(nodeKey) { 0 } + 1
      val frame = current.node.modifiers[modifierIndex].frame
      return RcLocalPoint(x = x - frame.left, y = y - frame.top)
    }

    override fun isInside(modifierIndex: Int, point: RcLocalPoint): Boolean {
      val frame = current.node.modifiers[modifierIndex].frame
      return point.x >= 0f && point.y >= 0f && point.x < frame.width && point.y < frame.height
    }

    override fun semanticPoint(modifierIndex: Int): RcLocalPoint {
      val frame = current.node.modifiers[modifierIndex].frame
      return RcLocalPoint(x = frame.width / 2f, y = frame.height / 2f)
    }
  }
}
