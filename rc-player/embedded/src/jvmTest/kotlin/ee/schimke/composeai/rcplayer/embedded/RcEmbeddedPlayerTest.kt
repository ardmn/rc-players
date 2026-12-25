@file:OptIn(ExperimentalTestApi::class, ExperimentalComposeUiApi::class)

package ee.schimke.composeai.rcplayer.embedded

import androidx.compose.foundation.layout.size
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SkikoComposeUiTest
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.click
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.runSkikoComposeUiTest
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.bridge.LocalRcHostBridge
import ee.schimke.composeai.rccreation.bridge.RcComponentIds
import ee.schimke.composeai.rccreation.compose.action.hostAction
import ee.schimke.composeai.rccreation.compose.action.valueChangeAction
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.capture.captureCommonRemoteDocument
import ee.schimke.composeai.rccreation.compose.layout.RemoteBox
import ee.schimke.composeai.rccreation.compose.layout.RemoteCollapsibleRow
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteComposable
import ee.schimke.composeai.rccreation.compose.layout.RemoteFitBox
import ee.schimke.composeai.rccreation.compose.layout.RemoteImage
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.modifier.MaxExplicitComponentId
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.background
import ee.schimke.composeai.rccreation.compose.modifier.clickable
import ee.schimke.composeai.rccreation.compose.modifier.componentId
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxSize
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxWidth
import ee.schimke.composeai.rccreation.compose.modifier.padding
import ee.schimke.composeai.rccreation.compose.modifier.size
import ee.schimke.composeai.rccreation.compose.modifier.visibility
import ee.schimke.composeai.rccreation.compose.modifier.width
import ee.schimke.composeai.rccreation.compose.state.MutableRemoteInt
import ee.schimke.composeai.rccreation.compose.state.RemoteColor
import ee.schimke.composeai.rccreation.compose.state.RemoteImageBitmap
import ee.schimke.composeai.rccreation.compose.state.rc
import ee.schimke.composeai.rccreation.compose.state.rdp
import ee.schimke.composeai.rccreation.compose.state.rf
import ee.schimke.composeai.rccreation.compose.state.ri
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rcplayer.compose.LocalRcComponentCoordinates
import ee.schimke.composeai.rcplayer.compose.RcComponentCoordinatesListener
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.runtime.RcPlayerEvent
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue
import kotlinx.coroutines.runBlocking

val RcEmbeddedPlayerTest by testSuite {
  test("a bridged value reaches the player without a new document") {
    playerTest {
      var swatch by mutableStateOf(Color.Red)
      val documents = mutableListOf<RcDocument>()
      setContent {
        RcEmbeddedPlayer(display, Modifier.size(100.dp), onDocument = { documents += it }) {
          Swatch { swatch }
        }
      }
      awaitDocuments(documents, 1)
      assertEquals(Color.Red, centre())

      swatch = Color.Blue
      waitUntil { centre() == Color.Blue }
      // Time for a render the remote session might owe (it runs off the test's clock).
      settleOffThread()
      // The value went through the player's named values: no recomposition of the remote content,
      // no render, no new document, so the player kept its state.
      assertEquals(1, documents.size)
    }
  }

  /**
   * Content under a new `key` that captures a plain value rebinds the same name. The player's
   * override has to follow the new reader, or it keeps painting the old value over the new
   * document's default.
   */
  test("a rebinding to a plain value reaches the player") {
    playerTest {
      var host by mutableStateOf(Color.Red)
      val documents = mutableListOf<RcDocument>()
      setContent {
        val plain = host
        RcEmbeddedPlayer(
          display,
          Modifier.size(100.dp),
          onDocument = { documents += it },
          key = plain,
        ) {
          Swatch { plain }
        }
      }
      // Nothing is drawn, and the root has no size to capture, until the first document arrives.
      awaitDocuments(documents, 1)
      waitUntil { centre() == Color.Red }

      host = Color.Blue
      waitUntil { centre() == Color.Blue }
    }
  }

  /**
   * A bridged name the content stops declaring stops overriding the player: content that then
   * declares the same name directly plays its own default.
   */
  test("a name no longer bridged plays the documents default") {
    playerTest {
      var bridged by mutableStateOf(true)
      val documents = mutableListOf<RcDocument>()
      setContent {
        val declare = bridged
        RcEmbeddedPlayer(
          display,
          Modifier.size(100.dp),
          onDocument = { documents += it },
          key = declare,
        ) {
          if (declare) Swatch { Color.Red }
          else
            RemoteBox(
              RemoteModifier.fillMaxSize()
                .background(RemoteColor.createNamedRemoteColor("swatch", Color.Blue.toArgb())),
            )
        }
      }
      awaitDocuments(documents, 1)
      waitUntil { centre() == Color.Red }

      bridged = false
      waitUntil { centre() == Color.Blue }
    }
  }

  test("explicit ids stay below the documents own") {
    // The writer allocates from -2 (the root among them), composition from -1_000_000.
    assertFailsWith<IllegalArgumentException> { RemoteModifier.componentId(-2) }
    assertFailsWith<IllegalArgumentException> { RemoteModifier.componentId(-1_000_001) }
    assertFailsWith<IllegalArgumentException> { RcComponentIds<String>(first = -5) }
    assertEquals(MaxExplicitComponentId, RcComponentIds<String>().idFor("first"))
  }

  test("a structural edit produces a new document") {
    playerTest {
      var rows by mutableStateOf(1)
      val documents = mutableListOf<RcDocument>()
      setContent {
        RcEmbeddedPlayer(display, Modifier.size(100.dp), onDocument = { documents += it }) {
          RemoteColumn(RemoteModifier.fillMaxSize()) {
            repeat(rows) { RemoteBox(RemoteModifier.fillMaxWidth().size(10.rdp)) }
          }
        }
      }
      awaitDocuments(documents, 1)

      rows = 3
      awaitDocuments(documents, 2)
      // Re-rendering the retained tree gives the same document a fresh capture would.
      val fresh = runBlocking {
        captureCommonRemoteDocument(display, profile = RcEmbeddedPlayerProfile) {
          RemoteColumn(RemoteModifier.fillMaxSize()) {
            repeat(3) { RemoteBox(RemoteModifier.fillMaxWidth().size(10.rdp)) }
          }
        }
      }
      assertEquals(RcDocumentCodec.decode(fresh), documents.last())
    }
  }

  test("live and document modes write the same document") {
    playerTest {
      val documents = mutableListOf<RcDocument>()
      setContent {
        RcEmbeddedPlayer(display, Modifier.size(100.dp), onDocument = { documents += it }) {
          Swatch { Color.Green }
        }
      }
      awaitDocuments(documents, 1)

      // The default bridge is RcDocumentBridge: the self-contained document another process plays.
      val documentMode = runBlocking {
        captureCommonRemoteDocument(display, profile = RcEmbeddedPlayerProfile) {
          Swatch { Color.Green }
        }
      }

      assertEquals(RcDocumentCodec.decode(documentMode), documents.single())
    }
  }

  test("a bridged action calls its handler") {
    playerTest {
      var clicks = 0
      val documents = mutableListOf<RcDocument>()
      setContent {
        RcEmbeddedPlayer(display, Modifier.size(100.dp), onDocument = { documents += it }) {
          val bridge = LocalRcHostBridge.current
          RemoteBox(
            RemoteModifier.fillMaxSize()
              .background(Color.Gray.rc)
              .clickable(bridge.action("tapped") { clicks++ }),
          )
        }
      }
      awaitDocuments(documents, 1)

      onRoot().performTouchInput { click(center) }
      waitUntil(timeoutMillis = 5_000) { clicks == 1 }
    }
  }

  /**
   * A declaration lasts as long as the call that makes it. Content under a new key that no longer
   * bridges an action leaves its name to the host, rather than a stale handler catching it.
   */
  test("a declaration that leaves stops providing its name") {
    playerTest {
      var bridged by mutableStateOf(true)
      var clicks = 0
      var rendered = 0
      val events = mutableListOf<RcPlayerEvent>()
      setContent {
        val declare = bridged
        RcEmbeddedPlayer(
          display,
          Modifier.size(100.dp),
          onEvent = { events += it },
          onRendered = { rendered++ },
          key = declare,
        ) {
          val bridge = LocalRcHostBridge.current
          val action =
            if (declare) bridge.action("tapped") { clicks++ } else hostAction("tapped".rs)
          RemoteBox(RemoteModifier.fillMaxSize().background(Color.Gray.rc).clickable(action))
        }
      }
      waitUntil { rendered >= 1 }
      onRoot().performTouchInput { click(center) }
      waitUntil(timeoutMillis = 5_000) { clicks == 1 }

      val before = rendered
      bridged = false
      waitUntil { rendered > before }
      settleOffThread()
      onRoot().performTouchInput { click(center) }
      waitUntil { events.any { it is RcPlayerEvent.HostNamedAction } }
      assertEquals(1, clicks)
    }
  }

  test("host content is real compose laid out by the remote tree") {
    playerTest {
      var label by mutableStateOf("first")
      val documents = mutableListOf<RcDocument>()
      setContent {
        RcEmbeddedPlayer(display, Modifier.size(100.dp), onDocument = { documents += it }) {
          val bridge = LocalRcHostBridge.current
          RemoteColumn(RemoteModifier.fillMaxSize()) {
            bridge.HostContent(
              name = "label",
              modifier = RemoteModifier.fillMaxWidth().size(20.rdp),
              fallback = { RemoteBox(RemoteModifier.size(20.rdp)) },
            ) { modifier ->
              BasicText("host says $label", modifier)
            }
          }
        }
      }
      awaitDocuments(documents, 1)
      waitUntil { onAllNodesWithText("host says first").fetchSemanticsNodes().isNotEmpty() }

      label = "second"
      waitUntil { onAllNodesWithText("host says second").fetchSemanticsNodes().isNotEmpty() }
      settleOffThread()
      assertEquals(1, documents.size)
    }
  }

  test("host content declared later is shown") {
    playerTest {
      var names by mutableStateOf(listOf("one"))
      val documents = mutableListOf<RcDocument>()
      setContent {
        RcEmbeddedPlayer(display, Modifier.size(100.dp), onDocument = { documents += it }) {
          val bridge = LocalRcHostBridge.current
          RemoteColumn(RemoteModifier.fillMaxSize()) {
            for (name in names) key(name) {
              bridge.HostContent(
                name = name,
                modifier = RemoteModifier.fillMaxWidth().size(20.rdp),
                fallback = { RemoteBox(RemoteModifier.size(20.rdp)) },
              ) { modifier ->
                BasicText("slot $name", modifier)
              }
            }
          }
        }
      }
      awaitDocuments(documents, 1)
      waitUntil { onAllNodesWithText("slot one").fetchSemanticsNodes().isNotEmpty() }

      names = listOf("one", "two")
      waitUntil { onAllNodesWithText("slot two").fetchSemanticsNodes().isNotEmpty() }

      names = listOf("two")
      waitUntil { onAllNodesWithText("slot one").fetchSemanticsNodes().isEmpty() }
      assertEquals(1, onAllNodesWithText("slot two").fetchSemanticsNodes().size)
    }
  }

  test("a text edit keeps what a tap changed") {
    hiddenBoxSurvives(listOf("two"), listOf("three"))
  }

  test("an edit that renumbers ids keeps what a tap changed") {
    hiddenBoxSurvives(listOf("one", "two"), listOf("one", "two", "three"), listOf("three"))
  }

  /** The session that replaces a failed one continues the document still on screen. */
  test("recovering from a failed edit keeps what a tap changed") {
    playerTest {
      var edit by mutableStateOf("one")
      val failures = mutableListOf<Throwable>()
      val documents = mutableListOf<RcDocument>()
      setContent {
        val label = edit
        RcEmbeddedPlayer(
          display,
          Modifier.size(100.dp),
          onDocument = { documents += it },
          onFailure = { failures += it },
          key = label,
        ) {
          check(label != "bad") { "bad edit" }
          HideableBox(listOf(label))
        }
      }
      awaitDocuments(documents, 1)
      waitUntil(timeoutMillis = 5_000) { boxColor() == Color.Red }
      onRoot().performTouchInput { click(Offset(50f, 20f)) }
      waitUntil(timeoutMillis = 5_000) { boxColor() != Color.Red }

      edit = "bad"
      waitUntil(timeoutMillis = 5_000) { failures.isNotEmpty() }
      edit = "two"
      awaitDocuments(documents, 2)
      settleOffThread()
      assertTrue(boxColor() != Color.Red, "recovering brought the hidden box back")
    }
  }

  test("a failing design is reported and recovers on the next edit") {
    playerTest {
      var broken by mutableStateOf(false)
      var rows by mutableStateOf(1)
      val failures = mutableListOf<Throwable>()
      val documents = mutableListOf<RcDocument>()
      setContent {
        RcEmbeddedPlayer(
          display,
          Modifier.size(100.dp),
          onDocument = { documents += it },
          onFailure = { failures += it },
          key = rows,
        ) {
          check(!broken) { "bad design" }
          RemoteColumn(RemoteModifier.fillMaxSize()) {
            repeat(rows) { RemoteBox(RemoteModifier.fillMaxWidth().size(10.rdp)) }
          }
        }
      }
      waitUntil { documents.size == 1 }

      broken = true
      waitUntil { failures.isNotEmpty() }
      // The host composition is still alive, and the last good document is still playing.
      assertEquals("bad design", failures.single().message)
      assertEquals(1, documents.size)

      broken = false
      rows = 2
      waitUntil { documents.size == 2 }
    }
  }

  /**
   * After a failed edit the last good document stays up, and so does the bridge it plays through:
   * its actions still reach their handlers until the next key replaces the session.
   */
  test("a failed edit keeps the bridge of the last good document") {
    playerTest {
      var broken by mutableStateOf(false)
      var clicks = 0
      val failures = mutableListOf<Throwable>()
      val documents = mutableListOf<RcDocument>()
      setContent {
        val fail = broken
        RcEmbeddedPlayer(
          display,
          Modifier.size(100.dp),
          onDocument = { documents += it },
          onFailure = { failures += it },
          key = fail,
        ) {
          check(!fail) { "bad edit" }
          val bridge = LocalRcHostBridge.current
          RemoteBox(
            RemoteModifier.fillMaxSize()
              .background(Color.Gray.rc)
              .clickable(bridge.action("tapped") { clicks++ }),
          )
        }
      }
      awaitDocuments(documents, 1)
      onRoot().performTouchInput { click(center) }
      waitUntil(timeoutMillis = 5_000) { clicks == 1 }

      broken = true
      waitUntil { failures.isNotEmpty() }
      settleOffThread()
      onRoot().performTouchInput { click(center) }
      waitUntil(timeoutMillis = 5_000) { clicks == 2 }
    }
  }

  /**
   * An edit whose render fails leaves the last good document up with the declarations it rendered
   * with: here the edit drops the action and adds an image that cannot be encoded.
   */
  test("a failed render keeps the declarations of the last good document") {
    playerTest {
      var edited by mutableStateOf(false)
      var clicks = 0
      val failures = mutableListOf<Throwable>()
      val documents = mutableListOf<RcDocument>()
      setContent {
        val edit = edited
        RcEmbeddedPlayer(
          display,
          Modifier.size(100.dp),
          encodePng = { error("no encoder") },
          onDocument = { documents += it },
          onFailure = { failures += it },
          key = edit,
        ) {
          val bridge = LocalRcHostBridge.current
          if (edit) {
            RemoteImage(
              RemoteImageBitmap(ImageBitmap(1, 1)),
              contentDescription = null,
              RemoteModifier.size(10.rdp),
            )
          } else {
            RemoteBox(
              RemoteModifier.fillMaxSize()
                .background(Color.Gray.rc)
                .clickable(bridge.action("tapped") { clicks++ }),
            )
          }
        }
      }
      awaitDocuments(documents, 1)
      onRoot().performTouchInput { click(center) }
      waitUntil(timeoutMillis = 5_000) { clicks == 1 }

      edited = true
      waitUntil { failures.isNotEmpty() }
      settleOffThread()
      onRoot().performTouchInput { click(center) }
      waitUntil(timeoutMillis = 5_000) { clicks == 2 }
    }
  }

  /** A render that fails reports the failure, not readiness. */
  test("a failed render is not reported as rendered") {
    playerTest {
      var rendered = 0
      val failures = mutableListOf<Throwable>()
      setContent {
        RcEmbeddedPlayer(
          display,
          Modifier.size(100.dp),
          encodePng = { error("no encoder") },
          onRendered = { rendered++ },
          onFailure = { failures += it },
        ) {
          RemoteImage(
            RemoteImageBitmap(ImageBitmap(1, 1)),
            contentDescription = null,
            RemoteModifier.size(10.rdp),
          )
        }
      }
      waitUntil { failures.isNotEmpty() }
      settleOffThread()
      assertEquals(0, rendered)
    }
  }

  /** An Error from the design (a `TODO()`, say) is the design's failure too, not the host's. */
  test("a design throwing an error is reported not rethrown") {
    playerTest {
      val failures = mutableListOf<Throwable>()
      setContent {
        RcEmbeddedPlayer(display, Modifier.size(100.dp), onFailure = { failures += it }) {
          TODO("unfinished design")
        }
      }
      waitUntil { failures.isNotEmpty() }
      assertTrue(failures.single() is NotImplementedError)
    }
  }

  /**
   * Content that captures a plain value read in the host, as an editor's does with its document.
   * The lambda keeps its identity across recompositions; [RcEmbeddedPlayer]'s `key` carries the
   * change.
   */
  test("content capturing a host value follows its key") {
    playerTest {
      var rows by mutableStateOf(1)
      val documents = mutableListOf<RcDocument>()
      setContent {
        val count = rows
        RcEmbeddedPlayer(
          display,
          Modifier.size(100.dp),
          onDocument = { documents += it },
          key = count,
        ) {
          RemoteColumn(RemoteModifier.fillMaxSize()) {
            repeat(count) { RemoteBox(RemoteModifier.fillMaxWidth().size(10.rdp)) }
          }
        }
      }
      awaitDocuments(documents, 1)

      rows = 2
      awaitDocuments(documents, 2)
    }
  }

  /**
   * The editor's path: content tagged with ids from a host-side registry, played, and its geometry
   * read back per key through the player's coordinates listener.
   */
  test("host keys map to laid out bounds") {
    playerTest {
      val ids = RcComponentIds<String>()
      val bounds = mutableMapOf<String, Rect>()
      val documents = mutableListOf<RcDocument>()
      setContent {
        CompositionLocalProvider(
          LocalRcComponentCoordinates provides
            RcComponentCoordinatesListener { id, coordinates ->
              ids.keyFor(id)?.let { bounds[it] = coordinates.boundsInRoot() }
            },
        ) {
          RcEmbeddedPlayer(display, Modifier.size(100.dp), onDocument = { documents += it }) {
            RemoteColumn(ids.component(RemoteModifier.fillMaxSize(), "column")) {
              RemoteBox(ids.component(RemoteModifier.fillMaxWidth().size(10.rdp), "first"))
              RemoteBox(ids.component(RemoteModifier.fillMaxWidth().size(20.rdp), "second"))
            }
          }
        }
      }
      awaitDocuments(documents, 1)
      waitUntil { bounds.keys.containsAll(listOf("column", "first", "second")) }

      assertEquals(Rect(0f, 0f, 100f, 100f), bounds.getValue("column"))
      assertEquals(10f, bounds.getValue("first").height)
      assertEquals(10f, bounds.getValue("second").top)
      assertEquals(20f, bounds.getValue("second").height)
    }
  }

  /**
   * A text's lines reach the listener with the box they are laid out in, inside the component's
   * padding, so a host can place its baselines in the root.
   */
  test("a text component reports its layout inside its padding") {
    playerTest {
      val ids = RcComponentIds<String>()
      val outer = mutableMapOf<String, Rect>()
      val baselines = mutableMapOf<String, Pair<Int, Float>>()
      val documents = mutableListOf<RcDocument>()
      setContent {
        CompositionLocalProvider(
          LocalRcComponentCoordinates provides
            object : RcComponentCoordinatesListener {
              override fun onPositioned(componentId: Int, coordinates: LayoutCoordinates) {
                ids.keyFor(componentId)?.let { outer[it] = coordinates.boundsInRoot() }
              }

              override fun onTextLaidOut(
                componentId: Int,
                content: LayoutCoordinates,
                layout: TextLayoutResult,
              ) {
                ids.keyFor(componentId)?.let {
                  baselines[it] =
                    layout.lineCount to content.localToRoot(Offset(0f, layout.firstBaseline)).y
                }
              }
            },
        ) {
          RcEmbeddedPlayer(display, Modifier.size(100.dp), onDocument = { documents += it }) {
            RemoteColumn(RemoteModifier.fillMaxSize()) {
              RemoteBox(RemoteModifier.fillMaxWidth().size(10.rdp))
              RemoteText("Hi".rs, ids.component(RemoteModifier.padding(top = 7f.rf), "label"))
            }
          }
        }
      }
      awaitDocuments(documents, 1)
      waitUntil { "label" in outer && "label" in baselines }

      val box = outer.getValue("label")
      val (lines, baseline) = baselines.getValue("label")
      assertEquals(1, lines)
      assertEquals(10f, box.top)
      // Below the padding, and inside the component's box.
      assertTrue(baseline > box.top + 7f && baseline < box.bottom, "baseline $baseline in $box")
    }
  }

  /**
   * A component's click reaches the listener as something the host can run, and running it does
   * what a tap does; the component leaving the composition takes it back.
   */
  test("a clickable component hands its click to the listener") {
    playerTest {
      val ids = RcComponentIds<String>()
      // Every click each key holds: the most recent is the one a host runs.
      val clickActions = mutableMapOf<String, MutableList<() -> Unit>>()
      var clicks = 0
      var shown by mutableStateOf(true)
      val documents = mutableListOf<RcDocument>()
      setContent {
        CompositionLocalProvider(
          LocalRcComponentCoordinates provides
            object : RcComponentCoordinatesListener {
              override fun onPositioned(componentId: Int, coordinates: LayoutCoordinates) {}

              override fun onClickActionAdded(componentId: Int, click: () -> Unit) {
                ids.keyFor(componentId)?.let {
                  clickActions.getOrPut(it) { mutableListOf() } += click
                }
              }

              override fun onClickActionRemoved(componentId: Int, click: () -> Unit) {
                ids.keyFor(componentId)?.let { clickActions[it]?.remove(click) }
              }
            },
        ) {
          val show = shown
          RcEmbeddedPlayer(
            display,
            Modifier.size(100.dp),
            onDocument = { documents += it },
            key = show,
          ) {
            val bridge = LocalRcHostBridge.current
            RemoteColumn(RemoteModifier.fillMaxSize()) {
              if (show) {
                RemoteBox(
                  ids.component(
                    RemoteModifier.size(20.rdp).clickable(bridge.action("tapped") { clicks++ }),
                    "button",
                  ),
                )
              }
              RemoteBox(ids.component(RemoteModifier.size(20.rdp), "plain"))
            }
          }
        }
      }
      awaitDocuments(documents, 1)
      waitUntil(timeoutMillis = 5_000) { clickActions["button"].orEmpty().isNotEmpty() }
      assertTrue(clickActions["plain"].isNullOrEmpty(), "a component with no click reported one")

      runOnUiThread { clickActions.getValue("button").last().invoke() }
      waitUntil(timeoutMillis = 5_000) { clicks == 1 }

      shown = false
      awaitDocuments(documents, 2)
      waitUntil(timeoutMillis = 5_000) { clickActions["button"].orEmpty().isEmpty() }
    }
  }

  /**
   * A FitBox composes every alternative to measure it and places only the one that fits; the others
   * cannot be tapped, so they hand the listener no click.
   */
  test("only the placed fit box alternative hands over its click") {
    playerTest {
      val ids = RcComponentIds<String>()
      val clickActions = mutableMapOf<String, MutableList<() -> Unit>>()
      val documents = mutableListOf<RcDocument>()
      setContent {
        CompositionLocalProvider(
          LocalRcComponentCoordinates provides
            object : RcComponentCoordinatesListener {
              override fun onPositioned(componentId: Int, coordinates: LayoutCoordinates) {}

              override fun onClickActionAdded(componentId: Int, click: () -> Unit) {
                ids.keyFor(componentId)?.let {
                  clickActions.getOrPut(it) { mutableListOf() } += click
                }
              }

              override fun onClickActionRemoved(componentId: Int, click: () -> Unit) {
                ids.keyFor(componentId)?.let { clickActions[it]?.remove(click) }
              }
            },
        ) {
          RcEmbeddedPlayer(display, Modifier.size(100.dp), onDocument = { documents += it }) {
            val bridge = LocalRcHostBridge.current
            RemoteFitBox(RemoteModifier.fillMaxSize()) {
              // Wider than the player: measured, never placed.
              RemoteBox(
                ids.component(
                  RemoteModifier.size(200.rdp).clickable(bridge.action("wide") {}),
                  "wide",
                ),
              )
              RemoteBox(
                ids.component(
                  RemoteModifier.size(20.rdp).clickable(bridge.action("narrow") {}),
                  "narrow",
                ),
              )
            }
          }
        }
      }
      awaitDocuments(documents, 1)
      waitUntil(timeoutMillis = 5_000) { clickActions["narrow"].orEmpty().isNotEmpty() }
      settleOffThread()
      assertTrue(
        clickActions["wide"].isNullOrEmpty(),
        "the alternative that did not fit has a click",
      )
    }
  }

  /**
   * A collapsible row drops the child that no longer fits on a later measure; that child stays
   * composed, so its click has to be taken back rather than left runnable.
   */
  test("a child a collapsible row drops takes its click back") {
    playerTest {
      val ids = RcComponentIds<String>()
      val clickActions = mutableMapOf<String, MutableList<() -> Unit>>()
      var width by mutableStateOf(100.dp)
      val documents = mutableListOf<RcDocument>()
      setContent {
        CompositionLocalProvider(
          LocalRcComponentCoordinates provides
            object : RcComponentCoordinatesListener {
              override fun onPositioned(componentId: Int, coordinates: LayoutCoordinates) {}

              override fun onClickActionAdded(componentId: Int, click: () -> Unit) {
                ids.keyFor(componentId)?.let {
                  clickActions.getOrPut(it) { mutableListOf() } += click
                }
              }

              override fun onClickActionRemoved(componentId: Int, click: () -> Unit) {
                ids.keyFor(componentId)?.let { clickActions[it]?.remove(click) }
              }
            },
        ) {
          RcEmbeddedPlayer(
            display,
            Modifier.size(width, 100.dp),
            onDocument = { documents += it },
          ) {
            val bridge = LocalRcHostBridge.current
            RemoteCollapsibleRow(RemoteModifier.fillMaxSize()) {
              RemoteBox(
                ids.component(
                  RemoteModifier.size(40.rdp).clickable(bridge.action("kept") {}),
                  "kept",
                ),
              )
              // The lower priority goes first.
              RemoteBox(
                ids.component(
                  RemoteModifier.size(40.rdp)
                    .collapsiblePriority(1f)
                    .clickable(bridge.action("dropped") {}),
                  "dropped",
                ),
              )
            }
          }
        }
      }
      awaitDocuments(documents, 1)
      waitUntil(timeoutMillis = 5_000) { clickActions["dropped"].orEmpty().isNotEmpty() }

      width = 60.dp
      waitUntil(timeoutMillis = 5_000) { clickActions["dropped"].orEmpty().isEmpty() }
      assertTrue(
        clickActions["kept"].orEmpty().isNotEmpty(),
        "the child that still fits lost its click",
      )
    }
  }

  /**
   * Text a collapsible row has dropped is still composed, and re-lays out when its string changes;
   * its last box is no longer placed, so the new layout is not reported against it.
   */
  test("dropped text does not report its layout") {
    playerTest {
      val ids = RcComponentIds<String>()
      val layouts = mutableMapOf<String, Int>()
      var width by mutableStateOf(100.dp)
      var label by mutableStateOf("One")
      val documents = mutableListOf<RcDocument>()
      setContent {
        CompositionLocalProvider(
          LocalRcComponentCoordinates provides
            object : RcComponentCoordinatesListener {
              override fun onPositioned(componentId: Int, coordinates: LayoutCoordinates) {}

              override fun onTextLaidOut(
                componentId: Int,
                content: LayoutCoordinates,
                layout: TextLayoutResult,
              ) {
                ids.keyFor(componentId)?.let { layouts[it] = (layouts[it] ?: 0) + 1 }
              }
            },
        ) {
          RcEmbeddedPlayer(
            display,
            Modifier.size(width, 100.dp),
            onDocument = { documents += it },
          ) {
            val bridge = LocalRcHostBridge.current
            RemoteCollapsibleRow(RemoteModifier.fillMaxSize()) {
              RemoteBox(RemoteModifier.size(40.rdp))
              // The lower priority goes first, and the text with it.
              RemoteBox(RemoteModifier.size(40.rdp).collapsiblePriority(1f)) {
                RemoteText(bridge.text("label") { label }, ids.component(RemoteModifier, "text"))
              }
            }
          }
        }
      }
      awaitDocuments(documents, 1)
      waitUntil { (layouts["text"] ?: 0) > 0 }

      // Both in one frame: the text re-lays out in the very pass that starts dropping it. The row
      // animates to its new width, and the text is visible, and reported, until it no longer fits.
      runOnUiThread {
        width = 60.dp
        label = "Two, longer"
      }
      Thread.sleep(500)
      waitForIdle()
      val settled = layouts.getValue("text")
      label = "Three"
      Thread.sleep(250)
      waitForIdle()
      assertEquals(settled, layouts.getValue("text"), "dropped text reported a new layout")
    }
  }

  /** A text whose string changes inside a box of fixed size is told again, with its new lines. */
  test("a re laid text in an unchanged box reports its new layout") {
    playerTest {
      val ids = RcComponentIds<String>()
      val lines = mutableMapOf<String, Int>()
      var label by mutableStateOf("One")
      val documents = mutableListOf<RcDocument>()
      setContent {
        CompositionLocalProvider(
          LocalRcComponentCoordinates provides
            object : RcComponentCoordinatesListener {
              override fun onPositioned(componentId: Int, coordinates: LayoutCoordinates) {}

              override fun onTextLaidOut(
                componentId: Int,
                content: LayoutCoordinates,
                layout: TextLayoutResult,
              ) {
                ids.keyFor(componentId)?.let { lines[it] = layout.lineCount }
              }
            },
        ) {
          RcEmbeddedPlayer(display, Modifier.size(100.dp), onDocument = { documents += it }) {
            val bridge = LocalRcHostBridge.current
            RemoteText(
              bridge.text("label") { label },
              ids.component(RemoteModifier.size(60.rdp), "text"),
            )
          }
        }
      }
      awaitDocuments(documents, 1)
      waitUntil { lines["text"] == 1 }

      label = "One two three four five six seven"
      waitUntil { (lines["text"] ?: 0) > 1 }
    }
  }
}

private val display = RemoteCreationDisplayInfo(100, 100, 160)

/** Remote content whose background colour the host owns, through whichever bridge is current. */
@Composable
@RemoteComposable
private fun Swatch(color: () -> Color) {
  val bridge = LocalRcHostBridge.current
  RemoteBox(RemoteModifier.fillMaxSize().background(bridge.color("swatch", color)))
}

private fun SkikoComposeUiTest.centre(): Color = onRoot().captureToImage().toPixelMap()[50, 50]

/**
 * The remote session composes and renders on its own dispatcher, which `waitForIdle` cannot see, so
 * a test waits for what the session reports instead.
 */
private fun SkikoComposeUiTest.awaitDocuments(documents: List<RcDocument>, count: Int) {
  waitUntil(timeoutMillis = 5_000) { documents.size >= count }
  waitForIdle()
  assertEquals(count, documents.size)
}

/** Real time for work the session might still owe, before asserting it did none. */
private fun SkikoComposeUiTest.settleOffThread() {
  Thread.sleep(250)
  waitForIdle()
}

private fun playerTest(block: SkikoComposeUiTest.() -> Unit) =
  runSkikoComposeUiTest(Size(100f, 100f), Density(1f), block = block)

/**
 * A 100 x 40 button that hides the red box filling the rest, under [labels], each a text of its own
 * declared before them: a new one renumbers the ids of both.
 */
@Composable
@RemoteComposable
private fun HideableBox(labels: List<String>) {
  RemoteColumn(RemoteModifier.fillMaxSize()) {
    labels.forEach { RemoteText(it.rs, RemoteModifier.size(1.rdp)) }
    val shown = remember { MutableRemoteInt(1) }
    RemoteBox(
      RemoteModifier.size(100.rdp, 40.rdp).clickable(valueChangeAction(shown, 0.ri)),
    )
    RemoteBox(RemoteModifier.size(100.rdp).background(Color.Red.rc).visibility(shown))
  }
}

private fun SkikoComposeUiTest.boxColor(): Color = onRoot().captureToImage().toPixelMap()[50, 90]

/** Hides the box with a tap, then makes each edit of [edits] and expects it still hidden. */
private fun hiddenBoxSurvives(vararg edits: List<String>) = playerTest {
  var labels by mutableStateOf(listOf("one"))
  val documents = mutableListOf<RcDocument>()
  setContent {
    RcEmbeddedPlayer(display, Modifier.size(100.dp), onDocument = { documents += it }) {
      HideableBox(labels)
    }
  }
  awaitDocuments(documents, 1)
  waitUntil(timeoutMillis = 5_000) { boxColor() == Color.Red }
  onRoot().performTouchInput { click(Offset(50f, 20f)) }
  waitUntil(timeoutMillis = 5_000) { boxColor() != Color.Red }

  edits.forEachIndexed { i, edit ->
    labels = edit
    awaitDocuments(documents, i + 2)
    settleOffThread()
    assertTrue(boxColor() != Color.Red, "the edit to $edit brought the hidden box back")
  }
}
