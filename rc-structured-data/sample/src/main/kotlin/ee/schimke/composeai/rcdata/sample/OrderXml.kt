package ee.schimke.composeai.rcdata.sample

import java.io.StringWriter
import javax.xml.parsers.DocumentBuilderFactory
import javax.xml.stream.XMLOutputFactory
import org.w3c.dom.Element

/** An order as the sample's XML writes it, with the JDK's own writer. */
internal fun orderXml(order: Order): String {
  val text = StringWriter()
  with(XMLOutputFactory.newInstance().createXMLStreamWriter(text)) {
    fun element(name: String, value: String) {
      writeStartElement(name)
      writeCharacters(value)
      writeEndElement()
    }
    writeStartElement("order")
    element("id", order.id)
    writeEmptyElement("customer")
    writeAttribute("name", order.customer.name)
    order.items.forEach { item ->
      writeStartElement("item")
      writeAttribute("sku", item.sku)
      writeAttribute("quantity", item.quantity.toString())
      writeAttribute("packed", item.packed.toString())
      element("title", item.title)
      element("price", item.price.toString())
      writeEndElement()
    }
    order.note?.let { element("note", it) }
    writeEndElement()
    close()
  }
  return text.toString()
}

/** An `<order>`, read with the JDK's own parser. */
internal fun orderFromXml(bytes: ByteArray): Order {
  val order = rootElement(bytes)
  return Order(
    id = order.text("id"),
    customer = Customer(order.child("customer").attribute("name")),
    items = order.children("item").map { it.item() },
    note = order.children("note").firstOrNull()?.textContent,
  )
}

/** One `<item>`, read with the JDK's own parser. */
internal fun itemFromXml(bytes: ByteArray): Item = rootElement(bytes).item()

private fun rootElement(bytes: ByteArray): Element {
  val factory = DocumentBuilderFactory.newInstance()
  factory.setFeature("http://apache.org/xml/features/disallow-doctype-decl", true)
  return factory.newDocumentBuilder().parse(bytes.inputStream()).documentElement
}

private fun Element.item() =
  Item(
    sku = attribute("sku"),
    title = text("title"),
    quantity = attribute("quantity") { it.toIntOrNull() },
    price = text("price") { price -> price.toDoubleOrNull()?.takeIf { it.isFinite() } },
    packed =
      if (hasAttribute("packed")) attribute("packed") { it.toBooleanStrictOrNull() } else false,
  )

private fun Element.children(name: String): List<Element> =
  List(childNodes.length) { childNodes.item(it) }
    .filterIsInstance<Element>()
    .filter { it.tagName == name }

private fun Element.child(name: String): Element =
  requireNotNull(children(name).firstOrNull()) { "<$tagName> has no <$name>" }

private fun Element.text(name: String): String = child(name).textContent

private fun <T : Any> Element.text(name: String, read: (String) -> T?): T {
  val text = text(name).trim()
  return requireNotNull(read(text)) { "The <$name> of <$tagName> can't be \"$text\"" }
}

private fun Element.attribute(name: String): String {
  require(hasAttribute(name)) { "<$tagName> has no $name" }
  return getAttribute(name)
}

private fun <T : Any> Element.attribute(name: String, read: (String) -> T?): T {
  val text = attribute(name)
  return requireNotNull(read(text)) { "The $name of <$tagName> can't be \"$text\"" }
}
