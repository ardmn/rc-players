@file:OptIn(
  ExperimentalTestApi::class,
  ExperimentalRcPlayerApi::class,
  ExperimentalComposeUiApi::class,
)

package ee.schimke.composeai.rcplayer.compose

import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.performKeyInput
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.pressKey
import androidx.compose.ui.test.requestFocus
import ee.schimke.composeai.rcplayer.compose.RcClickChainTestBase.click
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent

/** The events of every way to click without a point, each way on a fresh player. */
internal fun Player.pointless(
  scene: Scene,
  firstOnly: Boolean,
): Map<String, List<RcPlayerEvent>> {
  val document = documentFor(scene, firstOnly)
  val results = mutableMapOf<String, List<RcPlayerEvent>>()
  fun record(way: String, click: () -> Unit) {
    show(scene, document)
    click()
    test.waitForIdle()
    results[way] = events.toList()
  }
  show(scene, document)
  val nodes = test.onAllNodes(hasClickAction()).fetchSemanticsNodes().size
  for (node in 0 until nodes) {
    record("accessibility node $node") {
      test.onAllNodes(hasClickAction())[node].performSemanticsAction(SemanticsActions.OnClick)
    }
    record("Enter on node $node") {
      test.onAllNodes(hasClickAction())[node].requestFocus()
      test.onAllNodes(hasClickAction())[node].performKeyInput { pressKey(Key.Enter) }
    }
  }
  val session = RcNativeSnapshotSession(RcDocumentCodec.encode(document))
  for (component in 0 until scene.components) {
    val componentId = COMPONENT_ID + component * HANDLERS
    // A host listener switches flattening off, so only this way has one.
    listening = true
    record("host listener $component") { registered[componentId]?.toList()?.forEach { it() } }
    listening = false
    results["snapshot $component"] =
      session.click(componentId = componentId).events.map {
        RcPlayerEvent.HostAction(it.actionId)
      }
  }
  return results
}
