package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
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

@OptIn(ExperimentalTestApi::class, ExperimentalComposeUiApi::class)
class RcSwiftToggleLabelsTest {
  private val labelFixture =
    checkNotNull(javaClass.getResourceAsStream("/rc-fixtures/SwiftToggleLabels-200x100.rc")).use {
      it.readBytes()
    }
  private val viewport = Size(width = 200f, height = 100f)
  private val innerActionId = 87
  private val switchRole = SemanticsMatcher.expectValue(SemanticsProperties.Role, Role.Switch)
  private val buttonRole = SemanticsMatcher.expectValue(SemanticsProperties.Role, Role.Button)
  private val off = SemanticsMatcher.expectValue(SemanticsProperties.StateDescription, "Off")
  private val on = SemanticsMatcher.expectValue(SemanticsProperties.StateDescription, "On")

  @Test
  fun plainLabelMergesAndInteractiveLabelKeepsItsOwnAction() =
    runSkikoComposeUiTest(size = viewport, density = Density(1f)) {
      val actions = mutableListOf<RcPlayerEvent.HostAction>()
      setContent {
        RcComposePlayer(
          labelFixture,
          onEvent = { event ->
            if (event is RcPlayerEvent.HostAction) actions += event
          },
        )
      }

      val plain = onNode(switchRole and hasText("Plain") and hasClickAction())
      val custom = onNode(switchRole and !hasText("Plain") and hasClickAction())
      val inner = onNode(buttonRole and hasText("Inner") and hasClickAction())
      onAllNodes(hasClickAction()).assertCountEquals(3)
      plain.assert(off).performSemanticsAction(SemanticsActions.OnClick)
      plain.assert(on)
      custom.assert(off)

      inner.performClick()
      runOnIdle { assertEquals(listOf(RcPlayerEvent.HostAction(innerActionId)), actions) }
      custom.assert(off)
      inner.performSemanticsAction(SemanticsActions.OnClick)
      custom.assert(off).performSemanticsAction(SemanticsActions.OnClick)
      custom.assert(on)
      runOnIdle {
        val innerAction = RcPlayerEvent.HostAction(innerActionId)
        assertEquals(listOf(innerAction, innerAction), actions)
      }
    }
}
