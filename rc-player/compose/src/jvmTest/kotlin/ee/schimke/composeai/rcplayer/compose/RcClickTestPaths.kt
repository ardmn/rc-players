package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.layout.LayoutCoordinates
import ee.schimke.composeai.rcplayer.compose.RcClickTestDocuments.FIRST_ACTION
import ee.schimke.composeai.rcplayer.compose.RcClickTestDocuments.SECOND_ACTION
import ee.schimke.composeai.rcplayer.compose.RcClickTestDocuments.clickAreaDocument
import ee.schimke.composeai.rcplayer.compose.RcClickTestDocuments.clickBlock
import ee.schimke.composeai.rcplayer.compose.RcClickTestDocuments.clickableColumn
import ee.schimke.composeai.rcplayer.compose.RcClickTestDocuments.clickableColumnOf
import ee.schimke.composeai.rcplayer.compose.RcClickTestDocuments.hostOfEmbedded
import ee.schimke.composeai.rcplayer.protocol.RcClickModifier
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcMultiClickModifier
import ee.schimke.composeai.rcplayer.protocol.RcMultiClickType
import ee.schimke.composeai.rcplayer.protocol.RcTouchDownModifier

/** One way an accessibility or inspector action reaches the player. */
internal enum class ClickPath {
  /** A plain click modifier through a real clickable. */
  CLICKABLE,
  /** A single-click modifier through the player's own multi-click node. */
  MULTI_CLICK,
  /** A long-click modifier through the player's own multi-click node. */
  MULTI_LONG_CLICK,
  /** The click an inspector is handed. */
  INSPECTION,
  /** A plain clickable the player flattens into its container. */
  FLAT_TAP,
  /** A clickable of a document embedded in the host's. */
  EMBEDDED,
  /** A legacy click area, run from its semantics click. */
  CLICK_AREA,
  /** A legacy click area, run from its semantics custom action. */
  CLICK_AREA_CUSTOM_ACTION,
}

/** One way a pointer reaches the player. */
internal enum class TapPath {
  /** A plain click modifier through a real clickable. */
  CLICKABLE,
  /** A plain clickable the player flattens into its container. */
  FLAT_TAP,
  /** A single click of a node with no double click: it runs at once. */
  SINGLE_IMMEDIATE,
  /** A single click that waited out the double-click window. */
  SINGLE_AFTER_DOUBLE_WINDOW,
  /** Two presses within the double-click window. */
  DOUBLE_TAP,
  /** A long press. */
  LONG_PRESS,
  /** A legacy click area. */
  CLICK_AREA,
  /** The touch-down action of a component; the accessibility click is of a box beside it. */
  TOUCH_DOWN,
}

/** Remembers the clicks an inspector was told it can run, the latest of each component last. */
internal class RecordingInspector : RcComponentCoordinatesListener {
  val live = mutableListOf<() -> Unit>()

  /** Runs when a click is reported, as an effect of the composition that made its player. */
  var onAdded: (click: () -> Unit) -> Unit = {}

  override fun onPositioned(componentId: Int, coordinates: LayoutCoordinates) {}

  override fun onClickActionAdded(componentId: Int, click: () -> Unit) {
    live += click
    onAdded(click)
  }

  override fun onClickActionRemoved(componentId: Int, click: () -> Unit) {
    live -= click
  }
}

internal fun ClickPath.document(): RcDocument =
  when (this) {
    ClickPath.CLICKABLE,
    ClickPath.INSPECTION,
    ClickPath.FLAT_TAP -> clickableColumn(RcClickModifier, FIRST_ACTION)
    ClickPath.MULTI_CLICK ->
      clickableColumn(RcMultiClickModifier(RcMultiClickType.SINGLE), FIRST_ACTION)
    ClickPath.MULTI_LONG_CLICK ->
      clickableColumn(RcMultiClickModifier(RcMultiClickType.LONG), FIRST_ACTION)
    ClickPath.CLICK_AREA,
    ClickPath.CLICK_AREA_CUSTOM_ACTION -> clickAreaDocument()
    ClickPath.EMBEDDED -> hostOfEmbedded(clickableColumn(RcClickModifier, FIRST_ACTION))
  }

internal fun TapPath.document(): RcDocument =
  when (this) {
    TapPath.CLICKABLE,
    TapPath.FLAT_TAP -> clickableColumn(RcClickModifier, FIRST_ACTION)
    TapPath.SINGLE_IMMEDIATE ->
      clickableColumn(RcMultiClickModifier(RcMultiClickType.SINGLE), FIRST_ACTION)
    TapPath.SINGLE_AFTER_DOUBLE_WINDOW,
    TapPath.DOUBLE_TAP ->
      clickableColumnOf(
        clickBlock(RcMultiClickModifier(RcMultiClickType.SINGLE), FIRST_ACTION) +
          clickBlock(RcMultiClickModifier(RcMultiClickType.DOUBLE), SECOND_ACTION),
      )
    TapPath.LONG_PRESS -> clickableColumn(RcMultiClickModifier(RcMultiClickType.LONG), FIRST_ACTION)
    TapPath.CLICK_AREA -> clickAreaDocument()
    TapPath.TOUCH_DOWN ->
      clickableColumnOf(
        clickBlock(RcTouchDownModifier, FIRST_ACTION),
        clickBlock(RcClickModifier, SECOND_ACTION),
      )
  }

/** `MAX_CLICK_REENTRANCY_DEPTH`, CoreDocument.java:1872. */
internal const val ANDROIDX_MAXIMUM_CLICK_DEPTH = 128

/** CoreDocument.java:1883-1884. */
internal const val ANDROIDX_REFUSAL_MESSAGE = "Maximum click re-entrancy depth exceeded"

/** `CoreDocument.performClick` lets `maximum + 1` frames nest (check before increment, :1883). */
internal fun nestedFrames(maximum: Int): Int = maximum + 1

/** An accessibility click enters two frames per cycle: the component's and its host action's. */
internal fun a11yEvents(maximum: Int): Int = nestedFrames(maximum) / 2

/** A Compose test stops a host that clicks again from every event after this many limits' worth. */
internal const val LIMITS_BEFORE_THE_TEST_CAP = 3
