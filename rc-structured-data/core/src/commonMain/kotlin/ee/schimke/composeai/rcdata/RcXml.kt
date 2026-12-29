package ee.schimke.composeai.rcdata

/**
 * XML: [RcDataStep.Field] to the child elements of a name, [RcDataStep.Attribute] to an attribute,
 * and [RcDataStep.Index] or [RcDataStep.Key] into the elements a name found. A path starts inside
 * the root element. An element read as a scalar is its text.
 *
 * Names are matched as they are written, prefix included: namespaces are not resolved. A document
 * type declaration is refused, so nothing external is ever loaded and no entity can expand. The XML
 * declaration, comments and processing instructions are not kept.
 */
@ExperimentalRcStructuredData
public object RcXml : RcDataFormat {
  override val id: String = "xml"

  override fun parse(bytes: ByteArray): RcDataNode = parse(bytes.decodeToString())

  public fun parse(text: String): RcDataNode {
    val root = parser(text).document()
    return RcXmlElements(root.name, listOf(root))
  }

  /** The elements of [bytes], one after the other; there may be none. */
  internal fun fragment(bytes: ByteArray): List<RcXmlElement> =
    parser(bytes.decodeToString()).fragment()

  private fun parser(text: String) = RcXmlParser(text.replace("\r\n", "\n").replace('\r', '\n'))
}

internal sealed interface RcXmlContent

private class RcXmlText(val text: String) : RcXmlContent

internal class RcXmlElement(
  val name: String,
  val attributes: Map<String, String> = emptyMap(),
  val content: List<RcXmlContent> = emptyList(),
) : RcXmlContent {
  /** The text in it and in the elements in it, as XPath's string value. */
  fun text(): String = buildString {
    content.forEach { append(if (it is RcXmlElement) it.text() else (it as RcXmlText).text) }
  }

  fun write(out: StringBuilder) {
    out.append('<').append(name)
    attributes.forEach { (name, value) ->
      out.append(' ').append(name).append("=\"").append(value.escaped(attribute = true)).append('"')
    }
    if (content.isEmpty()) {
      out.append("/>")
      return
    }
    out.append('>')
    content.forEach {
      if (it is RcXmlElement) it.write(out) else out.append((it as RcXmlText).text.escaped())
    }
    out.append("</").append(name).append('>')
  }
}

private fun String.escaped(attribute: Boolean = false): String = buildString {
  for (char in this@escaped) {
    when {
      char == '&' -> append("&amp;")
      char == '<' -> append("&lt;")
      char == '>' -> append("&gt;")
      char == '"' && attribute -> append("&quot;")
      char == '\r' || attribute && (char == '\n' || char == '\t') -> append("&#${char.code};")
      else -> append(char)
    }
  }
}

/** The elements of one name inside another: a list, or the single element of that name. */
private class RcXmlElements(val name: String, val found: List<RcXmlElement>) : RcDataNode {
  override val elements: List<RcDataNode>
    get() = found.map { RcXmlElements(name, listOf(it)) }

  private val first: RcXmlElement
    get() = found.firstOrNull() ?: RcXmlElement(name)

  override fun child(step: RcDataStep): RcDataNode? =
    when (step) {
      is RcDataStep.Field ->
        first.content
          .filter { it is RcXmlElement && it.name == step.name }
          .takeIf { it.isNotEmpty() }
          ?.let { found -> RcXmlElements(step.name, found.map { it as RcXmlElement }) }
      is RcDataStep.Attribute -> first.attributes[step.name]?.let { RcXmlAttribute(it) }
      is RcDataStep.Index,
      is RcDataStep.Key -> elements.getOrNull(elements.positionOf(step))
      is RcDataStep.Number -> null
    }

  override fun scalar(type: RcDataType): RcDataScalar? =
    found.firstOrNull()?.text()?.let {
      textScalar(if (type == RcDataType.Text) it else it.trim(), type)
    }

  override fun withScalar(value: RcDataScalar): RcDataNode? =
    replaceFirst(RcXmlElement(name, first.attributes, listOf(RcXmlText(value.asText()))))

  private fun replaceFirst(element: RcXmlElement) =
    RcXmlElements(name, listOf(element) + found.drop(1))

  override fun withChild(step: RcDataStep, child: RcDataNode): RcDataNode? =
    when (step) {
      is RcDataStep.Field -> {
        val values = (child as RcXmlElements).found.iterator()
        val content = ArrayList<RcXmlContent>()
        first.content.forEach {
          if (it !is RcXmlElement || it.name != step.name) content += it
          else if (values.hasNext()) content += values.next()
        }
        values.forEach { content += it }
        replaceFirst(RcXmlElement(name, first.attributes, content))
      }
      is RcDataStep.Attribute -> {
        val attributes = first.attributes + (step.name to (child as RcXmlAttribute).value)
        replaceFirst(RcXmlElement(name, attributes, first.content))
      }
      is RcDataStep.Index,
      is RcDataStep.Key -> {
        val position = elements.positionOf(step)
        if (position < 0) null
        else {
          val element = (child as RcXmlElements).found.single()
          RcXmlElements(name, found.toMutableList().also { it[position] = element })
        }
      }
      is RcDataStep.Number -> null
    }

  override fun absent(step: RcDataStep): RcDataNode? =
    when (step) {
      is RcDataStep.Field -> RcXmlElements(step.name, emptyList())
      is RcDataStep.Attribute -> RcXmlAttribute("")
      else -> null
    }

  override fun encode(): ByteArray = toString().encodeToByteArray()

  override fun decode(bytes: ByteArray): RcDataNode? =
    RcXml.fragment(bytes)
      .takeIf { found -> found.all { it.name == name } }
      ?.let { RcXmlElements(name, it) }

  override fun decodeElement(bytes: ByteArray): RcDataNode? =
    (RcXml.parse(bytes) as RcXmlElements).takeIf { it.name == name }

  override fun withElements(elements: List<RcDataNode>): RcDataNode =
    RcXmlElements(name, elements.flatMap { (it as RcXmlElements).found })

  override fun toString(): String = buildString { found.forEach { it.write(this) } }
}

private class RcXmlAttribute(val value: String) : RcDataNode {
  override val elements: List<RcDataNode>
    get() = emptyList()

  override fun child(step: RcDataStep): RcDataNode? = null

  override fun scalar(type: RcDataType): RcDataScalar? = textScalar(value, type)

  override fun withScalar(value: RcDataScalar): RcDataNode = RcXmlAttribute(value.asText())

  override fun withChild(step: RcDataStep, child: RcDataNode): RcDataNode? = null

  override fun absent(step: RcDataStep): RcDataNode? = null

  override fun encode(): ByteArray = value.encodeToByteArray()

  override fun decode(bytes: ByteArray): RcDataNode = RcXmlAttribute(bytes.decodeToString())
}

private const val MaxXmlDepth = 256

/** The part of XML 1.0 that data uses. Each line of [text] ends in a line feed alone. */
private class RcXmlParser(private val text: String) {
  private var at = 0

  private fun fail(message: String): Nothing = throw RcDataException("Not XML: $message at $at")

  fun document(): RcXmlElement {
    if (text.startsWith('\uFEFF')) at++
    misc()
    if (text.startsWith("<!DOCTYPE", at)) fail("a document type declaration is not read")
    if (text.getOrNull(at) != '<') fail("expected an element")
    val root = element(0)
    misc()
    if (at != text.length) fail("content after the root element")
    return root
  }

  /** Elements beside each other, as the content of an element would have them. */
  fun fragment(): List<RcXmlElement> = buildList {
    misc()
    while (at < text.length) {
      add(element(0))
      misc()
    }
  }

  /** Space, comments and processing instructions (the XML declaration is one here). */
  private fun misc() {
    while (true) {
      space()
      if (!skipped()) return
    }
  }

  private fun skipped(): Boolean {
    when {
      text.startsWith("<!--", at) -> until("-->")
      text.startsWith("<?", at) -> until("?>")
      else -> return false
    }
    return true
  }

  private fun until(end: String): String {
    val found = text.indexOf(end, at)
    if (found < 0) fail("expected $end")
    return text.substring(at, found).also { at = found + end.length }
  }

  private fun space() {
    while (at < text.length && text[at] in " \t\r\n") at++
  }

  private fun name(): String {
    val start = at
    while (at < text.length && text[at] !in " \t\r\n=/<>\"'&") at++
    if (at == start) fail("expected a name")
    return text.substring(start, at)
  }

  private fun expect(char: Char) {
    if (text.getOrNull(at) != char) fail("expected $char")
    at++
  }

  private fun element(depth: Int): RcXmlElement {
    if (depth > MaxXmlDepth) fail("elements nested deeper than $MaxXmlDepth")
    expect('<')
    val name = name()
    val attributes = LinkedHashMap<String, String>()
    while (true) {
      space()
      when (text.getOrNull(at)) {
        '/' -> {
          at++
          expect('>')
          return RcXmlElement(name, attributes)
        }
        '>' -> {
          at++
          return RcXmlElement(name, attributes, content(name, depth))
        }
        null -> fail("unclosed <$name>")
        else -> {
          val attribute = name()
          space()
          expect('=')
          space()
          val quote = text.getOrNull(at)
          if (quote != '"' && quote != '\'') fail("expected a quote")
          at++
          // Written as itself, a tab or line end in an attribute is a space; as a reference it
          // stays.
          val raw = until(quote.toString()).replace('\t', ' ').replace('\n', ' ')
          if (attributes.put(attribute, unescaped(raw)) != null) {
            fail("$attribute is written twice")
          }
        }
      }
    }
  }

  private fun content(name: String, depth: Int): List<RcXmlContent> = buildList {
    while (true) {
      when {
        at >= text.length -> fail("unclosed <$name>")
        text.startsWith("</", at) -> {
          at += 2
          if (name() != name) fail("expected </$name>")
          space()
          expect('>')
          return@buildList
        }
        text.startsWith("<![CDATA[", at) -> {
          at += "<![CDATA[".length
          add(RcXmlText(until("]]>")))
        }
        skipped() -> Unit
        text[at] == '<' -> add(element(depth + 1))
        else -> {
          val end = text.indexOf('<', at).let { if (it < 0) text.length else it }
          add(RcXmlText(unescaped(text.substring(at, end))))
          at = end
        }
      }
    }
  }

  private fun unescaped(raw: String): String {
    if ('&' !in raw) return raw
    return buildString {
      var from = 0
      while (true) {
        val start = raw.indexOf('&', from)
        if (start < 0) break
        append(raw, from, start)
        val end = raw.indexOf(';', start)
        if (end < 0) fail("unclosed &")
        when (val entity = raw.substring(start + 1, end)) {
          "amp" -> append('&')
          "lt" -> append('<')
          "gt" -> append('>')
          "quot" -> append('"')
          "apos" -> append('\'')
          else -> {
            val code =
              if (entity.startsWith("#x")) entity.drop(2).toIntOrNull(16)
              else if (entity.startsWith("#")) entity.drop(1).toIntOrNull() else null
            when (code) {
              null -> fail("unknown entity &$entity;")
              in 1..0xD7FF,
              in 0xE000..0xFFFF -> append(code.toChar())
              in 0x10000..0x10FFFF -> {
                append(((code - 0x10000) shr 10).plus(0xD800).toChar())
                append(((code - 0x10000) and 0x3FF).plus(0xDC00).toChar())
              }
              else -> fail("invalid character &$entity;")
            }
          }
        }
        from = end + 1
      }
      append(raw, from, raw.length)
    }
  }
}
