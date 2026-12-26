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

/** One `<item>`, read with the JDK's own parser. */
internal fun itemFromXml(bytes: ByteArray): Item {
  val factory = DocumentBuilderFactory.newInstance()
  factory.setFeature("http://apache.org/xml/features/disallow-doctype-decl", true)
  val item = factory.newDocumentBuilder().parse(bytes.inputStream()).documentElement
  fun Element.text(name: String) = getElementsByTagName(name).item(0).textContent
  return Item(
    sku = item.getAttribute("sku"),
    title = item.text("title"),
    quantity = item.getAttribute("quantity").toInt(),
    price = item.text("price").toDouble(),
    packed = item.getAttribute("packed").toBoolean(),
  )
}
