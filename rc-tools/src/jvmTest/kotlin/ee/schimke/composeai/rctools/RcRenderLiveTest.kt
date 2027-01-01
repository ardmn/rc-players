package ee.schimke.composeai.rctools

import de.infix.testBalloon.framework.core.testSuite
import java.awt.image.BufferedImage
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit
import javax.imageio.ImageIO
import kotlin.concurrent.thread
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

/** `rcrender -i` beside a test that talks with it. */
private class LiveRun(document: ByteArray, vararg arguments: String) {
  private val sent = LinkedBlockingQueue<String>()
  private val told = LinkedBlockingQueue<JsonObject>()
  private val fake = FakeIo("card.rc" to document)
  private val io =
    object : Io by fake {
      override fun read(): ByteArray? = sent.take().takeIf { it != END }?.encodeToByteArray()

      override fun write(bytes: ByteArray) {
        told += Json.parseToJsonElement(bytes.decodeToString()).jsonObject
      }
    }
  private var status = -1
  private val program =
    thread(isDaemon = true) {
      status =
        run("rcrender", listOf("-l", "-i", "now.png", *arguments, "card.rc"), io, listOf(RCRENDER))
    }

  fun send(message: String) = sent.put("$message\n")

  /** The next message, or null when none comes for [millis]. */
  fun hear(millis: Long = 20_000): JsonObject? = told.poll(millis, TimeUnit.MILLISECONDS)

  fun frame(): BufferedImage {
    val message = assertNotNull(hear(), fake.errors.value)
    assertEquals("frame", message.type, message.toString())
    return ImageIO.read(fake.files.getValue("now.png").inputStream())
  }

  fun end(): Int {
    sent.put(END)
    program.join(20_000)
    return status
  }

  private companion object {
    const val END = "end"
  }
}

private val JsonObject.type: String
  get() = getValue("type").jsonPrimitive.content

private const val REQUEST = """{"type":"request_frame"}"""

/** A green square whose width is the named value `wide`, 20 at first. */
private val WIDE by lazy {
  document(
    """{"op":"FloatConstant","id":42,"value":20}""",
    """{"op":"NamedVariable","id":42,"type":1,"name":"wide"}""",
    """{"op":"PaintData","words":[4,-16711936]}""",
    """{"op":"DrawRect","first":0,"second":0,"third":"@42","fourth":50}""",
  )
}

/** A rectangle that grows by 40 a second. */
private val GROWING by lazy {
  document(
    """{"op":"FloatExpression","id":42,"expression":["@30",40,":mul"],"animation":null}""",
    """{"op":"PaintData","words":[4,-16711936]}""",
    """{"op":"DrawRect","first":0,"second":0,"third":"@42","fourth":50}""",
  )
}

/** A box of 100 by 100 that does host action 7. */
private val CLICKABLE by lazy {
  document(
    """{"op":"RootLayout","componentId":-2}""",
    """{"op":"BoxLayout","componentId":-3,"animationId":-1,"horizontalPositioning":1,"verticalPositioning":4}""",
    """{"op":"WidthModifier","type":0,"value":100}""",
    """{"op":"HeightModifier","type":0,"value":100}""",
    """{"op":"ClickModifier"}""",
    """{"op":"HostAction","actionId":7}""",
    """{"op":"ContainerEnd"}""",
    """{"op":"ContainerEnd"}""",
    """{"op":"ContainerEnd"}""",
  )
}

private const val OUTLINE = 0xFF1A73E8.toInt()

/** Two boxes side by side, which do the host actions 7 and 8. */
private val BUTTONS by lazy {
  fun button(id: Int, action: Int) =
    listOf(
      """{"op":"BoxLayout","componentId":$id,"animationId":-1,"horizontalPositioning":1,"verticalPositioning":4}""",
      """{"op":"WidthModifier","type":0,"value":100}""",
      """{"op":"HeightModifier","type":0,"value":100}""",
      """{"op":"ClickModifier"}""",
      """{"op":"HostAction","actionId":$action}""",
      """{"op":"ContainerEnd"}""",
      """{"op":"ContainerEnd"}""",
    )
  document(
    """{"op":"RootLayout","componentId":-2}""",
    """{"op":"RowLayout","componentId":-3,"animationId":-1,"horizontalPositioning":1,"verticalPositioning":4,"spacedBy":0}""",
    *button(-4, 7).toTypedArray(),
    *button(-5, 8).toTypedArray(),
    """{"op":"ContainerEnd"}""",
    """{"op":"ContainerEnd"}""",
  )
}

/** A text field, and under it a button that does the host action `send` with its text. */
private val FIELD by lazy {
  document(
    """{"op":"TextData","id":42,"text":""}""",
    """{"op":"TextData","id":43,"text":"send"}""",
    """{"op":"RootLayout","componentId":-2}""",
    """{"op":"ColumnLayout","componentId":-3,"animationId":-1,"horizontalPositioning":1,"verticalPositioning":4,"spacedBy":0}""",
    """{"op":"LayoutContent","componentId":-10}""",
    """{"op":"TextInputLayout","componentId":-4,"animationId":-1,"textId":42,"keyboardType":0,"imeAction":0,"inputFlags":1,"maxLength":0,"filter":0,"hintId":0,"contentType":0}""",
    """{"op":"WidthModifier","type":0,"value":200}""",
    """{"op":"HeightModifier","type":0,"value":50}""",
    """{"op":"LayoutContent","componentId":-11}""",
    """{"op":"CoreText","textId":42,"properties":[{"kind":"IntValue","id":1,"value":-6}]}""",
    """{"op":"ContainerEnd"}""",
    """{"op":"ContainerEnd"}""",
    """{"op":"ContainerEnd"}""",
    """{"op":"BoxLayout","componentId":-5,"animationId":-1,"horizontalPositioning":1,"verticalPositioning":4}""",
    """{"op":"WidthModifier","type":0,"value":200}""",
    """{"op":"HeightModifier","type":0,"value":50}""",
    """{"op":"ClickModifier"}""",
    """{"op":"HostNamedAction","nameTextId":43,"value":{"kind":"TextValue","valueId":42}}""",
    """{"op":"ContainerEnd"}""",
    """{"op":"ContainerEnd"}""",
    """{"op":"ContainerEnd"}""",
    """{"op":"ContainerEnd"}""",
    """{"op":"ContainerEnd"}""",
  )
}

private fun BufferedImage.drawn(): Int = (0 until width).count { getRGB(it, 20) != 0 }

val RcRenderLiveTest by testSuite {
  test("the first picture comes unasked, and a still document sends no other") {
    val live = LiveRun(WIDE)
    val first = live.frame()
    assertEquals(200 to 100, first.width to first.height)
    assertEquals(20, first.drawn())
    live.send(REQUEST)
    assertNull(live.hear(millis = 500))
    assertEquals(0, live.end())
  }

  test("a value that changes is in the picture that was asked for") {
    val live = LiveRun(WIDE)
    live.frame()
    live.send(REQUEST)
    live.send("""{"type":"set_variable","name":"wide","floatValue":70}""")
    assertEquals(70, live.frame().drawn())
    live.end()
  }

  test("an animation gets as many pictures as are asked for") {
    val live = LiveRun(GROWING)
    val first = live.frame().drawn()
    assertNull(live.hear(millis = 300))
    live.send(REQUEST)
    assertTrue(live.frame().drawn() > first)
    live.end()
  }

  test("a new size is cells times their pixels, or what is given for the pixels") {
    val live = LiveRun(WIDE, "-g", "60x50")
    assertEquals(60, live.frame().width)
    live.send(REQUEST)
    live.send("""{"type":"resize","columns":30,"rows":4}""")
    live.frame().let { assertEquals(300 to 80, it.width to it.height) }
    live.send(REQUEST)
    live.send(
      """{"type":"resize","columns":30,"rows":4,"cellPixelWidth":8,"cellPixelHeight":16}""",
    )
    live.frame().let { assertEquals(240 to 64, it.width to it.height) }
    live.end()
  }

  test("a click is a host action") {
    val live = LiveRun(CLICKABLE)
    live.frame()
    live.send("""{"type":"mouse_event","kind":"press","col":1,"row":1}""")
    live.send("""{"type":"mouse_event","kind":"release","col":1,"row":1}""")
    val action = assertNotNull(live.hear())
    assertEquals("host_action", action.type)
    assertEquals("7", action.getValue("actionId").jsonPrimitive.content)
    live.end()
  }

  test("what is typed in a text field is the document's text") {
    val live = LiveRun(FIELD)
    live.frame()
    live.send("""{"type":"mouse_event","kind":"press","col":1,"row":1}""")
    live.send("""{"type":"mouse_event","kind":"release","col":1,"row":1}""")
    live.send("""{"type":"key_event","key":"char","char":"q"}""")
    live.send("""{"type":"key_event","key":"char","char":"a","modifiers":["ctrl"]}""")
    for (char in listOf("h", "é", "👍", "x")) {
      live.send("""{"type":"key_event","key":"char","char":"$char"}""")
    }
    live.send("""{"type":"key_event","key":"backspace"}""")
    live.send("""{"type":"key_event","key":"tab"}""")
    live.send("""{"type":"key_event","key":"enter"}""")
    val action = assertNotNull(live.hear())
    assertEquals("hé👍", action.getValue("value").jsonPrimitive.content)
    live.end()
  }

  test("Tab and the arrows move an outline between buttons, and Enter presses one") {
    val live = LiveRun(BUTTONS)
    live.frame()
    fun key(name: String) = live.send("""{"type":"key_event","key":"$name"}""")
    fun pressed(): String {
      key("enter")
      return assertNotNull(live.hear()).getValue("actionId").jsonPrimitive.content
    }
    key("tab")
    live.send(REQUEST)
    assertEquals(OUTLINE, live.frame().getRGB(0, 20))
    assertEquals("7", pressed())
    key("right")
    live.send(REQUEST)
    live.frame().let {
      assertEquals(0, it.getRGB(0, 20))
      assertEquals(OUTLINE, it.getRGB(100, 20))
    }
    assertEquals("8", pressed())
    live.end()
  }

  for ((name, message) in
    listOf(
      "not JSON" to "resize",
      "of no type" to """{"type":"dance"}""",
      "without what it needs" to """{"type":"resize","columns":30}""",
      "of another shape" to """{"type":{"a":1}}""",
      "a key that types nothing" to """{"type":"key_event","key":"char","char":""}""",
    )) {
    test("a message that is $name is an error, and the document plays on") {
      val live = LiveRun(WIDE)
      live.frame()
      live.send(message)
      assertEquals("error", assertNotNull(live.hear()).type)
      live.send("""{"type":"set_variable","name":"wide","floatValue":30}""")
      live.send(REQUEST)
      assertEquals(30, live.frame().drawn())
      live.end()
    }
  }

  test("shutdown ends it") {
    val live = LiveRun(WIDE)
    live.frame()
    live.send("""{"type":"shutdown"}""")
    assertEquals(0, live.end())
  }

  for ((name, arguments) in
    listOf(
      "a scale" to listOf("-s", "2", "card.rc"),
      "standard input" to listOf("-"),
      "two files" to listOf("a.rc", "b.rc"),
    )) {
    test("it does not go with $name") {
      val io = FakeIo("card.rc" to WIDE)
      assertEquals(2, run("rcrender", listOf("-i", "now.png") + arguments, io, listOf(RCRENDER)))
    }
  }
}
