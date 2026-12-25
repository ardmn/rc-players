package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.MarqueeAnimationMode
import androidx.compose.foundation.MarqueeSpacing
import androidx.compose.foundation.basicMarquee
import androidx.compose.foundation.gestures.ScrollableDefaults
import androidx.compose.foundation.gestures.snapping.SnapLayoutInfoProvider
import androidx.compose.foundation.gestures.snapping.rememberSnapFlingBehavior
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.interaction.DragInteraction
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.input.nestedscroll.NestedScrollConnection
import androidx.compose.ui.input.nestedscroll.NestedScrollSource
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.layout
import androidx.compose.ui.node.ModifierNodeElement
import androidx.compose.ui.node.requireLayoutCoordinates
import androidx.compose.ui.relocation.BringIntoViewModifierNode
import androidx.compose.ui.relocation.bringIntoView
import androidx.compose.ui.unit.Velocity
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.toSize
import ee.schimke.composeai.rcplayer.protocol.RcHapticFeedback
import ee.schimke.composeai.rcplayer.protocol.RcMarqueeModifier
import ee.schimke.composeai.rcplayer.protocol.RcScrollModifier
import ee.schimke.composeai.rcplayer.runtime.RcLinkedNode
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import ee.schimke.composeai.rcplayer.runtime.RcScrollBlock
import ee.schimke.composeai.rcplayer.runtime.RcTouchExpressionRuntime
import ee.schimke.composeai.rcplayer.runtime.roundHalfUpToInt
import kotlin.math.max

/**
 * `MarqueeModifierOperation` carries exactly `basicMarquee`'s parameters, and AndroidX's embedded
 * Compose player maps it onto `basicMarquee` unconditionally; so does this. Spacing is a dp-typed
 * field (pixels in LEGACY/PIXELS documents) that may be a variable; velocity is dp per second.
 */
@Composable
internal fun Modifier.applyAndroidXMarquee(
  operation: RcMarqueeModifier,
  state: RcPlayerState,
): Modifier {
  val density = androidx.compose.ui.platform.LocalDensity.current
  val spacing = state.dpTypedDp(state.resolve(operation.spacing), density)
  // The sign stays: basicMarquee runs a negative velocity backwards, as AndroidX's Compose player
  // does. NaN, an infinity or 0 hold still; basicMarquee would loop 0 ms tweens on the first two.
  val velocity = state.resolve(operation.velocity)
  val sweeps = velocity.isFinite() && velocity != 0f
  val iterations = if (operation.iterations == -1) Int.MAX_VALUE else operation.iterations
  return basicMarquee(
    iterations = if (sweeps) iterations else 0,
    animationMode =
      if (operation.animationMode == 0) MarqueeAnimationMode.Immediately
      else MarqueeAnimationMode.WhileFocused,
    repeatDelayMillis = state.resolve(operation.repeatDelayMillis).toInt().coerceAtLeast(0),
    initialDelayMillis = state.resolve(operation.initialDelayMillis).toInt().coerceAtLeast(0),
    spacing = MarqueeSpacing(spacing),
    velocity = if (sweeps) velocity.dp else 0.dp,
  )
}

@Composable
internal fun Modifier.applyAndroidXScroll(
  block: RcScrollBlock,
  state: RcPlayerState,
  geometryComponentIds: List<Int> = emptyList(),
  scrollOffsets: MutableList<State<Offset>>? = null,
): Modifier {
  val operation = block.operation
  val touch =
    block.children
      .filterIsInstance<RcLinkedNode.Operation>()
      .mapNotNull { it.operation as? ee.schimke.composeai.rcplayer.protocol.RcTouchExpression }
      .singleOrNull()
  val initialPosition =
    state.resolve(operation.position).takeIf(Float::isFinite)?.roundHalfUpToInt() ?: 0
  val scrollState = rememberScrollState(initialPosition.coerceAtLeast(0))
  val touchRuntime = touch?.let { remember(it) { RcTouchExpressionRuntime(it) } }
  val invalidate = LocalRcInvalidate.current
  val readScrollVariables = LocalRcReadScrollVariables.current
  // Whether anything reads what a range change moves (the range, and the position it clamps).
  val variablesRead =
    remember(operation, readScrollVariables) {
      readScrollVariables == null || operation.variableIds().any { it in readScrollVariables }
    }

  LaunchedEffect(scrollState, operation, state, variablesRead) {
    // The first position is where the scroll starts, not a move across a stop; and a change to
    // the range alone (a layout change, the position unmoved) is not a move either.
    var lastPosition: Int? = null
    // The range and viewport last published, so only a change to them re-evaluates their readers.
    var publishedExtents: Pair<Int, Int>? = null
    // The viewport is watched too: content that fits can change it with the range unmoved.
    snapshotFlow { Triple(scrollState.value, scrollState.maxValue, scrollState.viewportSize) }
      .collect { (position, maximum, viewport) ->
        val moved = lastPosition != null && lastPosition != position
        val firstPosition = lastPosition == null
        operation.position.referencedId?.let { positionId ->
          if (moved && scrollState.isScrollInProgress) {
            state.adoptFloat(id = positionId, value = position.toFloat())
          } else {
            state.updateFloat(id = positionId, value = position.toFloat())
          }
        }
        operation.max.referencedId?.let { state.updateFloat(id = it, value = maximum.toFloat()) }
        // The scroll's touch expression asks for a haptic as the position crosses its stops.
        lastPosition = position
        if (moved || firstPosition)
          touchRuntime
            ?.touchEffect(
              position.toFloat(),
              0f,
              maximum.toFloat(),
              state::resolve,
              state::integer,
            )
            ?.takeIf { moved }
            ?.let { state.performHapticFeedback(RcHapticFeedback(it)) }
        operation.notchMax.referencedId?.let {
          state.updateFloat(id = it, value = (maximum + viewport).toFloat())
        }
        val contentExtent = (maximum + viewport).toFloat()
        geometryComponentIds.forEach { componentId ->
          if (operation.direction == RcScrollModifier.VERTICAL) {
            state.publishComponentContentSize(componentId, height = contentExtent)
          } else {
            state.publishComponentContentSize(componentId, width = contentExtent)
          }
        }
        // Per value, as a host write: only readers of a moved id update (AndroidX marks only an
        // id's listeners dirty); the whole player only with per-value invalidation off.
        val extents = maximum to viewport
        if (variablesRead && extents != publishedExtents) {
          publishedExtents = extents
          (state.onValuesChanged ?: invalidate)()
        }
      }
  }
  // A snapping stop mode settles the fling on the stop the touch expression picks, through
  // Compose's own snap fling rather than a second animation launched once the scroll goes idle.
  // AndroidX's embedded player maps the scroll's even-notch stop the same way
  // (third_party/rc-embedded-player `ScrollModifier.kt`); the stop itself stays the runtime's, so
  // ends, percent, absolute and single-notch stops keep their wire semantics.
  val snaps = touch != null && touch.stopMode in SnappingStopModes
  if (snaps && touchRuntime != null) {
    // A single-notch stop is bounded by the value the gesture started from.
    LaunchedEffect(scrollState, touchRuntime, state) {
      scrollState.interactionSource.interactions.collect { interaction ->
        if (interaction is DragInteraction.Start) {
          touchRuntime.onDown(scrollState.value.toFloat(), 0f, 0f, state::resolve)
        }
      }
    }
  }
  val flingBehavior =
    if (snaps && touchRuntime != null) {
      val snapProvider =
        remember(scrollState, touchRuntime, state) {
          object : SnapLayoutInfoProvider {
            override fun calculateSnapOffset(velocity: Float): Float {
              val current = scrollState.value.toFloat()
              val target =
                touchRuntime
                  .stopTarget(
                    currentValue = current,
                    minimum = 0f,
                    maximum = scrollState.maxValue.toFloat(),
                    resolve = state::resolve,
                  )
                  .roundHalfUpToInt()
                  .coerceIn(0, scrollState.maxValue)
              return target - current
            }
          }
        }
      rememberSnapFlingBehavior(snapProvider)
    } else {
      ScrollableDefaults.flingBehavior()
    }

  val canScroll = remember(scrollState) { { scrollState.maxValue in 1 until Int.MAX_VALUE } }
  val connection =
    remember(canScroll, operation.direction) {
      RcScrollBoundaryConnection(operation.direction, canScroll)
    }
  val isVertical = operation.direction == RcScrollModifier.VERTICAL
  val boundary = nestedScroll(connection).boundInfiniteScrollAxis(isVertical)
  val content = RcScrollContentElement(canScroll)
  val scrolled =
    if (isVertical) {
      boundary.verticalScroll(scrollState, flingBehavior = flingBehavior).then(content)
    } else {
      boundary.horizontalScroll(scrollState, flingBehavior = flingBehavior).then(content)
    }
  if (scrollOffsets == null) return scrolled
  // The offset the children are drawn under, published so the tree reader can take it back out of
  // their positions and report it as `scroll_x`/`scroll_y` instead. Derived rather than read at
  // composition: a scroll does not recompose, so a plain read here would report the offset the
  // container had when it was last composed.
  val scrollOffset =
    remember(scrollState, operation.direction) {
      derivedStateOf {
        if (operation.direction == RcScrollModifier.VERTICAL) {
          Offset(0f, -scrollState.value.toFloat())
        } else {
          Offset(-scrollState.value.toFloat(), 0f)
        }
      }
    }
  scrollOffsets += scrollOffset
  return scrolled
}

/**
 * Bounds an unbounded scroll-axis constraint before Compose's `verticalScroll` or
 * `horizontalScroll` runs.
 *
 * When a scrollable container without a fixed size of its own sits inside a same-axis scroller, the
 * outer scroller measures it with `Constraints.Infinity` on that axis, which Compose's `ScrollNode`
 * rejects with `IllegalStateException`. Capping the incoming bound to [boundUnboundedAxis] lets
 * `ScrollNode` still measure the child with `Constraints.Infinity`, wrap the child's content height
 * or width, and report `maxValue == 0` so drags pass through to the enclosing scroller.
 */
private fun Modifier.boundInfiniteScrollAxis(vertical: Boolean): Modifier =
  layout { measurable, constraints ->
    val placeable = measurable.measure(constraints.boundUnboundedAxis(vertical))
    layout(placeable.width, placeable.height) { placeable.place(0, 0) }
  }

/** Keep a scrollable remote container's same-axis remainder inside the player. */
internal class RcScrollBoundaryConnection(
  private val direction: Int,
  private val canScroll: () -> Boolean,
) : NestedScrollConnection {
  override fun onPostScroll(
    consumed: Offset,
    available: Offset,
    source: NestedScrollSource,
  ): Offset =
    if (!canScroll()) Offset.Zero
    else if (direction == RcScrollModifier.VERTICAL) Offset(0f, available.y)
    else Offset(available.x, 0f)

  override suspend fun onPostFling(consumed: Velocity, available: Velocity): Velocity =
    if (!canScroll()) Velocity.Zero
    else if (direction == RcScrollModifier.VERTICAL) Velocity(0f, available.y)
    else Velocity(available.x, 0f)
}

/**
 * On the content of a scrollable container that [canScroll]: what is asked to be brought into view,
 * such as an input being edited, ends where the content does.
 *
 * Compose scrolls towards a place past the end until it is told that a scroll got no further, which
 * it never is by a [RcScrollBoundaryConnection]: it would go on for ever, on every frame.
 */
internal data class RcScrollContentElement(private val canScroll: () -> Boolean) :
  ModifierNodeElement<RcScrollContentNode>() {
  override fun create() = RcScrollContentNode(canScroll)

  override fun update(node: RcScrollContentNode) {
    node.canScroll = canScroll
  }
}

internal class RcScrollContentNode(var canScroll: () -> Boolean) :
  Modifier.Node(), BringIntoViewModifierNode {
  override suspend fun bringIntoView(
    childCoordinates: LayoutCoordinates,
    boundsProvider: () -> Rect?,
  ) {
    bringIntoView {
      if (!isAttached || !childCoordinates.isAttached) null
      else boundsProvider()?.let { inContent(it, childCoordinates) }
    }
  }

  private fun inContent(bounds: Rect, child: LayoutCoordinates): Rect {
    val content = requireLayoutCoordinates()
    val wanted = bounds.translate(content.localBoundingBoxOf(child, clipBounds = false).topLeft)
    if (!canScroll()) return wanted
    val (width, height) = content.size.toSize()
    return Rect(
      left = wanted.left.coerceIn(0f, width),
      top = wanted.top.coerceIn(0f, height),
      right = wanted.right.coerceIn(0f, width),
      bottom = wanted.bottom.coerceIn(0f, height),
    )
  }
}

/** Stop modes whose release settles on a stop other than where the fling leaves the value. */
private val SnappingStopModes =
  setOf(
    ee.schimke.composeai.rcplayer.protocol.RcTouchExpression.STOP_ENDS,
    ee.schimke.composeai.rcplayer.protocol.RcTouchExpression.STOP_NOTCHES_EVEN,
    ee.schimke.composeai.rcplayer.protocol.RcTouchExpression.STOP_NOTCHES_PERCENTS,
    ee.schimke.composeai.rcplayer.protocol.RcTouchExpression.STOP_NOTCHES_ABSOLUTE,
    ee.schimke.composeai.rcplayer.protocol.RcTouchExpression.STOP_NOTCHES_SINGLE_EVEN,
  )
