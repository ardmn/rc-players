package ee.schimke.composeai.rcplayer.compose

import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.remember
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState

/** AndroidX `Component.Visibility.INVISIBLE` (Component.java:550): laid out, not painted. */
internal const val RC_VISIBILITY_INVISIBLE = 2

/**
 * Whether the components below are painted: false under an INVISIBLE one, which AndroidX lays out
 * but does not paint (Component.java:1760), so its loops spend no budget.
 */
internal val LocalRcPainted = compositionLocalOf { true }

/**
 * [content], unpainted when [invisible]: one provider either way, so [content] keeps its state, and
 * none for a component that cannot turn INVISIBLE ([canTurnInvisible] false, fixed for its node).
 */
@Composable
internal fun RcPaintedUnless(
  invisible: Boolean,
  canTurnInvisible: Boolean = true,
  content: @Composable () -> Unit,
) {
  if (canTurnInvisible) {
    val painted = LocalRcPainted.current && !invisible
    CompositionLocalProvider(LocalRcPainted provides painted, content = content)
  } else {
    content()
  }
}

/** A top-level drawing's key in the loop budget, and whether it is painted (not INVISIBLE). */
internal class RcLoopBudgetDrawing(val key: Any, val painted: Boolean)

/** This composition's drawing, its key released when it leaves the composition. */
@Composable
internal fun rememberLoopBudgetDrawing(state: RcPlayerState): RcLoopBudgetDrawing {
  val key = remember(state) { Any() }
  DisposableEffect(key1 = state, key2 = key) { onDispose { state.releaseDrawing(key) } }
  return RcLoopBudgetDrawing(key = key, painted = LocalRcPainted.current)
}

/** Runs [block] as one pass of [drawing], or plainly for a stream that is not a top-level one. */
internal inline fun <T> RcPlayerState.inLoopBudgetPass(
  drawing: RcLoopBudgetDrawing?,
  crossinline block: () -> T,
): T =
  if (drawing == null) block()
  else inDrawingPass(drawingKey = drawing.key, painted = drawing.painted) { block() }
