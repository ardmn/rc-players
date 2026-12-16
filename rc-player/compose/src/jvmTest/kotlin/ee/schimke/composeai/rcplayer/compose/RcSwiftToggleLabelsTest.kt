package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.v2.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent
import kotlin.test.Test
import kotlin.test.assertEquals

/**
 * Swift `RemoteToggle` rows played by the CMP player, from `SwiftToggleLabels-200x100.rc` (its
 * Swift source is in `rc-fixtures/README.md`): a titled toggle and one labelled by a button.
 */
@OptIn(ExperimentalTestApi::class, ExperimentalComposeUiApi::class)
class RcSwiftToggleLabelsTest {
  private val labelFixture =
    checkNotNull(javaClass.getResourceAsStream("/rc-fixtures/SwiftToggleLabels-200x100.rc")).use {
      it.readBytes()
    }
  private val viewport = Size(width = 200f, height = 100f)
  /** The fixture is encoded at display scale 1, so one dp is one pixel. */
  private val oneDpPerPixel = Density(density = 1f)
  /** The titles the fixture's Swift source gives the titled toggle and the label's button. */
  private val plainTitle = "Plain"
  private val innerTitle = "Inner"
  /** The host action id of the "Inner" button in the fixture's custom label. */
  private val innerActionId = 87
  private val switchRole =
    SemanticsMatcher.expectValue(key = SemanticsProperties.Role, expectedValue = Role.Switch)
  private val buttonRole =
    SemanticsMatcher.expectValue(key = SemanticsProperties.Role, expectedValue = Role.Button)
  private val off =
    SemanticsMatcher.expectValue(key = SemanticsProperties.StateDescription, expectedValue = "Off")
  private val on =
    SemanticsMatcher.expectValue(key = SemanticsProperties.StateDescription, expectedValue = "On")

  @Test
  fun titledToggleIsOneSwitchThatFlipsOnClick() =
    runSkikoComposeUiTest(size = viewport, density = oneDpPerPixel) {
      playFixture(hostActions = mutableListOf())
      val plain = onNode(switchRole and hasText(plainTitle) and hasClickAction())

      plain.assert(off).performSemanticsAction(SemanticsActions.OnClick)
      plain.assert(on)
    }

  @Test
  fun customLabelToggleFlipsOnClick() =
    runSkikoComposeUiTest(size = viewport, density = oneDpPerPixel) {
      playFixture(hostActions = mutableListOf())
      val custom = onNode(switchRole and !hasText(plainTitle) and hasClickAction())

      custom.assert(off).performSemanticsAction(SemanticsActions.OnClick)
      custom.assert(on)
    }

  @Test
  fun buttonInACustomLabelIsItsOwnButtonElement() =
    runSkikoComposeUiTest(size = viewport, density = oneDpPerPixel) {
      playFixture(hostActions = mutableListOf())

      onAllNodes(hasClickAction()).assertCountEquals(3)
      onNode(buttonRole and hasText(innerTitle) and hasClickAction()).assertExists()
    }

  @Test
  fun buttonInACustomLabelRunsItsOwnActionAndLeavesTheToggle() =
    runSkikoComposeUiTest(size = viewport, density = oneDpPerPixel) {
      val hostActions = mutableListOf<RcPlayerEvent.HostAction>()
      playFixture(hostActions = hostActions)
      val inner = onNode(buttonRole and hasText(innerTitle) and hasClickAction())
      val innerAction = RcPlayerEvent.HostAction(actionId = innerActionId)

      inner.performClick()
      inner.performSemanticsAction(SemanticsActions.OnClick)

      runOnIdle { assertEquals(expected = listOf(innerAction, innerAction), actual = hostActions) }
      onNode(switchRole and !hasText(plainTitle) and hasClickAction()).assert(off)
    }

  private fun ComposeUiTest.playFixture(hostActions: MutableList<RcPlayerEvent.HostAction>) {
    setContent {
      RcComposePlayer(
        bytes = labelFixture,
        onEvent = { event -> if (event is RcPlayerEvent.HostAction) hostActions += event },
      )
    }
  }
}
