package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.ComposeFoundationFlags
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.ui.Modifier
import androidx.compose.ui.hapticfeedback.HapticFeedback
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalSoundEffect
import androidx.compose.ui.platform.SoundEffect
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.semantics
import ee.schimke.composeai.rcplayer.runtime.RcClickActionBlock
import ee.schimke.composeai.rcplayer.runtime.RcClickActionType
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import ee.schimke.composeai.rcplayer.runtime.limitClickReentrancy
import ee.schimke.composeai.rcplayer.runtime.performClick
import ee.schimke.composeai.rcplayer.runtime.runAccessibilityClick

/**
 * Runs [blocks] on a tap, and on an accessibility click as a counted [RcPlayerState.performClick]
 * that plays Compose's click sound first (unless Compose's flag turns it off); the semantics come
 * first to win the merge with the clickable's own.
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
internal fun Modifier.clickableForBlocks(
  blocks: List<RcClickActionBlock>,
  state: RcPlayerState,
  interactionSource: MutableInteractionSource?,
): Modifier {
  val soundEffect = LocalSoundEffect.current
  return semantics {
      onClick {
        state.runAccessibilityClick {
          state.performClick(blocks, sound = { playClickSound(soundEffect) })
        }
      }
    }
    .clickable(interactionSource = interactionSource, indication = null) {
      blocks.forEach(state::executeClick)
    }
}

/**
 * The click an inspector is handed for [clicks]: a tap's actions and its keyboard haptic when one
 * is a single click. A failure goes through [runAccessibilityClick], but the inspector gets no
 * answer: the click returns [Unit].
 */
internal fun RcPlayerState.inspectorClick(
  clicks: List<RcClickActionBlock>,
  haptics: HapticFeedback,
): () -> Unit = {
  runAccessibilityClick {
    performClick(clicks) {
      if (clicks.any { it.type == RcClickActionType.SINGLE }) {
        haptics.performHapticFeedback(HapticFeedbackType.KeyboardTap)
      }
    }
  }
}

/**
 * Sets this state's click depth limit. It is an effect, so a discarded composition leaves the limit
 * alone, and it comes before the effects of the clicks an inspector may run once told of them. It
 * is a [DisposableEffect], not a [SideEffect]: side effects run after every such effect.
 */
@Composable
internal fun RcPlayerState.LimitClickReentrancy(maximumDepth: Int) {
  DisposableEffect(this, maximumDepth) {
    limitClickReentrancy(maximumDepth)
    onDispose {}
  }
}

@OptIn(ExperimentalFoundationApi::class)
private fun playClickSound(soundEffect: SoundEffect?) {
  if (ComposeFoundationFlags.isInteractionSoundEffectOnClickEnabled) soundEffect?.playClickSound()
}
