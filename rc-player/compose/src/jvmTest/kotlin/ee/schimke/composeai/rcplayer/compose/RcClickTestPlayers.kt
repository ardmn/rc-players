@file:OptIn(ExperimentalTestApi::class, ExperimentalRcPlayerApi::class)

package ee.schimke.composeai.rcplayer.compose

import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.semantics.AccessibilityAction
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsNode
import androidx.compose.ui.semantics.SemanticsPropertyKey
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SkikoComposeUiTest
import androidx.compose.ui.test.click
import androidx.compose.ui.test.doubleClick
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performTouchInput
import ee.schimke.composeai.rcplayer.compose.RcClickTestDocuments.AREA_DESCRIPTION
import ee.schimke.composeai.rcplayer.compose.RcClickTestDocuments.BOX_SIDE
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent

/**
 * The click an accessibility service or [inspector] performs on [path]'s component. An inspector's
 * click has no answer: its `true` is made up, so a test of [ClickPath.INSPECTION] asserts events.
 */
internal fun SkikoComposeUiTest.clickOf(
  path: ClickPath,
  inspector: RecordingInspector,
): () -> Boolean =
  when (path) {
    ClickPath.INSPECTION ->
      inspector.live.single().let {
        {
          it()
          true
        }
      }
    ClickPath.MULTI_LONG_CLICK ->
      fetchedAction(onNode(hasClickAction()).fetchSemanticsNode(), SemanticsActions.OnLongClick)
    ClickPath.CLICK_AREA ->
      clickAction(onNodeWithContentDescription(AREA_DESCRIPTION).fetchSemanticsNode())
    ClickPath.CLICK_AREA_CUSTOM_ACTION ->
      customAction(onNodeWithContentDescription(AREA_DESCRIPTION).fetchSemanticsNode())
    else -> clickAction(onNode(hasClickAction()).fetchSemanticsNode())
  }

internal fun fetchedAction(
  node: SemanticsNode,
  key: SemanticsPropertyKey<AccessibilityAction<() -> Boolean>>,
): () -> Boolean {
  val action = requireNotNull(node.config[key].action)
  return { action() }
}

internal fun clickAction(node: SemanticsNode): () -> Boolean =
  fetchedAction(node, SemanticsActions.OnClick)

internal fun customAction(node: SemanticsNode): () -> Boolean {
  val action = node.config[SemanticsActions.CustomActions].single()
  return { action.action() }
}

@Composable
internal fun ClickPlayer(
  document: RcDocument,
  executionLimits: RcComposeExecutionLimits,
  modifier: Modifier = Modifier,
  onEvent: (RcPlayerEvent) -> Unit,
) {
  RcComposePlayer(
    prepared = remember(document) { RcPreparedDocument(document) },
    executionLimits = executionLimits,
    modifier = modifier,
    onEvent = onEvent,
  )
}

/** Longer than any double-click window, so a single click that waited for a second ran. */
internal const val PAST_DOUBLE_CLICK_WINDOW_MILLIS = 1_000L

/** The accessibility click of [path]'s component. */
internal fun SkikoComposeUiTest.accessibilityClickOf(path: TapPath): () -> Boolean =
  when (path) {
    TapPath.LONG_PRESS ->
      fetchedAction(onNode(hasClickAction()).fetchSemanticsNode(), SemanticsActions.OnLongClick)
    TapPath.CLICK_AREA ->
      clickAction(onNodeWithContentDescription(AREA_DESCRIPTION).fetchSemanticsNode())
    else -> clickAction(onNode(hasClickAction()).fetchSemanticsNode())
  }

/** Presses [path]'s component the way a pointer does, then lets its double-click window pass. */
internal fun SkikoComposeUiTest.press(path: TapPath) {
  val node = onNode(hasClickAction())
  when (path) {
    TapPath.LONG_PRESS -> node.performTouchInput { longClick() }
    TapPath.DOUBLE_TAP -> node.performTouchInput { doubleClick() }
    TapPath.CLICK_AREA ->
      onNodeWithContentDescription(AREA_DESCRIPTION).performTouchInput {
        click(Offset(BOX_SIDE / 2, BOX_SIDE / 2))
      }
    TapPath.TOUCH_DOWN -> onRoot().performTouchInput { click(Offset(BOX_SIDE / 2, BOX_SIDE / 2)) }
    else -> node.performTouchInput { click() }
  }
  mainClock.advanceTimeBy(PAST_DOUBLE_CLICK_WINDOW_MILLIS)
  waitForIdle()
}
