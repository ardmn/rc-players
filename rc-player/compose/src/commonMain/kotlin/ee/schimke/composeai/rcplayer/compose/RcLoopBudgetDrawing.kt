package ee.schimke.composeai.rcplayer.compose

import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.runtime.RcLinkedNode
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import ee.schimke.composeai.rcplayer.runtime.inDrawingPass
import ee.schimke.composeai.rcplayer.runtime.releaseDrawing
import ee.schimke.composeai.rcplayer.runtime.runsLoops

/**
 * Whether the components below are painted: false under an INVISIBLE one, which AndroidX lays out
 * but does not paint (Component.java:1760), so its loops spend no budget.
 */
internal val LocalRcPainted = compositionLocalOf { true }

/**
 * [content], given the modifier that hides it when [invisible]; its loops then spend no budget. The
 * one provider stays either way, so [content] keeps its state when the visibility changes; a
 * component that [canTurnInvisible] never (fixed for its node) gets none, as a provider costs each
 * recomposition.
 */
@Composable
internal fun RcUnpaintedWhenInvisible(
  invisible: Boolean,
  canTurnInvisible: Boolean = true,
  content: @Composable (hidden: Modifier) -> Unit,
) {
  if (canTurnInvisible) {
    val painted = LocalRcPainted.current && !invisible
    CompositionLocalProvider(LocalRcPainted provides painted) {
      content(if (invisible) Modifier.alpha(0f) else Modifier)
    }
  } else {
    content(Modifier)
  }
}

/**
 * The key of a top-level drawing in the loop budget. [redraws] is read where it draws, so a loop
 * budget repaint ([RcPlayerState.onLoopBudgetRepaint]) redraws that drawing alone.
 */
internal class RcLoopBudgetDrawingKey {
  val redraws = mutableIntStateOf(0)
}

/**
 * A top-level drawing's key, the document operation it paints at (which orders it among the
 * drawings), and whether it is painted (not INVISIBLE).
 */
internal class RcLoopBudgetDrawing(
  val drawingKey: RcLoopBudgetDrawingKey,
  val paintedAt: RcOperation?,
  val painted: Boolean,
)

/**
 * This composition's drawing, painted at [paintedAt]; null for a document without loops. Its budget
 * is released when it leaves the composition or turns unpainted: an INVISIBLE parent may never draw
 * it again to release it.
 */
@Composable
internal fun RcPlayerState.rememberLoopBudgetDrawing(
  paintedAt: RcOperation?,
): RcLoopBudgetDrawing? {
  if (!runsLoops) return null

  val drawingKey = remember(this) { RcLoopBudgetDrawingKey() }
  val painted = LocalRcPainted.current
  DisposableEffect(this, drawingKey, painted) {
    onDispose { releaseDrawing(drawingKey = drawingKey) }
  }
  return RcLoopBudgetDrawing(drawingKey = drawingKey, paintedAt = paintedAt, painted = painted)
}

/** [rememberLoopBudgetDrawing] for a drawing of [operations], painted at the first of them. */
@Composable
internal fun RcPlayerState.rememberLoopBudgetDrawing(
  operations: List<RcLinkedNode>?,
): RcLoopBudgetDrawing? =
  rememberLoopBudgetDrawing(paintedAt = operations?.firstOrNull()?.operation())

/**
 * Has a loop budget repaint redraw this player's drawings alone. A drawing the host keyed goes to
 * the callback the host set, or without one to [RcPlayerState.onRepaint].
 */
internal fun RcPlayerState.redrawLoopBudgetDrawingsAlone() {
  val hostRepaint = onLoopBudgetRepaint
  onLoopBudgetRepaint = { drawingKey ->
    when {
      drawingKey is RcLoopBudgetDrawingKey -> drawingKey.redraws.intValue += 1
      hostRepaint != null -> hostRepaint(drawingKey)
      else -> onRepaint?.invoke()
    }
  }
}

/**
 * Runs [block] as one pass of [drawing]; with none (a nested stream), as part of the pass around
 * it.
 */
internal inline fun <T> RcPlayerState.inLoopBudgetPass(
  drawing: RcLoopBudgetDrawing?,
  crossinline block: () -> T,
): T =
  if (drawing == null) {
    block()
  } else {
    drawing.drawingKey.redraws.intValue // Read in the draw scope: a repaint redraws this drawing.
    inDrawingPass(
      drawingKey = drawing.drawingKey,
      paintedAt = drawing.paintedAt,
      painted = drawing.painted,
    ) {
      block()
    }
  }
