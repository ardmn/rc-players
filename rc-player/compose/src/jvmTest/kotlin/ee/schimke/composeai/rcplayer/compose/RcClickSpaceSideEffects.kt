@file:OptIn(
  ExperimentalTestApi::class,
  ExperimentalRcPlayerApi::class,
  ExperimentalComposeUiApi::class,
)

package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SkikoComposeUiTest
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.onRoot
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.SETTLE_MILLIS
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent

private const val RIPPLE_MILLIS = 100L

internal data class SideEffects(
  val touchActions: List<RcPlayerEvent>,
  val hostScroll: Int,
  val haptics: List<HapticFeedbackType>,
  val semantics: List<String>,
  val restingPixels: Int,
  val pressedPixels: Int,
) {
  fun differences(actual: SideEffects): List<String> =
    listOf(
        Triple("TOUCH actions", touchActions, actual.touchActions),
        Triple("host scroll", hostScroll, actual.hostScroll),
        Triple("haptics", haptics, actual.haptics),
        Triple("semantics and focus stops", semantics, actual.semantics),
        Triple("pixels at rest", restingPixels, actual.restingPixels),
        Triple("ripple pixels", pressedPixels, actual.pressedPixels),
      )
      .filter { it.second != it.third }
      .map { "${it.first}: expected=${it.second} actual=${it.third}" }
}

internal fun Player.sideEffects(scene: Scene, firstOnly: Boolean): SideEffects {
  hosted = true
  show(scene, documentFor(scene, firstOnly, ripple = true))
  val semantics =
    test.onAllNodes(hasClickAction()).fetchSemanticsNodes().map {
      "${it.boundsInRoot} role=${it.config.getOrNull(SemanticsProperties.Role)} " +
        "focusable=${it.config.getOrNull(SemanticsProperties.Focused) != null}"
    }
  val resting = test.pixels()
  var pressed = resting
  test.mainClock.autoAdvance = false
  test.gesture(scene) {
    test.mainClock.advanceTimeBy(RIPPLE_MILLIS)
    pressed = test.pixels()
  }
  test.mainClock.advanceTimeBy(SETTLE_MILLIS)
  test.mainClock.autoAdvance = true
  test.waitForIdle()
  val result =
    SideEffects(
      events.filter { it.id() == TOUCH_HANDLER },
      scroll.value,
      haptics.toList(),
      semantics,
      resting,
      pressed,
    )
  hosted = false
  return result
}

private fun SkikoComposeUiTest.pixels(): Int {
  val map = onRoot().captureToImage().toPixelMap()
  return map.buffer.contentHashCode()
}
