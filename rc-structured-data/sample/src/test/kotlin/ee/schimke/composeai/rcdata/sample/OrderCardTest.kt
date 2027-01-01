@file:OptIn(
  ExperimentalTestApi::class,
  ExperimentalComposeUiApi::class,
  ExperimentalRcCreationApi::class,
)

package ee.schimke.composeai.rcdata.sample

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asSkiaBitmap
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.click
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.bridge.ExperimentalRcCreationApi
import ee.schimke.composeai.rccreation.bridge.rcDocumentHost
import ee.schimke.composeai.rccreation.compose.action.combinedAction
import ee.schimke.composeai.rccreation.compose.action.valueChangeAction
import ee.schimke.composeai.rccreation.compose.capture.captureCommonRemoteDocument
import ee.schimke.composeai.rccreation.compose.layout.RemoteBox
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteComposable
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.background
import ee.schimke.composeai.rccreation.compose.modifier.clickable
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxSize
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxWidth
import ee.schimke.composeai.rccreation.compose.modifier.height
import ee.schimke.composeai.rccreation.compose.state.MutableRemoteBoolean
import ee.schimke.composeai.rccreation.compose.state.MutableRemoteFloat
import ee.schimke.composeai.rccreation.compose.state.rc
import ee.schimke.composeai.rccreation.compose.state.rdp
import ee.schimke.composeai.rccreation.compose.state.ri
import ee.schimke.composeai.rccreation.compose.state.rs
import ee.schimke.composeai.rcdata.RcDataEvent
import ee.schimke.composeai.rcdata.RcDataForEach
import ee.schimke.composeai.rcdata.RcDataScalar
import ee.schimke.composeai.rcdata.RcStructuredData
import ee.schimke.composeai.rcdata.compose.RcDataDocument
import ee.schimke.composeai.rcdata.compose.RcDataExtension
import ee.schimke.composeai.rcdata.compose.RcDataPlayer
import ee.schimke.composeai.rcdata.compose.RcDataSources
import ee.schimke.composeai.rcdata.creation.RcDataNames
import ee.schimke.composeai.rcdata.creation.RemoteForEach
import ee.schimke.composeai.rcdata.creation.get
import ee.schimke.composeai.rcdata.creation.keyedBy
import ee.schimke.composeai.rcdata.creation.rememberDataSource
import ee.schimke.composeai.rcdata.creation.value
import ee.schimke.composeai.rcdata.creation.valueChangeAction
import ee.schimke.composeai.rcplayer.compose.RcComposePlayer
import ee.schimke.composeai.rcplayer.compose.RcExtensionSession
import ee.schimke.composeai.rcplayer.compose.RcLiveDocument
import ee.schimke.composeai.rcplayer.compose.RcPlayerExtension
import ee.schimke.composeai.rcplayer.compose.RcPlayerExtensions
import ee.schimke.composeai.rcplayer.compose.RcStreamPlayer
import ee.schimke.composeai.rcplayer.editstream.RcChangeset
import ee.schimke.composeai.rcplayer.editstream.RcStreamOptions
import ee.schimke.composeai.rcplayer.editstream.RcWireIndex
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcExtendedOpcode
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcOperationCodec
import ee.schimke.composeai.rcplayer.protocol.RcOperationSpec
import ee.schimke.composeai.rcplayer.protocol.RcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcWireExtensions
import ee.schimke.composeai.rcplayer.protocol.RcWireReader
import ee.schimke.composeai.rcplayer.protocol.RcWireWriter
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import java.io.File
import kotlin.reflect.KProperty1
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertNotEquals
import kotlin.test.assertTrue
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancel
import org.jetbrains.skia.EncodedImageFormat
import org.jetbrains.skia.Image

private val apple = Item("a", "Apples", quantity = 2, price = 1.5)
private val bread = Item("b", "Bread", quantity = 1, price = 2.25)
private val cheese = Item("c", "Cheese", quantity = 3, price = 4.0, packed = true)
private val order = Order("1", Customer("Ada Lovelace"), listOf(apple, bread), note = "Ring twice")

// Each item's click targets, in the order the card declares them.
private const val PACK = 0
private const val ADD_ONE = 1
private const val OPEN = 2
private const val ITEM_TARGETS = 3

val OrderCardTest by testSuite {
  for (format in OrderFormats) {
    testSuite(format.format.id) {
      test("the card follows the host's order") {
        val bytes = orderCardDocument(format)
        System.getProperty("rc.structured.data.renders")?.let {
          File(it).mkdirs()
          File(it, "${format.format.id}.rc").writeBytes(bytes)
        }
        val card = RcDataDocument(bytes)
        play(card) {
          assertEquals(listOf("0 items"), texts())
          card.update("order", format.encode(order))
          shows("${format.format.id}-1-order")
          assertEquals(
            listOf("Ada Lovelace", "2 items", "2 ×", "Apples", "3.0", "1 ×", "Bread", "2.25"),
            texts(),
          )

          card.update(
            "order",
            format.encode(order.copy(items = listOf(cheese, apple.copy(title = "Pears"), bread))),
          )
          shows("${format.format.id}-2-update")
          assertEquals(
            listOf("Ada Lovelace", "3 items") +
              listOf("3 ×", "Cheese", "12.0", "2 ×", "Pears", "3.0", "1 ×", "Bread", "2.25"),
            texts(),
          )
        }
      }

      test("a tap writes back into the order") {
        val card = RcDataDocument(orderCardDocument(format), mapOf("order" to format.encode(order)))
        val events =
          play(card) {
            tap(item = 1, PACK)
            tap(item = 0, ADD_ONE)
            tap(item = 0, ADD_ONE)
            shows("${format.format.id}-3-write-back")
          }
        assertEquals(
          listOf(
            RcDataScalar.Boolean(true),
            RcDataScalar.Integer(3),
            RcDataScalar.Integer(4),
          ),
          events.map { (it as RcDataEvent.Write).value },
        )
        // The host has a whole order again, the note the card never read included.
        val expected =
          order.copy(items = listOf(apple.copy(quantity = 4), bread.copy(packed = true)))
        assertContentEquals(format.encode(expected), card.data("order")!!.encode())
      }

      test("a tap hands one item to the host") {
        val card = RcDataDocument(orderCardDocument(format), mapOf("order" to format.encode(order)))
        val event = play(card) { tap(item = 1, OPEN) }.single() as RcDataEvent.Action
        assertEquals("open", event.name)
        assertEquals(bread, format.decodeItem(event.data!!.encode()))
      }
    }
  }

  test("a loop inside another can be over a list of its own") {
    val bytes = capture {
      val order = rememberDataSource<Order>("order", OrderFormats[0].format, MoshiNames)
      RemoteColumn(RemoteModifier.fillMaxSize()) {
        RemoteForEach(order[Order::items], key = Item::sku) { outer ->
          RemoteColumn {
            RemoteForEach(order[Order::items], key = Item::sku) { inner ->
              RemoteColumn {
                RemoteText(outer[Item::title].value)
                RemoteText(inner[Item::title].value)
                RemoteText(outer[Item::title].value + inner[Item::title].value)
              }
            }
          }
        }
      }
    }
    val card = RcDataDocument(bytes, mapOf("order" to OrderFormats[0].encode(order)))
    play(card) {
      assertEquals(
        listOf("Apples", "Apples", "ApplesApples", "Apples", "Bread", "ApplesBread") +
          listOf("Bread", "Apples", "BreadApples", "Bread", "Bread", "BreadBread"),
        texts(),
      )
    }
  }

  test("new data leaves what the document itself holds as it was") {
    val bytes = capture {
      val order = rememberDataSource<Order>("order", OrderFormats[0].format, MoshiNames)
      val open = remember { MutableRemoteBoolean(false) }
      RemoteColumn(RemoteModifier.fillMaxSize()) {
        RemoteBox(
          RemoteModifier.fillMaxWidth()
            .height(100.rdp)
            .background(open.select(Color.Red.rc, Color.Blue.rc))
            .clickable(valueChangeAction(open, !open)),
        )
        RemoteForEach(order[Order::items], key = Item::sku) { item ->
          RemoteText(item[Item::title].value)
        }
      }
    }
    val card = RcDataDocument(bytes, mapOf("order" to OrderFormats[0].encode(order)))
    play(card) {
      assertEquals(Color.Blue, boxColor())
      onNode(hasClickAction()).performTouchInput { click() }
      waitForIdle()
      assertEquals(Color.Red, boxColor())
      card.update("order", OrderFormats[0].encode(order.copy(items = listOf(cheese, bread))))
      waitForIdle()
      assertEquals(listOf("Cheese", "Bread"), texts())
      assertEquals(Color.Red, boxColor())
    }
  }

  for (own in listOf(true, false)) {
    test(if (own) "each item has a state made in it" else "a state made outside is shared") {
      val bytes = capture {
        val order =
          rememberDataSource<Order>("order", OrderFormats[0].format, MoshiNames.keyedBy(Item::sku))
        RemoteColumn(RemoteModifier.fillMaxSize()) {
          val shared = remember { MutableRemoteBoolean(false) }
          RemoteForEach(order[Order::items]) {
            val open = if (own) remember { MutableRemoteBoolean(false) } else shared
            RemoteBox(
              RemoteModifier.fillMaxWidth()
                .height(80.rdp)
                .background(open.select(Color.Red.rc, Color.Blue.rc))
                .clickable(valueChangeAction(open, !open)),
            )
          }
        }
      }
      val card = RcDataDocument(bytes, mapOf("order" to OrderFormats[0].encode(order)))
      play(card) {
        assertEquals(listOf(Color.Blue, Color.Blue), listOf(boxColor(80), boxColor(240)))
        onAllNodes(hasClickAction())[1].performTouchInput { click() }
        waitForIdle()
        val other = if (own) Color.Blue else Color.Red
        assertEquals(listOf(other, Color.Red), listOf(boxColor(80), boxColor(240)))
        // Bread, which was tapped, moves up and stays open.
        card.update("order", OrderFormats[0].encode(order.copy(items = listOf(bread, apple))))
        waitForIdle()
        assertEquals(listOf(Color.Red, other), listOf(boxColor(80), boxColor(240)))
      }
    }
  }

  test("a loop plays beside another extension's operations, whose codec only that one has") {
    val wire = RcWireExtensions(RcStructuredData, MarkExtension.wire)
    val written = RcDocumentCodec.decode(version(order, other = null), wire)
    val bytes =
      RcDocumentCodec.encode(RcDocument(written.header, listOf(Mark) + written.operations), wire)
    playing({
      val extensions = remember {
        RcPlayerExtensions(RcDataExtension(RcDataSources()), MarkExtension)
      }
      RcComposePlayer(bytes, extensions, Modifier.fillMaxSize())
    }) {
      assertEquals(listOf("2", "1"), texts())
    }
  }

  test("a text written back is worked out from what its inputs are by then") {
    val bytes = capture {
      val order = rememberDataSource<Order>("order", OrderFormats[0].format, MoshiNames)
      val taps = remember { MutableRemoteFloat(0f) }
      RemoteColumn(RemoteModifier.fillMaxSize()) {
        RemoteForEach(order[Order::items], key = Item::sku) { item ->
          val title = item[Item::title]
          RemoteBox(
            RemoteModifier.fillMaxWidth()
              .height(80.rdp)
              .clickable(
                combinedAction(
                  valueChangeAction(taps, taps + 1f),
                  // Nothing has drawn since the tap was counted.
                  valueChangeAction(title, taps.toRemoteString() + " taps"),
                ),
              ),
          )
        }
      }
    }
    val card = RcDataDocument(bytes, mapOf("order" to order.json()))
    val events =
      play(card) {
        repeat(2) {
          onAllNodes(hasClickAction())[0].performTouchInput { click() }
          waitForIdle()
        }
      }
    assertEquals(
      listOf("1.0 taps", "2.0 taps"),
      events.map { ((it as RcDataEvent.Write).value as RcDataScalar.Text).value },
    )
  }

  test("a stream's versions can change a source's first value and add a source") {
    val wire = RcWireExtensions(RcStructuredData)
    val versions =
      listOf(
        version(order, other = null),
        version(order, other = "other"),
        version(order.copy(items = listOf(bread)), other = "other"),
        version(order, other = "other"),
      )
    val document = RcLiveDocument(versions[0], wire)
    val sources = RcDataSources(mapOf("other" to order.json()))
    fun show(version: Int) {
      val index = versions.map { RcWireIndex.of(it, wire) }
      document.applyChangeset(RcChangeset.derive(index[version - 1], index[version]))
    }
    playing({
      val extensions = remember { RcPlayerExtensions(RcDataExtension(sources)) }
      RcComposePlayer(document, extensions, Modifier.fillMaxSize())
    }) {
      assertEquals(listOf("2", "1"), texts())
      onAllNodes(hasClickAction())[0].performTouchInput { click() }
      waitForIdle()
      runOnIdle { show(1) }
      waitForIdle()
      // The write stays while the first value it was made to does.
      assertEquals(listOf("3", "1", "Apples", "Bread"), texts())
      runOnIdle { show(2) }
      waitForIdle()
      assertEquals(listOf("1", "Apples", "Bread"), texts())
      runOnIdle { show(3) }
      waitForIdle()
      // The first value is back, and the write that a version replaced is not.
      assertEquals(listOf("2", "1", "Apples", "Bread"), texts())
      runOnIdle { sources.update("order", order.copy(items = listOf(bread)).json()) }
      waitForIdle()
      assertEquals(listOf("1", "Apples", "Bread"), texts())
    }
  }

  test("a version without data lets go of the sources and the writes of the last one") {
    val wire = RcWireExtensions(RcStructuredData)
    val with = version(order, other = null)
    val without = capture { RemoteText("closed".rs) }
    val document = RcLiveDocument(with, wire)
    val sources = RcDataSources()
    playing({
      val extensions = remember { RcPlayerExtensions(RcDataExtension(sources)) }
      RcComposePlayer(document, extensions, Modifier.fillMaxSize())
    }) {
      onAllNodes(hasClickAction())[0].performTouchInput { click() }
      waitForIdle()
      assertEquals(listOf("3", "1"), texts())
      assertEquals(setOf("order"), sources.sourceFormats.keys)
      runOnIdle { document.replace(without) }
      waitForIdle()
      assertEquals(listOf("closed"), texts())
      assertEquals(emptySet(), sources.sourceFormats.keys)
      runOnIdle { document.replace(with) }
      waitForIdle()
      assertEquals(listOf("2", "1"), texts())
    }
  }

  test("a loop declares its elements' positions only when its content takes them") {
    assertEquals(RcDataForEach.NoIndex, loop(indexed = false).indexId)
    assertNotEquals(RcDataForEach.NoIndex, loop(indexed = true).indexId)
  }

  test("a list without a key of its own takes the one its element's type has") {
    val sku = listOf(MoshiNames.step(Item::sku))
    val title = listOf(MoshiNames.step(Item::title))
    val keyed = MoshiNames.keyedBy(Customer::name).keyedBy(Item::sku)
    assertEquals(sku, loop(names = keyed).key)
    assertEquals(sku, loop(names = keyed, indexed = true).key)
    assertEquals(title, loop(names = keyed, key = Item::title).key)
    assertEquals(emptyList(), loop(names = MoshiNames.keyedBy(Customer::name)).key)
    assertEquals(keyed, MoshiNames.keyedBy(Customer::name).keyedBy(Item::sku))
  }

  test("content that is recomposed declares its new first value") {
    // Two values whose bytes have the same hash.
    val (first, second) = listOf("Aa", "BB").map { order.copy(note = it).json() }
    assertEquals(first.contentHashCode(), second.contentHashCode())
    var initial by mutableStateOf(first)
    val scope = CoroutineScope(Dispatchers.Default)
    val host =
      scope.rcDocumentHost(
        DISPLAY,
        options = RcStreamOptions(extensions = RcWireExtensions(RcStructuredData)),
        profile = PROFILE,
      ) {
        val order = rememberDataSource<Order>("order", OrderFormats[0].format, MoshiNames, initial)
        RemoteText(order[Order::note].value)
      }
    val downstream = host.connect(oneWay = true)
    playing({
      val extensions = remember { RcPlayerExtensions(RcDataExtension(RcDataSources())) }
      RcStreamPlayer(downstream, {}, extensions, Modifier.fillMaxSize())
    }) {
      waitUntil(timeoutMillis = 10_000) { texts() == listOf("Aa") }
      initial = second
      waitUntil(timeoutMillis = 10_000) { texts() == listOf("BB") }
    }
    scope.cancel()
  }

  test("a player that does not opt in plays the card without its data") {
    val plain = RcDocumentCodec.decode(orderCardDocument(OrderFormats[0]))
    assertTrue(plain.operations.none { it is RcExtensionOperation })
    playing({ RcComposePlayer(plain, Modifier.fillMaxSize()) }) {
      assertEquals(listOf("0 items"), texts())
    }
  }
}

private fun Order.json(): ByteArray = OrderFormats[0].encode(this)

/**
 * The quantities of the order, whose first value is [first], then the titles of the source [other].
 */
private suspend fun version(first: Order, other: String?): ByteArray = capture {
  val order = rememberDataSource<Order>("order", OrderFormats[0].format, MoshiNames, first.json())
  val more = other?.let {
    rememberDataSource<Order>(it, OrderFormats[0].format, MoshiNames)
  }
  RemoteColumn(RemoteModifier.fillMaxSize()) {
    RemoteForEach(order[Order::items], key = Item::sku) { item ->
      val quantity = item[Item::quantity]
      RemoteText(
        quantity.value.toRemoteString(),
        RemoteModifier.clickable(valueChangeAction(quantity, quantity.value + 1.ri)),
      )
    }
    if (more != null) {
      RemoteForEach(more[Order::items], key = Item::sku) { item ->
        RemoteText(item[Item::title].value)
      }
    }
  }
}

/** Another vendor's extension, whose one operation leaves its codec to it. */
private object MarkExtension : RcPlayerExtension {
  override val wire =
    object : RcWireExtension {
      override val id = "com.example.mark"
      override val codecs = listOf(MarkCodec)
    }

  override fun createSession(document: RcDocument, state: RcPlayerState) =
    object : RcExtensionSession {}
}

private data object Mark : RcExtensionOperation {
  override val extensionId = "com.example.mark"
  override val opcode
    get() = MarkCodec.spec.opcode
}

private object MarkCodec : RcOperationCodec<Mark> {
  override val spec = RcOperationSpec(RcExtendedOpcode.of(0x5A5D, 1), "Mark")

  override fun decode(input: RcWireReader) = Mark

  override fun encode(output: RcWireWriter, value: Mark) = Unit
}

/** The loop recorded over the order's items, whose content takes their positions if [indexed]. */
private suspend fun loop(
  indexed: Boolean = false,
  names: RcDataNames = MoshiNames,
  key: KProperty1<Item, *>? = null,
) =
  RcDocumentCodec.decode(
      capture {
        val order = rememberDataSource<Order>("order", OrderFormats[0].format, names, order.json())
        if (indexed) {
          RemoteForEach(order[Order::items], key) { _, index -> RemoteText(index.toRemoteString()) }
        } else {
          RemoteForEach(order[Order::items], key) { item -> RemoteText(item[Item::title].value) }
        }
      },
      RcWireExtensions(RcStructuredData),
    )
    .operations
    .filterIsInstance<RcDataForEach>()
    .single()

private suspend fun capture(content: @Composable @RemoteComposable () -> Unit): ByteArray =
  captureCommonRemoteDocument(DISPLAY, profile = PROFILE, content = content)

/** The colour [y] pixels down the card. */
private fun ComposeUiTest.boxColor(y: Int = 100) = onRoot().captureToImage().toPixelMap()[100, y]

/** The texts drawn, in document order. */
private fun ComposeUiTest.texts(): List<String> =
  onAllNodes(SemanticsMatcher.keyIsDefined(SemanticsProperties.Text), useUnmergedTree = true)
    .fetchSemanticsNodes()
    .map { node -> node.config[SemanticsProperties.Text].joinToString("") }
    .filterNot { it.isEmpty() }

private fun play(card: RcDataDocument, block: ComposeUiTest.() -> Unit): List<RcDataEvent> {
  val events = ArrayList<RcDataEvent>()
  playing({ RcDataPlayer(card, Modifier.fillMaxSize()) { events += it } }, block)
  return events
}

private fun playing(content: @Composable () -> Unit, block: ComposeUiTest.() -> Unit) =
  runSkikoComposeUiTest(Size(720f, 520f), Density(2f)) {
    setContent(content)
    waitForIdle()
    block()
  }

private fun ComposeUiTest.tap(item: Int, target: Int) {
  onAllNodes(hasClickAction())[item * ITEM_TARGETS + target].performTouchInput { click() }
  waitForIdle()
}

/** Draws the card, and keeps the picture where `rc.structured.data.renders` says. */
private fun ComposeUiTest.shows(name: String) {
  waitForIdle()
  val image = onRoot().captureToImage()
  val directory = System.getProperty("rc.structured.data.renders") ?: return
  val png = Image.makeFromBitmap(image.asSkiaBitmap()).encodeToData(EncodedImageFormat.PNG)!!
  File(directory).mkdirs()
  File(directory, "$name.png").writeBytes(png.bytes)
}
