@file:OptIn(ExperimentalTestApi::class, ExperimentalRcPlayerApi::class)

package ee.schimke.composeai.rccreation.extensionsample

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.SkikoComposeUiTest
import androidx.compose.ui.test.click
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.compose.capture.captureCommonRemoteDocument
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteComposable
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.clickable
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxSize as remoteFillMaxSize
import ee.schimke.composeai.rccreation.compose.state.MutableRemoteFloat
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rcexpansion.RcExpansionBody
import ee.schimke.composeai.rcexpansion.RcExpansionRewriter
import ee.schimke.composeai.rcexpansion.RcExtensionExpansion
import ee.schimke.composeai.rcplayer.compose.ExperimentalRcPlayerApi
import ee.schimke.composeai.rcplayer.compose.RcComposePlayer
import ee.schimke.composeai.rcplayer.compose.RcLiveDocument
import ee.schimke.composeai.rcplayer.compose.RcPlayerExtension
import ee.schimke.composeai.rcplayer.compose.RcPlayerExtensions
import ee.schimke.composeai.rcplayer.editstream.RcChangeset
import ee.schimke.composeai.rcplayer.editstream.RcWireIndex
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcWireExtensions
import kotlin.test.assertEquals
import kotlinx.coroutines.runBlocking

/** [RcEachText] over the rows the host has, by `:rc-extension-expansion`. */
val AcmeRowsTest by testSuite {
  for (live in listOf(false, true)) {
    val player = if (live) "a live document" else "a document"
    test("the host picks the rows of $player as it plays, and each row keeps its state") {
      val shown = mutableStateOf(listOf(0, 1))
      val bytes = record {
        RemoteColumn(RemoteModifier.remoteFillMaxSize()) {
          EachText((SPEAKERS + "Mary Jackson").map { it.rs }) { speaker ->
            val taps = remember { MutableRemoteFloat(0f) }
            RemoteText(
              rememberInitials(speaker) + " " + taps.toRemoteInt().toRemoteString(),
              RemoteModifier.clickable(cycle(taps, step = 1f, last = 9f)),
            )
          }
        }
      }
      playing({
        val extensions = remember { RcPlayerExtensions(PickedRows { shown.value }) }
        if (live) {
          val document = remember { RcLiveDocument(bytes, AcmeExtension.wire) }
          RcComposePlayer(document, extensions, Modifier.fillMaxSize())
        } else {
          RcComposePlayer(bytes, extensions, Modifier.fillMaxSize())
        }
      }) {
        assertEquals(listOf("AL 0", "GH 0"), texts())
        onNode(hasText("GH 0")).performTouchInput { click() }
        waitForIdle()
        assertEquals(listOf("AL 0", "GH 1"), texts())
        shown.value = listOf(2, 1)
        waitForIdle()
        assertEquals(listOf("MJ 0", "GH 1"), texts())
        // A row that went starts again.
        shown.value = listOf(0, 1, 2)
        waitForIdle()
        assertEquals(listOf("AL 0", "GH 1", "MJ 0"), texts())
        shown.value = emptyList()
        waitForIdle()
        assertEquals(emptyList(), texts())
      }
    }
  }

  test("each row keeps its state when the host's list and the document change together") {
    val shown = mutableStateOf(listOf(0, 1, 2))
    val versions = listOf(null, "Speakers", null).map(::tapsCard)
    val changesets =
      versions
        .map { RcWireIndex.of(it, AcmeExtension.wire) }
        .zipWithNext { a, b ->
          RcChangeset.derive(a, b)
        }
    val document = RcLiveDocument(versions[0], AcmeExtension.wire)
    playing({
      val extensions = remember { RcPlayerExtensions(PickedRows { shown.value }) }
      RcComposePlayer(document, extensions, Modifier.fillMaxSize())
    }) {
      onNode(hasText("MJ 0")).performTouchInput { click() }
      waitForIdle()
      runOnIdle {
        shown.value = listOf(2, 0, 1)
        document.applyChangeset(changesets[0])
      }
      waitForIdle()
      assertEquals(listOf("Speakers", "MJ 1", "AL 0", "GH 0"), texts())
      onNode(hasText("GH 0")).performTouchInput { click() }
      waitForIdle()
      runOnIdle {
        shown.value = listOf(1, 0, 2)
        document.applyChangeset(changesets[1])
      }
      waitForIdle()
      assertEquals(listOf("GH 1", "AL 0", "MJ 1"), texts())
    }
  }
}

/** Has [RcEachText] play only the texts the host has [picked], by their place in the document. */
private class PickedRows(private val picked: () -> List<Int>) :
  RcPlayerExtension by AcmePlayerExtension {
  override fun createRewriter(extensions: RcWireExtensions) =
    RcExpansionRewriter(wire.id, extensions) {
      object : RcExtensionExpansion {
        override fun expand(operation: RcExtensionOperation, body: RcExpansionBody) {
          operation as RcEachText
          for (row in picked()) {
            body.repeat(mapOf(operation.itemId to operation.textIds[row]), key = row)
          }
        }
      }
    }
}

/** A row for each speaker with a count of its taps, under [title]. */
private fun tapsCard(title: String?): ByteArray = record {
  RemoteColumn(RemoteModifier.remoteFillMaxSize()) {
    if (title != null) RemoteText(title.rs)
    EachText((SPEAKERS + "Mary Jackson").map { it.rs }) { speaker ->
      val taps = remember { MutableRemoteFloat(0f) }
      RemoteText(
        rememberInitials(speaker) + " " + taps.toRemoteInt().toRemoteString(),
        RemoteModifier.clickable(cycle(taps, step = 1f, last = 9f)),
      )
    }
  }
}

private fun record(content: @Composable @RemoteComposable () -> Unit): ByteArray = runBlocking {
  captureCommonRemoteDocument(DISPLAY, profile = PROFILE, content = content)
}

private fun playing(content: @Composable () -> Unit, block: SkikoComposeUiTest.() -> Unit) =
  runSkikoComposeUiTest(Size(280f, 220f), Density(1f)) {
    setContent(content)
    waitForIdle()
    block()
  }

/** The texts shown, in document order. */
private fun SkikoComposeUiTest.texts(): List<String> =
  onAllNodes(SemanticsMatcher.keyIsDefined(SemanticsProperties.Text), useUnmergedTree = true)
    .fetchSemanticsNodes()
    .map { node -> node.config[SemanticsProperties.Text].joinToString("") }
