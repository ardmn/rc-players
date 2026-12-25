package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.layout.height
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import kotlin.math.roundToInt

/** Compose's minimum touch target side, in px at density 1. */
internal const val TOUCH_TARGET = 48f

/** The box a press is cancelled outside of: grown to the touch target on each short side. */
internal fun Rect.grownToTouchTarget(): Rect {
  val x = maxOf(0f, (TOUCH_TARGET - width) / 2)
  val y = maxOf(0f, (TOUCH_TARGET - height) / 2)
  return Rect(left - x, top - y, right + x, bottom + y)
}

internal const val MOVE_STEPS = 3

internal const val MOVE_STEP = 40f

/** How far the moving offset goes, to the right. */
private const val MOVE_DISTANCE = MOVE_STEPS * MOVE_STEP

internal const val FAR = 10_000f

internal const val ORIGIN = 60f

internal const val SPACE_SHIFT = 20f

/** How far inside its right or bottom edge the nearest point of a box stands. */
private const val EDGE = 0.01f

private fun Rect.cutBy(clip: Rect): Rect =
  Rect(
    maxOf(left, clip.left),
    maxOf(top, clip.top),
    minOf(right, clip.right),
    minOf(bottom, clip.bottom),
  )

/** The nearest point of [box] to this one. */
internal fun Offset.inside(box: Rect): Offset =
  Offset(
    x.coerceIn(box.left, maxOf(box.left, box.right - EDGE)),
    y.coerceIn(box.top, maxOf(box.top, box.bottom - EDGE)),
  )

/** Compose's `isOutOfBounds`: the edge is still inside, and only touch has a reach (S3). */
internal fun Rect.cancelsAt(point: Offset, mouse: Boolean): Boolean {
  val edge = if (mouse) this else grownToTouchTarget()
  return point.x < edge.left || point.x > edge.right || point.y < edge.top || point.y > edge.bottom
}

/** Left and top edges are inside, right and bottom outside. */
internal fun Rect.holds(point: Offset): Boolean =
  point.x >= left && point.x < right && point.y >= top && point.y < bottom

/**
 * The box of every click in the component's own coordinates, from the chain's arithmetic; a
 * fractional padding insets [rounded] px, by default the most any rounding does. [moved] is the
 * layout after the moving offset has run its course.
 */
internal fun Scene.clickBoxes(rounded: Int = NARROWEST_INSET, moved: Boolean = false): List<Rect> =
  handlerBoxes(rounded, moved).filter { it.first == null }.map { it.second }

/** Every click's own rectangle, whatever clips and viewports cut from it. */
internal fun Scene.ownClickBoxes(
  rounded: Int = NARROWEST_INSET,
  moved: Boolean = false,
): List<Rect> =
  handlerBoxes(rounded, moved, cut = false).filter { it.first == null }.map { it.second }

/** The component is the box where its first press handler is written, click or touch-down. */
internal fun Scene.componentBox(rounded: Int = NARROWEST_INSET, moved: Boolean = false): Rect =
  handlerBoxes(rounded, moved).first().second

/** Each press handler of the chain, `null` for a click, with the box it is written in. */
private fun Scene.handlerBoxes(
  rounded: Int,
  moved: Boolean,
  cut: Boolean = true,
): List<Pair<Step?, Rect>> {
  var rect = Rect(0f, 0f, RcClickChainTestBase.BOX_SIDE, RcClickChainTestBase.BOX_SIDE)
  var clip = Rect(-FAR, -FAR, FAR, FAR)
  var clicksSoFar = 0
  fun moveHere() {
    if (moved && clicksSoFar == clicksBeforeMove) rect = rect.translate(MOVE_DISTANCE, 0f)
  }
  moveHere()
  return buildList {
    for (step in chain) {
      when (step) {
        null -> {
          add(step to if (cut) rect.cutBy(clip) else rect)
          clicksSoFar++
          moveHere()
        }
        Step.TOUCH_DOWN -> add(step to rect.cutBy(clip))
        Step.PADDING ->
          rect = rect.deflate(RcClickChainTestBase.PADDING_INSET.roundToInt().toFloat())
        Step.FRACTIONAL_PADDING -> rect = rect.deflate(rounded.toFloat())
        Step.LARGE_PADDING -> rect = rect.deflate(LARGE_INSET)
        Step.OFFSET_FORWARD -> rect = rect.translate(SPACE_SHIFT, SPACE_SHIFT)
        Step.OFFSET_BACK -> rect = rect.translate(-SPACE_SHIFT, -SPACE_SHIFT)
        Step.CLIP,
        Step.ROUNDED_CLIP -> clip = rect.cutBy(clip)
        Step.SCROLL -> {
          clip = rect.cutBy(clip)
          // The content is taller than any viewport, so later boxes end at the viewport.
          rect = Rect(rect.left, rect.top, rect.right, FAR)
        }
        Step.NONE -> Unit
      }
    }
  }
}

/** Where component [index] has its top left corner in the scene. */
internal fun Scene.originOf(index: Int): Offset =
  Offset(ORIGIN + index * RcClickChainTestBase.BOX_SIDE, ORIGIN)
