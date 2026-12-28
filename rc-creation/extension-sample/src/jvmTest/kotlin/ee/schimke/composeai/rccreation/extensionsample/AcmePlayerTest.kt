@file:OptIn(ExperimentalTestApi::class, ExperimentalRcPlayerApi::class)

package ee.schimke.composeai.rccreation.extensionsample

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asSkiaBitmap
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.SkikoComposeUiTest
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.click
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.bridge.rcDocumentHost
import ee.schimke.composeai.rccreation.compose.capture.captureCommonRemoteDocument
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteComposable
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.clickable
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxSize as remoteFillMaxSize
import ee.schimke.composeai.rccreation.compose.state.MutableRemoteFloat
import ee.schimke.composeai.rccreation.compose.state.RemoteString
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rcplayer.compose.ExperimentalRcPlayerApi
import ee.schimke.composeai.rcplayer.compose.LocalRcEmbeddedDocuments
import ee.schimke.composeai.rcplayer.compose.RcComposeExecutionLimits
import ee.schimke.composeai.rcplayer.compose.RcComposePlayer
import ee.schimke.composeai.rcplayer.compose.RcEmbeddedDocuments
import ee.schimke.composeai.rcplayer.compose.RcExtensionSession
import ee.schimke.composeai.rcplayer.compose.RcLiveDocument
import ee.schimke.composeai.rcplayer.compose.RcPlayerExtension
import ee.schimke.composeai.rcplayer.compose.RcPlayerExtensions
import ee.schimke.composeai.rcplayer.compose.RcStreamPlayer
import ee.schimke.composeai.rcplayer.editstream.RcStreamOptions
import ee.schimke.composeai.rcplayer.embedded.RcEmbeddedPlayer
import ee.schimke.composeai.rcplayer.protocol.RcBinaryData
import ee.schimke.composeai.rcplayer.protocol.RcDocLayout
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcExtendedOpcode
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeaderValue
import ee.schimke.composeai.rcplayer.protocol.RcIdRemapper
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperationCodec
import ee.schimke.composeai.rcplayer.protocol.RcOperationSpec
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcWireExtensions
import ee.schimke.composeai.rcplayer.protocol.RcWireReader
import ee.schimke.composeai.rcplayer.protocol.RcWireWriter
import ee.schimke.composeai.rcplayer.runtime.RcDocumentRewriter
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import ee.schimke.composeai.rcplayer.runtime.RcRewrittenDocument
import java.io.File
import kotlin.math.abs
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancel
import kotlinx.coroutines.runBlocking
import org.jetbrains.skia.EncodedImageFormat
import org.jetbrains.skia.Image

/** The rating card in the player, whole, streamed and composed in place. */
val AcmePlayerTest by testSuite {
  test("the player works out the vendor's values and draws its block and drawing") {
    playing({ Card() }) {
      val texts = listOf("AL", "GH") + SPEAKERS
      assertEquals(texts.associateWith { 1 }, texts.associateWith { count(it) })
      assertStar(filled = 0.25f)
      evidence("extension")
    }
  }

  test("a tap runs the vendor's action, whose value the drawing reads") {
    playing({ Card() }) {
      for (filled in listOf(0.5f, 0.75f, 1f, 0f, 0.25f, 0.5f)) {
        tapStar()
        assertStar(filled)
      }
      evidence("tapped")
    }
  }

  test("a player without the extension leaves out the vendor's parts alone") {
    playing({ Card(RcPlayerExtensions()) }) {
      assertEquals(0, count("AL"), "initials nobody works out")
      assertEquals(0, starWidth())
      evidence("none")
    }
  }

  test("a document embedded in another plays with the extensions the player was given") {
    val card = runBlocking { ratingCard(SPEAKERS) }
    val end = RcNoArg(RcOpcodes.CONTAINER_END)
    val outer =
      RcDocument(
        RcHeader(RcVersion(1, 1, 0), legacyWidth = 280, legacyHeight = 220),
        listOf(
          RcBinaryData(id = 50, type = RcBinaryData.TYPE_RC_DOC, flags = 0, data = card),
          RcRootLayout(componentId = 1),
          RcLayoutContent(componentId = 2),
          RcDocLayout(componentId = 3, animationId = -1, urlId = 50),
          end,
          end,
          end,
        ),
      )
    playing({
      CompositionLocalProvider(LocalRcEmbeddedDocuments provides RcEmbeddedDocuments()) {
        RcComposePlayer(outer, ACME, Modifier.fillMaxSize())
      }
    }) {
      assertEquals(1, count("AL"))
      assertStar(filled = 0.25f)
    }
  }

  test("a streamed list gains a row, and keeps the rating the user gave") {
    var speakers by mutableStateOf(SPEAKERS)
    val scope = CoroutineScope(Dispatchers.Default)
    val host =
      scope.rcDocumentHost(
        DISPLAY,
        options = RcStreamOptions(extensions = AcmeExtension.wire),
        profile = PROFILE,
      ) {
        RatingCard(speakers)
      }
    val downstream = host.connect(oneWay = true)
    playing({
      RcStreamPlayer(downstream, {}, ACME, Modifier.fillMaxSize())
    }) {
      waitUntil(timeoutMillis = 10_000) { count("GH") == 1 }
      tapStar()
      assertStar(0.5f)
      speakers = SPEAKERS + "Mary Jackson"
      waitUntil(timeoutMillis = 10_000) { count("MJ") == 1 }
      assertStar(0.5f)
    }
    scope.cancel()
  }

  test("the embedded player plays content that writes the vendor's operations") {
    var speakers by mutableStateOf(SPEAKERS)
    var failure: Throwable? = null
    playing({
      RcEmbeddedPlayer(
        DISPLAY,
        ACME,
        Modifier.fillMaxSize(),
        onFailure = { failure = it },
        key = speakers,
      ) {
        RatingCard(speakers)
      }
    }) {
      waitUntil(timeoutMillis = 10_000) { failure != null || count("GH") == 1 }
      assertEquals(null, failure)
      tapStar()
      assertStar(0.5f)
      speakers = listOf("Mary Jackson")
      waitUntil(timeoutMillis = 10_000) { failure != null || count("MJ") == 1 }
      assertEquals(null, failure)
      assertEquals(0, count("GH"))
      assertStar(0.5f)
    }
  }

  test("a state made in a row is that row's, and one made outside is every row's") {
    playing({
      Played {
        val all = remember { MutableRemoteFloat(0f) }
        EachText(listOf("Ada".rs, "Grace".rs)) { name ->
          val own = remember { MutableRemoteFloat(0f) }
          Count(name + " own ", own)
          Count(name + " all ", all)
        }
      }
    }) {
      tap("Ada own 0")
      tap("Ada all 0")
      assertEquals(listOf("Ada own 1", "Ada all 1", "Grace own 0", "Grace all 1"), texts())
    }
  }

  test("a state made in an outer row is one for that row's inner rows, which first read it") {
    playing({
      Played {
        EachText(listOf("Ada".rs, "Grace".rs)) { name ->
          val outer = remember { MutableRemoteFloat(0f) }
          EachText(listOf("x".rs, "y".rs)) { inner ->
            Count(name + inner + " ", outer)
          }
        }
      }
    }) {
      tap("Adax 0")
      assertEquals(listOf("Adax 1", "Aday 1", "Gracex 0", "Gracey 0"), texts())
    }
  }

  test("a row's state can start from one that is every row's, which stays theirs") {
    playing({
      Played {
        val all = remember { MutableRemoteFloat(3f) }
        EachText(listOf("Ada".rs, "Grace".rs)) { name ->
          val own = remember { MutableRemoteFloat(all + 1f) }
          Count(name + " own ", own)
          Count(name + " all ", all)
        }
      }
    }) {
      tap("Ada all 3")
      assertEquals("Grace all 4", texts().last())
    }
  }

  for (live in listOf(false, true)) {
    val player = if (live) "a live document" else "a document"
    test("an extension rewrites $player by what the host holds, and what stays keeps its state") {
      val shown = mutableStateOf(listOf(0, 1))
      val bytes = capture {
        RemoteColumn(RemoteModifier.remoteFillMaxSize()) {
          val taps = remember { MutableRemoteFloat(0f) }
          Count("Taps ".rs, taps)
          EachText(SPEAKERS.map { it.rs }) { speaker -> RemoteText(rememberInitials(speaker)) }
        }
      }
      playing({
        val extensions = remember { RcPlayerExtensions(Rewriting { it.picked(shown.value) }) }
        if (live) {
          val document = remember { RcLiveDocument(bytes, AcmeExtension.wire) }
          RcComposePlayer(document, extensions, Modifier.fillMaxSize())
        } else {
          RcComposePlayer(bytes, extensions, Modifier.fillMaxSize())
        }
      }) {
        tap("Taps 0")
        assertEquals(listOf("Taps 1", "AL", "GH"), texts())
        shown.value = listOf(1)
        waitForIdle()
        assertEquals(listOf("Taps 1", "GH"), texts())
        shown.value = emptyList()
        waitForIdle()
        assertEquals(listOf("Taps 1"), texts())
      }
    }
  }

  for ((name, continues) in listOf("continues" to true, "starts afresh" to false)) {
    test("a rewriter that gives every id another one says that its document $name") {
      val shift = mutableStateOf(0)
      val bytes = capture {
        RemoteColumn(RemoteModifier.remoteFillMaxSize()) {
          val taps = remember { MutableRemoteFloat(0f) }
          Count("Taps ".rs, taps)
          EachText(SPEAKERS.map { it.rs }) { speaker -> RemoteText(rememberInitials(speaker)) }
        }
      }
      playing({
        val extensions = remember {
          var last = 0
          RcPlayerExtensions(
            Rewriting { document ->
              val moved = (42..200).associate { it + last to it + shift.value }
              last = shift.value
              RcRewrittenDocument(document.shifted(shift.value), moved.takeIf { continues })
            },
          )
        }
        RcComposePlayer(bytes, extensions, Modifier.fillMaxSize())
      }) {
        tap("Taps 0")
        assertEquals(listOf("Taps 1", "AL", "GH"), texts())
        shift.value = 500
        waitForIdle()
        assertEquals(listOf(if (continues) "Taps 1" else "Taps 0", "AL", "GH"), texts())
      }
    }
  }

  test("an extension rewrites what the one before it made, and state outlives a change to either") {
    val shown = mutableStateOf(listOf(0, 1))
    val shift = mutableStateOf(0)
    val written =
      RcDocumentCodec.decode(
        capture {
          RemoteColumn(RemoteModifier.remoteFillMaxSize()) {
            Count("Taps ".rs, remember { MutableRemoteFloat(0f) })
            EachText(SPEAKERS.map { it.rs }) { speaker -> RemoteText(rememberInitials(speaker)) }
          }
        },
        AcmeExtension.wire,
      )
    val wire = RcWireExtensions(AcmeExtension, ShiftExtension.wire)
    val bytes =
      RcDocumentCodec.encode(RcDocument(written.header, listOf(Shift) + written.operations), wire)
    playing({
      val extensions = remember {
        var last = 0
        RcPlayerExtensions(
          Rewriting { it.picked(shown.value) },
          object : RcPlayerExtension by ShiftExtension {
            override fun createRewriter(extensions: RcWireExtensions) =
              RcDocumentRewriter { document, _ ->
                val moved = (42..200).associate { it + last to it + shift.value }
                last = shift.value
                RcRewrittenDocument(document.shifted(shift.value, extensions), moved)
              }
          },
        )
      }
      RcComposePlayer(bytes, extensions, Modifier.fillMaxSize())
    }) {
      tap("Taps 0")
      shown.value = listOf(1)
      waitForIdle()
      assertEquals(listOf("Taps 1", "GH"), texts())
      shift.value = 500
      waitForIdle()
      assertEquals(listOf("Taps 1", "GH"), texts())
      tap("Taps 1")
      runOnIdle {
        shown.value = listOf(0)
        shift.value = 900
      }
      waitForIdle()
      assertEquals(listOf("Taps 2", "AL"), texts())
    }
  }

  test("an id a rewriter doesn't say has moved stays, and what it names keeps its state") {
    val moved = mutableStateOf(false)
    val bytes = capture {
      RemoteColumn(RemoteModifier.remoteFillMaxSize()) {
        Count("a ".rs, remember { MutableRemoteFloat(0f) })
        Count("b ".rs, remember { MutableRemoteFloat(0f) })
        EachText(SPEAKERS.map { it.rs }) { speaker -> RemoteText(rememberInitials(speaker)) }
      }
    }
    playing({
      val extensions = remember {
        RcPlayerExtensions(
          Rewriting { document ->
            val first = document.operations.firstNotNullOf { (it as? RcFloatExpression)?.id }
            val to = if (moved.value) 500 else first
            RcRewrittenDocument(
              document.renumbered { if (it == first) to else it },
              mapOf(first to to),
            )
          },
        )
      }
      RcComposePlayer(bytes, extensions, Modifier.fillMaxSize())
    }) {
      tap("a 0")
      tap("b 0")
      moved.value = true
      waitForIdle()
      assertEquals(listOf("a 1", "b 1", "AL", "GH"), texts())
    }
  }

  for ((name, swapped) in listOf("starts it again" to false, "swaps two ids" to true)) {
    test("a rewriter that returns the same document but $name is heard") {
      val changed = mutableStateOf(false)
      val bytes = capture {
        RemoteColumn(RemoteModifier.remoteFillMaxSize()) {
          Count("a ".rs, remember { MutableRemoteFloat(0f) })
          Count("b ".rs, remember { MutableRemoteFloat(0f) })
          EachText(listOf("Ada".rs)) { RemoteText(it) }
        }
      }
      playing({
        val extensions = remember {
          var last = false
          RcPlayerExtensions(
            Rewriting { document ->
              val (a, b) = document.operations.filterIsInstance<RcFloatExpression>().map { it.id }
              val now = changed.value
              val moved = if (now == last) emptyMap() else mapOf(a to b, b to a).takeIf { swapped }
              last = now
              RcRewrittenDocument(document, moved)
            },
          )
        }
        RcComposePlayer(bytes, extensions, Modifier.fillMaxSize())
      }) {
        tap("a 0")
        changed.value = true
        waitForIdle()
        assertEquals(
          if (swapped) listOf("a 0", "b 1", "Ada") else listOf("a 0", "b 0", "Ada"),
          texts(),
        )
      }
    }
  }

  test("a rewriter is given another document when the one before it moved ids in the same one") {
    val swapped = mutableStateOf(false)
    val asked = mutableListOf<Pair<RcDocument, Int?>>()
    val written =
      RcDocumentCodec.decode(
        capture {
          Count("a ".rs, remember { MutableRemoteFloat(0f) })
          EachText(listOf("Ada".rs)) { RemoteText(it) }
        },
        AcmeExtension.wire,
      )
    val wire = RcWireExtensions(AcmeExtension, ShiftExtension.wire)
    val bytes =
      RcDocumentCodec.encode(RcDocument(written.header, listOf(Shift) + written.operations), wire)
    val id = written.operations.firstNotNullOf { (it as? RcFloatExpression)?.id }
    playing({
      val extensions = remember {
        var last = false
        RcPlayerExtensions(
          Rewriting { document ->
            val moved = if (swapped.value == last) emptyMap() else mapOf(id to 500, 500 to id)
            last = swapped.value
            RcRewrittenDocument(document, moved)
          },
          object : RcPlayerExtension by ShiftExtension {
            override fun createRewriter(extensions: RcWireExtensions) =
              RcDocumentRewriter { document, moved ->
                asked += document to moved?.invoke(id)
                RcRewrittenDocument(document, moved?.let { mapOf(id to it(id)) })
              }
          },
        )
      }
      RcComposePlayer(bytes, extensions, Modifier.fillMaxSize())
    }) {
      swapped.value = true
      waitForIdle()
      val (before, after) = asked.zipWithNext().single { (_, next) -> next.second == 500 }
      assertTrue(before.first !== after.first, "the same document, though an id moved in it")
    }
  }

  test("a rewriter is told of each document played, one without its operations too") {
    val played = mutableListOf<Int>()
    val with = capture {
      RemoteColumn { EachText(SPEAKERS.map { it.rs }) { RemoteText(it) } }
    }
    val without = capture { RemoteColumn { RemoteText("Nobody".rs) } }
    val document = RcLiveDocument(with, AcmeExtension.wire)
    val composed = mutableStateOf(0)
    playing({
      composed.value
      val extensions = remember {
        RcPlayerExtensions(
          object : RcPlayerExtension by AcmePlayerExtension {
            override fun createRewriter(extensions: RcWireExtensions) =
              object : RcDocumentRewriter {
                override fun rewrite(document: RcDocument, moved: ((Int) -> Int)?) = null

                override fun played(document: RcDocument) {
                  played += document.operations.count { it is RcEachText }
                }
              }
          },
        )
      }
      RcComposePlayer(document, extensions, Modifier.fillMaxSize())
    }) {
      composed.value = 1
      waitForIdle()
      assertEquals(listOf(1), played)
      runOnIdle { document.replace(without) }
      waitForIdle()
      runOnIdle { document.replace(with) }
      waitForIdle()
      assertEquals(listOf(1, 0, 1), played)
    }
  }

  test("a player with execution limits plays what an extension rewrites") {
    val bytes = capture {
      RemoteColumn(RemoteModifier.remoteFillMaxSize()) {
        EachText(SPEAKERS.map { it.rs }) { speaker -> RemoteText(rememberInitials(speaker)) }
      }
    }
    playing({
      val extensions = remember { RcPlayerExtensions(Rewriting { it.picked(listOf(1)) }) }
      RcComposePlayer(
        bytes,
        extensions,
        Modifier.fillMaxSize(),
        executionLimits = RcComposeExecutionLimits(),
      )
    }) {
      assertEquals(listOf("GH"), texts())
    }
  }

  test("a rewriter can change the document's header alone") {
    val width = mutableStateOf(100)
    val played = mutableListOf<Int>()
    playing({
      val bytes = remember { runBlocking { ratingCard(SPEAKERS) } }
      val extensions = remember {
        RcPlayerExtensions(
          object : RcPlayerExtension by AcmePlayerExtension {
            override fun createSession(document: RcDocument, state: RcPlayerState) =
              AcmePlayerExtension.createSession(document, state).also {
                played += document.header.width
              }

            override fun createRewriter(extensions: RcWireExtensions) =
              RcDocumentRewriter { document, _ ->
                RcRewrittenDocument(document.wide(width.value), emptyMap())
              }
          },
        )
      }
      RcComposePlayer(bytes, extensions, Modifier.fillMaxSize())
    }) {
      width.value = 200
      waitForIdle()
      assertEquals(listOf(100, 200), played)
    }
  }
}

/**
 * An extension whose one operation does nothing but have its rewriter asked. It leaves its codec to
 * the extension.
 */
private object ShiftExtension : RcPlayerExtension {
  override val wire =
    object : RcWireExtension {
      override val id = "com.example.shift"
      override val codecs = listOf(ShiftCodec)
    }

  override fun createSession(document: RcDocument, state: RcPlayerState) =
    object : RcExtensionSession {}
}

private data object Shift : RcExtensionOperation {
  override val extensionId = "com.example.shift"
  override val opcode
    get() = ShiftCodec.spec.opcode
}

private object ShiftCodec : RcOperationCodec<Shift> {
  override val spec = RcOperationSpec(RcExtendedOpcode.of(0x5A5B, 1), "Shift")

  override fun decode(input: RcWireReader) = Shift

  override fun encode(output: RcWireWriter, value: Shift) = Unit
}

private val ACME = RcPlayerExtensions(AcmePlayerExtension)

/** Rewrites each document it plays with [rewrite]. */
private class Rewriting(private val rewrite: (RcDocument) -> RcRewrittenDocument?) :
  RcPlayerExtension by AcmePlayerExtension {
  override fun createRewriter(extensions: RcWireExtensions) = RcDocumentRewriter { document, _ ->
    rewrite(document)
  }
}

/** This document with only the [rows] of each list. */
private fun RcDocument.picked(rows: List<Int>) =
  RcRewrittenDocument(
    RcDocument(
      header,
      operations.map { if (it is RcEachText) it.copy(textIds = rows.map(it.textIds::get)) else it },
    ),
    emptyMap(),
  )

/** This document with every id it declares [by] higher. */
private fun RcDocument.shifted(by: Int, wire: RcWireExtensions = AcmeExtension.wire): RcDocument =
  renumbered(wire) { it + by }

private fun RcDocument.wide(width: Int) =
  RcDocument(
    header.copy(
      properties =
        header.properties.map {
          if (it.key == RcHeader.DOC_WIDTH) it.copy(value = RcHeaderValue.IntValue(width)) else it
        },
    ),
    operations,
  )

/** This document with each id it declares given another. */
private fun RcDocument.renumbered(
  wire: RcWireExtensions = AcmeExtension.wire,
  id: (Int) -> Int,
): RcDocument {
  val output = RcWireWriter()
  operations.forEach { RcDocumentCodec.encodeOperation(output, it, wire) }
  val remapper = RcIdRemapper.allocating(allocate = id)
  fun decoded() =
    RcDocumentCodec.decodeOperations(
      output.toByteArray(),
      extensions = wire,
      idRemapper = remapper,
    )
  // Once to learn what is declared: an operation may read an id ahead of that.
  decoded()
  return RcDocument(header, decoded())
}

/** A text of [label] and [count], which a tap adds one to. */
@Composable
@RemoteComposable
private fun Count(label: RemoteString, count: MutableRemoteFloat) {
  RemoteText(
    label + count.toRemoteInt().toRemoteString(),
    RemoteModifier.clickable(cycle(count, step = 1f, last = 9f)),
  )
}

/** Plays a column of [content]. */
@Composable
private fun Played(content: @Composable @RemoteComposable () -> Unit) {
  val bytes = remember {
    capture { RemoteColumn(RemoteModifier.remoteFillMaxSize()) { content() } }
  }
  RcComposePlayer(bytes, ACME, Modifier.fillMaxSize())
}

private fun capture(content: @Composable @RemoteComposable () -> Unit): ByteArray = runBlocking {
  captureCommonRemoteDocument(DISPLAY, profile = PROFILE, content = content)
}

@Composable
private fun Card(extensions: RcPlayerExtensions = ACME) {
  val bytes = remember { runBlocking { ratingCard(SPEAKERS) } }
  RcComposePlayer(bytes, extensions, Modifier.fillMaxSize())
}

private fun playing(content: @Composable () -> Unit, block: SkikoComposeUiTest.() -> Unit) =
  runSkikoComposeUiTest(Size(280f, 220f), Density(1f)) {
    setContent(content)
    waitForIdle()
    block()
  }

private fun SkikoComposeUiTest.count(text: String): Int =
  onAllNodes(hasText(text)).fetchSemanticsNodes().size

private fun SkikoComposeUiTest.tap(text: String) {
  onNode(hasText(text)).performTouchInput { click() }
  waitForIdle()
}

/** The texts shown, in document order. */
private fun SkikoComposeUiTest.texts(): List<String> =
  onAllNodes(SemanticsMatcher.keyIsDefined(SemanticsProperties.Text), useUnmergedTree = true)
    .fetchSemanticsNodes()
    .map { node -> node.config[SemanticsProperties.Text].joinToString("") }

private fun SkikoComposeUiTest.image(): ImageBitmap {
  waitForIdle()
  return onRoot().captureToImage()
}

/** The pixels of the star's own colour, by column: none where it isn't drawn. */
private fun ImageBitmap.starColumns(): Map<Int, Int> {
  val pixels = toPixelMap()
  return buildMap {
    for (x in 0 until width) {
      val lit = (0 until height).count { y -> pixels[x, y].isStar() }
      if (lit > 0) put(x, lit)
    }
  }
}

private fun Color.isStar() =
  abs(red - 1f) < 0.05f && abs(green - 0.79f) < 0.05f && abs(blue - 0.3f) < 0.06f

private fun SkikoComposeUiTest.starWidth(): Int = image().starColumns().size

private fun SkikoComposeUiTest.tapStar() {
  val image = image()
  val pixels = image.toPixelMap()
  val columns = image.starColumns().keys
  val rows = (0 until image.height).filter { y -> columns.any { x -> pixels[x, y].isStar() } }
  val center = Offset(columns.average().toFloat(), rows.average().toFloat())
  onRoot().performTouchInput { click(center) }
}

/** The star's outline is always there; what is filled, by row through its middle, is [filled]. */
private fun SkikoComposeUiTest.assertStar(filled: Float) {
  val image = image()
  val pixels = image.toPixelMap()
  val columns = image.starColumns().keys
  assertTrue(columns.size in 60..72, "the star is ${columns.size} wide")
  val left = columns.min()
  // Inside the outline, a column is filled when the pixel at its middle is the star's colour.
  val rows = (0 until image.height).filter { y -> columns.any { x -> pixels[x, y].isStar() } }
  val middle = (rows.first() + rows.last()) / 2
  fun isFilled(fraction: Float) = pixels[left + (columns.size * fraction).toInt(), middle].isStar()
  val shown = listOf(0.32f, 0.6f, 0.68f).map(::isFilled)
  assertEquals(listOf(filled > 0.32f, filled > 0.6f, filled > 0.68f), shown, "filled $filled")
}

/** Writes what is drawn to `<RC_EXTENSION_EVIDENCE_DIR>/<name>.png`, when that is set. */
private fun SkikoComposeUiTest.evidence(name: String) {
  val directory = System.getenv("RC_EXTENSION_EVIDENCE_DIR")?.let(::File) ?: return
  directory.mkdirs()
  val png = Image.makeFromBitmap(image().asSkiaBitmap()).encodeToData(EncodedImageFormat.PNG)!!
  File(directory, "$name.png").writeBytes(png.bytes)
}
