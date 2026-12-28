package ee.schimke.composeai.rcdata.sample

import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.input.TextFieldValue
import ee.schimke.composeai.rcdata.RcDataEvent
import ee.schimke.composeai.rcdata.RcDataScalar
import ee.schimke.composeai.rcdata.RcDataStep
import ee.schimke.composeai.rcdata.RcProtobuf
import ee.schimke.composeai.rcdata.RcXml
import ee.schimke.composeai.rcdata.compose.RcDataDocument
import java.io.StringReader
import java.io.StringWriter
import javax.xml.transform.OutputKeys
import javax.xml.transform.TransformerException
import javax.xml.transform.TransformerFactory
import javax.xml.transform.stream.StreamResult
import javax.xml.transform.stream.StreamSource
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement

/** One order as text to edit in each format, and the card that each one's bytes play in. */
@Stable
class OrderEditor private constructor(first: Order, val pages: List<OrderPage>) {
  /** The last whole order that was edited, in any format. The other formats take it over. */
  private var order: Order = first

  var page: OrderPage by mutableStateOf(pages.first())
    private set

  /** What the cards told the host, latest first. */
  val events: List<String>
    get() = heard

  private val heard = mutableStateListOf<String>()

  init {
    pages.forEach { it.show(first) }
  }

  /** Moves to [page], which takes the order over if it changed since. */
  fun open(page: OrderPage) {
    if (page.shown != order) page.show(order)
    this.page = page
  }

  /** The text of the open page was edited. */
  fun edit(value: TextFieldValue) {
    page.edit(value)?.let { order = it }
    page.shown = order
  }

  /**
   * The card of the open page did something with its data. What it wrote takes the place of the
   * text, even of text that can't be read: the card has the last that could.
   */
  fun onEvent(event: RcDataEvent) {
    when (event) {
      is RcDataEvent.Write -> {
        page.wrote(event.data.encode())?.let { order = it }
        page.shown = order
        hear("Wrote ${event.path.text()} = ${event.value.text()}")
      }
      is RcDataEvent.Action -> {
        val bytes = event.data?.encode()
        val item = bytes?.let { runCatching { page.format.decodeItem(it) }.getOrNull() }
        hear("Host action \"${event.name}\" with ${item ?: "${bytes?.size ?: 0} bytes"}")
      }
    }
  }

  private fun hear(event: String) {
    heard.add(0, event)
    if (heard.size > MAX_EVENTS) heard.removeLast()
  }

  companion object {
    private const val MAX_EVENTS = 50

    /** An editor of [order], with a card recorded for each of [OrderFormats]. */
    suspend fun of(order: Order): OrderEditor =
      OrderEditor(
        order,
        OrderFormats.map {
          OrderPage(it, RcDataDocument(orderCardDocument(it, HOST_DENSITY_DISPLAY)))
        },
      )
  }
}

/**
 * The order in one [format]: the text edited, and the [card] that plays the bytes it stands for.
 */
@Stable
class OrderPage internal constructor(val format: OrderFormat, val card: RcDataDocument) {
  private val textForm = OrderText.of(format)

  val title: String
    get() = textForm.title

  var text: TextFieldValue by mutableStateOf(TextFieldValue())
    private set

  /** The bytes the card reads: those of the last [text] that had any. */
  var bytes: ByteArray by mutableStateOf(ByteArray(0))
    private set

  /** Why [text] is not in the format. The card still shows the last text that was. */
  var error: String? by mutableStateOf(null)
    private set

  /** Why [text], which the card shows, is not a whole [Order] of the app's. */
  var warning: String? by mutableStateOf(null)
    private set

  /** The editor's order when this page was last open. */
  internal var shown: Order? = null

  internal fun show(order: Order) {
    take(textForm.layOut(textForm.write(format.encode(order))))
    shown = order
  }

  /** Takes [written], the whole of the data as the card made it. */
  internal fun wrote(written: ByteArray): Order? = take(textForm.write(written))

  private fun take(written: String): Order? {
    val cursor = text.selection.end.coerceAtMost(written.length)
    return edit(TextFieldValue(written, TextRange(cursor)))
  }

  /** Takes an edit, and returns the order it makes if it is whole. */
  internal fun edit(value: TextFieldValue): Order? {
    text = value
    warning = null
    try {
      val read = textForm.read(value.text)
      card.update("order", read)
      bytes = read
      error = null
    } catch (e: IllegalArgumentException) {
      error = e.summary()
      return null
    }
    return runCatching { format.decode(bytes) }.onFailure { warning = it.summary() }.getOrNull()
  }
}

/** How a format's bytes are edited as text. */
private class OrderText(
  val title: String,
  val write: (ByteArray) -> String,
  val read: (String) -> ByteArray = String::encodeToByteArray,
  /** Lays out the text of an order the app encoded, where spaces between its parts say nothing. */
  val layOut: (String) -> String = { it },
) {
  companion object {
    private val json = Json {
      prettyPrint = true
      prettyPrintIndent = "  "
      encodeDefaults = true
      explicitNulls = false
    }

    fun of(format: OrderFormat): OrderText =
      when (format.format) {
        // Protobuf is bytes, so it is edited as its JSON form, which has the names in the schema.
        RcProtobuf ->
          OrderText(
            "Protobuf",
            { json.encodeToString(Order.serializer(), format.decode(it)) },
            { format.encode(json.decodeFromString(Order.serializer(), it)) },
          )
        RcXml -> OrderText("XML", ByteArray::decodeToString, layOut = ::indentedXml)
        else ->
          OrderText(
            "JSON",
            {
              val element = json.parseToJsonElement(it.decodeToString())
              json.encodeToString(JsonElement.serializer(), element)
            },
          )
      }
  }
}

/**
 * [xml] with each element on a line. What is not XML after all stays as it is: a title with a
 * control character, which JSON and protobuf can hold.
 */
private fun indentedXml(xml: String): String {
  val out = StringWriter()
  with(TransformerFactory.newInstance().newTransformer()) {
    setOutputProperty(OutputKeys.OMIT_XML_DECLARATION, "yes")
    setOutputProperty(OutputKeys.INDENT, "yes")
    setOutputProperty("{http://xml.apache.org/xslt}indent-amount", "2")
    try {
      transform(StreamSource(StringReader(xml)), StreamResult(out))
    } catch (_: TransformerException) {
      return xml
    }
  }
  return out.toString().trim()
}

/** The first line: kotlinx.serialization's others repeat the whole input. */
private fun Throwable.summary(): String = message?.lineSequence()?.first() ?: toString()

/** A path as `rcDataPath` reads it. */
private fun List<RcDataStep>.text(): String =
  joinToString("") { step ->
    when (step) {
      is RcDataStep.Index -> "[${step.index}]"
      is RcDataStep.Key -> "[${step.by.name()}=${step.value}]"
      else -> ".${step.name()}"
    }
  }

private fun RcDataStep.name(): String =
  when (this) {
    is RcDataStep.Field -> name
    is RcDataStep.Attribute -> "@$name"
    is RcDataStep.Number -> "#$number"
    is RcDataStep.Index,
    is RcDataStep.Key -> error("Not a field")
  }

private fun RcDataScalar.text(): String =
  when (this) {
    is RcDataScalar.Text -> "\"$value\""
    is RcDataScalar.Integer -> value.toString()
    is RcDataScalar.Float -> value.toString()
    is RcDataScalar.Boolean -> value.toString()
  }
