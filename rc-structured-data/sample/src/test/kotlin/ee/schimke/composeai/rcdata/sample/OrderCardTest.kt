@file:OptIn(ExperimentalTestApi::class, ExperimentalComposeUiApi::class)

package ee.schimke.composeai.rcdata.sample

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.remember
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asSkiaBitmap
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.click
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.runSkikoComposeUiTest
import androidx.compose.ui.unit.Density
import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rccreation.compose.action.valueChangeAction
import ee.schimke.composeai.rccreation.compose.capture.RemoteCreationDisplayInfo
import ee.schimke.composeai.rccreation.compose.layout.RemoteBox
import ee.schimke.composeai.rccreation.compose.layout.RemoteColumn
import ee.schimke.composeai.rccreation.compose.layout.RemoteText
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.modifier.background
import ee.schimke.composeai.rccreation.compose.modifier.clickable
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxSize
import ee.schimke.composeai.rccreation.compose.modifier.fillMaxWidth
import ee.schimke.composeai.rccreation.compose.modifier.height
import ee.schimke.composeai.rccreation.compose.state.MutableRemoteBoolean
import ee.schimke.composeai.rccreation.compose.state.rc
import ee.schimke.composeai.rccreation.compose.state.rdp
import ee.schimke.composeai.rcdata.RcDataEvent
import ee.schimke.composeai.rcdata.RcDataScalar
import ee.schimke.composeai.rcdata.compose.RcDataDocument
import ee.schimke.composeai.rcdata.compose.RcDataPlayer
import ee.schimke.composeai.rcdata.creation.RemoteForEach
import ee.schimke.composeai.rcdata.creation.captureRemoteDataDocument
import ee.schimke.composeai.rcdata.creation.get
import ee.schimke.composeai.rcdata.creation.rememberItemState
import ee.schimke.composeai.rcdata.creation.value
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcWireException
import java.io.File
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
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
          assertEquals(emptyList(), card.texts())
          card.update("order", format.encode(order))
          shows("${format.format.id}-1-order")
          assertEquals(listOf("Ada Lovelace", "Apples", "Bread"), card.texts())

          card.update(
            "order",
            format.encode(order.copy(items = listOf(cheese, apple.copy(title = "Pears"), bread))),
          )
          shows("${format.format.id}-2-update")
          assertEquals(listOf("Ada Lovelace", "Cheese", "Pears", "Bread"), card.texts())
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
    val bytes =
      captureRemoteDataDocument(RemoteCreationDisplayInfo(360, 260, 160)) {
        val order = dataSource<Order>("order", OrderFormats[0].format, MoshiNames)
        RemoteColumn(RemoteModifier.fillMaxSize()) {
          RemoteForEach(order[Order::items], key = Item::sku) { outer, _ ->
            RemoteColumn {
              RemoteForEach(order[Order::items], key = Item::sku) { inner, _ ->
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
        listOf("Apples", "Apples", "Bread", "Bread", "Apples", "Bread"),
        card.texts(),
      )
    }
  }

  test("new data leaves what the document itself holds as it was") {
    val bytes =
      captureRemoteDataDocument(RemoteCreationDisplayInfo(360, 260, 160)) {
        val order = dataSource<Order>("order", OrderFormats[0].format, MoshiNames)
        val open = remember { MutableRemoteBoolean(false) }
        RemoteColumn(RemoteModifier.fillMaxSize()) {
          RemoteBox(
            RemoteModifier.fillMaxWidth()
              .height(100.rdp)
              .background(open.select(Color.Red.rc, Color.Blue.rc))
              .clickable(valueChangeAction(open, !open)),
          )
          RemoteForEach(order[Order::items], key = Item::sku) { item, _ ->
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
      assertEquals(listOf("Cheese", "Bread"), card.texts())
      assertEquals(Color.Red, boxColor())
    }
  }

  for (own in listOf(true, false)) {
    test(if (own) "each item can have a state of its own" else "a remembered state is shared") {
      val bytes =
        captureRemoteDataDocument(RemoteCreationDisplayInfo(360, 260, 160)) {
          val order = dataSource<Order>("order", OrderFormats[0].format, MoshiNames)
          RemoteColumn(RemoteModifier.fillMaxSize()) {
            RemoteForEach(order[Order::items], key = Item::sku) { item, _ ->
              val open =
                if (own) rememberItemState(item) { MutableRemoteBoolean(false) }
                else remember { MutableRemoteBoolean(false) }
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

  test("a player that does not opt in refuses the card") {
    val bytes = orderCardDocument(OrderFormats[0])
    assertFailsWith<RcWireException> { RcDocumentCodec.decode(bytes) }
  }
}

/** The colour [y] pixels down the card. */
private fun ComposeUiTest.boxColor(y: Int = 100) = onRoot().captureToImage().toPixelMap()[100, y]

/** The texts the data gives the card. */
private fun RcDataDocument.texts() =
  RcDocumentCodec.decode(bound)
    .operations
    .filterIsInstance<RcTextData>()
    .map { it.text }
    .filterNot { it.isEmpty() || it == " items" || it == " ×" || it.startsWith("rcdata:") }

private fun play(card: RcDataDocument, block: ComposeUiTest.() -> Unit): List<RcDataEvent> {
  val events = ArrayList<RcDataEvent>()
  runSkikoComposeUiTest(Size(720f, 520f), Density(2f)) {
    setContent { RcDataPlayer(card, Modifier.fillMaxSize()) { events += it } }
    waitForIdle()
    block()
  }
  return events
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
