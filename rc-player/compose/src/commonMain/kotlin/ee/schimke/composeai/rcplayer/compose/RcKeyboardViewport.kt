package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.ScrollableState
import androidx.compose.foundation.gestures.scrollable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.layout
import kotlin.math.roundToInt

/**
 * Shows [content] as if there were no on-screen [keyboard], and lets the input being edited move it
 * up until the input is above the keyboard ([RcTextInputField.bringIntoView]).
 *
 * The content keeps its size, so nothing in it is laid out again, and is drawn behind the keyboard
 * too, which is translucent. It moves by the part the keyboard covers at most, which brings the end
 * of the content to the edge of the keyboard. What scrolls inside the content does its share by
 * itself.
 *
 * The moving is Compose's own scrolling, so it follows the cursor through a field too tall to be
 * shown whole. A finger does not scroll it: a touch outside the inputs closes the keyboard
 * ([rcTextInputDismiss]).
 */
@Composable
internal fun RcKeyboardViewport(keyboard: WindowInsets, content: @Composable () -> Unit) {
  val shift = remember { RcKeyboardShift() }
  Box(
    Modifier.layout { measurable, constraints ->
        shift.update(constraints.maxHeight, keyboard.getBottom(this))
        val height = constraints.maxHeight - shift.covered
        val placeable = measurable.measure(constraints.copy(minHeight = height, maxHeight = height))
        layout(placeable.width, constraints.maxHeight) { placeable.place(0, 0) }
      }
      .scrollable(
        shift.scrollableState,
        Orientation.Vertical,
        enabled = false,
        reverseDirection = true,
      )
      .layout { measurable, constraints ->
        val height = constraints.maxHeight + shift.covered
        val placeable = measurable.measure(constraints.copy(minHeight = height, maxHeight = height))
        layout(placeable.width, constraints.maxHeight) {
          placeable.place(0, -shift.pixels.roundToInt())
        }
      }
      .then(RcScrollContentElement(shift.canScroll)),
    propagateMinConstraints = true,
  ) {
    content()
  }
}

/** How far the content is moved up. */
private class RcKeyboardShift {
  var pixels: Float by mutableFloatStateOf(0f)
    private set

  /** The height the keyboard covers, the most the content moves by. */
  var covered: Int by mutableIntStateOf(0)
    private set

  val canScroll = { covered > 0 }

  val scrollableState = ScrollableState { delta ->
    val from = pixels
    val wanted = from + delta
    pixels = wanted.coerceIn(0f, covered.toFloat())
    // Exactly the delta when all of it was used: Compose stops scrolling at anything less.
    if (pixels == wanted) delta else pixels - from
  }

  /** The keyboard covers [keyboard] of [height]: as it closes, the content goes back with it. */
  fun update(height: Int, keyboard: Int) {
    covered = keyboard.coerceIn(0, height)
    Snapshot.withoutReadObservation { if (pixels > covered) pixels = covered.toFloat() }
  }
}
