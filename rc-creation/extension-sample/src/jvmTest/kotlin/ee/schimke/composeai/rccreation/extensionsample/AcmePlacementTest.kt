@file:OptIn(ExperimentalTestApi::class, ExperimentalRcPlayerApi::class)

package ee.schimke.composeai.rccreation.extensionsample

import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SkikoComposeUiTest
import androidx.compose.ui.test.v2.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.common.RcPlatformProfiles
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.capture.captureCommonRemoteDocument
import ee.schimke.composeai.rccreation.compose.layout.RemoteBox
import ee.schimke.composeai.rccreation.compose.layout.RemoteCanvas
import ee.schimke.composeai.rccreation.compose.layout.RemoteCollapsibleColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteComposable
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.extension
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxSize
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxWidth
import ee.schimke.composeai.rccreation.compose.modifier.height
import ee.schimke.composeai.rccreation.compose.modifier.padding as remotePadding
import ee.schimke.composeai.rccreation.compose.state.RemotePaint
import ee.schimke.composeai.rccreation.compose.state.rdp
import ee.schimke.composeai.rccreation.compose.state.rf
import ee.schimke.composeai.rcplayer.compose.ExperimentalRcPlayerApi
import ee.schimke.composeai.rcplayer.compose.RcComposePlayer
import ee.schimke.composeai.rcplayer.compose.RcExtensionDrawScope
import ee.schimke.composeai.rcplayer.compose.RcExtensionPlacement
import ee.schimke.composeai.rcplayer.compose.RcExtensionSession
import ee.schimke.composeai.rcplayer.compose.RcPlayerExtension
import ee.schimke.composeai.rcplayer.compose.RcPlayerExtensions
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlinx.coroutines.runBlocking

/** Where the player tells a session its components are, in a window of 100 by 100. */
val AcmePlacementTest by testSuite {
  test("a canvas is where its drawing is, under the id it is drawn with") {
    val placed = Placed()
    val document = captured {
      RemoteColumn(RemoteModifier.fillMaxSize()) {
        RemoteBox(RemoteModifier.fillMaxWidth().height(30.rdp))
        RemoteCanvas(RemoteModifier.fillMaxWidth().height(40.rdp)) {
          drawStar(5, 1f.rf, RemotePaint())
        }
      }
    }
    playing({ Player(document, placed) }) {
      val (placement) = placed.now
      assertEquals(Rect(0f, 30f, 100f, 70f), placement.bounds)
      assertEquals(placement.bounds, placement.visible)
      assertEquals(Size(100f, 100f), placement.window)
      assertEquals<List<RcExtensionOperation>>(
        listOf(RcDrawStar(5, RcFloatWord.literal(1f))),
        placement.operations,
      )
      assertEquals(setOf(placement.componentId), placed.drawnIn)
    }
  }

  test("moving the player moves its components, and the window clips them") {
    val placed = Placed()
    var top by mutableStateOf(0)
    val document = captured { RemoteBox(star(5).fillMaxSize().remotePadding(10.rdp)) }
    playing({ Player(document, placed, Modifier.padding(top = top.dp).size(50.dp)) }) {
      val (placement) = placed.now
      assertEquals(Rect(0f, 0f, 50f, 50f), placement.visible)
      top = 40
      waitForIdle()
      assertTrue(placed.now.single() === placement)
      assertEquals(Rect(0f, 40f, 50f, 90f), placement.visible)
    }
  }

  test("a component its collapsible layout drops is removed, and placed when there is room") {
    val placed = Placed()
    var height by mutableStateOf(80)
    val document = captured {
      RemoteCollapsibleColumn(RemoteModifier.fillMaxSize()) {
        for (points in 3..4) RemoteBox(star(points).fillMaxWidth().height(40.rdp))
      }
    }
    fun points() = placed.now.flatMap { it.operations }.map { (it as RcDrawStar).points }.sorted()
    playing({ Player(document, placed, Modifier.size(100.dp, height.dp)) }) {
      assertEquals(listOf(3, 4), points())
      height = 60
      waitForIdle()
      assertEquals(listOf(3), points())
      height = 80
      waitForIdle()
      assertEquals(listOf(3, 4), points())
    }
  }

  test("everything placed is removed when the document leaves") {
    val placed = Placed()
    var shown by mutableStateOf(true)
    val document = captured { RemoteBox(star(5).fillMaxSize()) }
    playing({ if (shown) Player(document, placed) }) {
      assertEquals(1, placed.now.size)
      shown = false
      waitForIdle()
      assertEquals(0, placed.now.size)
    }
  }

  test("a session that doesn't ask is not told") {
    val placed = Placed(tracks = false)
    val document = captured { RemoteBox(star(5).fillMaxSize()) }
    playing({ Player(document, placed) }) { assertEquals(0, placed.now.size) }
  }
}

private fun star(points: Int) = RemoteModifier.extension {
  RcDrawStar(points, RcFloatWord.literal(1f))
}

/** The components the player has said are there, and those it drew in. */
private class Placed(private val tracks: Boolean = true) : RcPlayerExtension {
  val now = LinkedHashSet<RcExtensionPlacement>()
  val drawnIn = HashSet<Int>()

  override val wire = AcmeExtension

  override fun createSession(document: RcDocument, state: RcPlayerState) =
    object : RcExtensionSession {
      override val tracksPlacement = tracks

      override fun draw(operation: RcExtensionOperation, scope: RcExtensionDrawScope) {
        drawnIn += scope.componentId
      }

      override fun placed(placement: RcExtensionPlacement) {
        now += placement
      }

      override fun removed(placement: RcExtensionPlacement) {
        assertTrue(now.remove(placement), "removed without having been placed")
      }
    }
}

private operator fun <T> Set<T>.component1(): T = single()

private fun captured(content: @Composable @RemoteComposable () -> Unit): ByteArray = runBlocking {
  captureCommonRemoteDocument(
    RemoteCreationDisplayInfo(100, 100, 160),
    profile = RcPlatformProfiles.ANDROIDX.withVendorExtensions(),
    content = content,
  )
}

@Composable
private fun Player(
  document: ByteArray,
  placed: Placed,
  modifier: Modifier = Modifier.size(100.dp),
) {
  RcComposePlayer(document, remember { RcPlayerExtensions(placed) }, modifier)
}

private fun playing(
  content: @Composable () -> Unit,
  check: SkikoComposeUiTest.() -> Unit,
) =
  runSkikoComposeUiTest(Size(100f, 100f), Density(1f)) {
    setContent(content)
    waitForIdle()
    check()
  }
