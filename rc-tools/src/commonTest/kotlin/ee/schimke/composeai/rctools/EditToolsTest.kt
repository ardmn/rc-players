package ee.schimke.composeai.rctools

import de.infix.testBalloon.framework.core.testSuite
import kotlin.test.assertContains
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertTrue

internal fun texts(document: ByteArray): List<String> =
  ok("rcawk", "text { print text }", input = document).lines

/** The lines `rccat -q` prints of it, without their indents. */
internal fun shown(document: ByteArray): List<String> =
  ok("rccat", "-q", input = document).lines.map { it.trim() }

/** What `rcinfo` says it takes from elsewhere. */
private fun elsewhere(document: ByteArray): List<String> =
  ok("rcinfo", input = document).lines.filter { it.matches(Regex("(image|font) .*")) }

private const val DRAW_RECT = """{"op":"DrawRect","first":0,"second":0,"third":"@42","fourth":10}"""

private const val DRAW_CONTENT = """{"op":"DrawContent"}"""

/** A box, 40 wide, with [drawing] around its content, by the width of the box. */
private fun painted(vararg drawing: String = arrayOf(DRAW_RECT, DRAW_CONTENT)): ByteArray =
  document(
    """{"op":"RootLayout","componentId":-2}""",
    """{"op":"BoxLayout","componentId":-3,"animationId":-1,"horizontalPositioning":2,"verticalPositioning":2}""",
    """{"op":"WidthModifier","type":0,"value":40}""",
    """{"op":"PaddingModifier","left":1,"top":2,"right":3,"bottom":4}""",
    """{"op":"ModifierDrawContent"}""",
    """{"op":"LayoutContent","componentId":-4}""",
    """{"op":"ComponentValue","type":0,"componentId":-4,"valueId":42}""",
    """{"op":"CanvasOperations"}""",
    *drawing,
    """{"op":"ContainerEnd"}""",
    """{"op":"ContainerEnd"}""",
    """{"op":"ContainerEnd"}""",
    """{"op":"ContainerEnd"}""",
  )

/** A box whose background is the color 43, which [operations] define. */
private fun painting(vararg operations: String): ByteArray =
  document(
    *operations,
    """{"op":"RootLayout","componentId":-2}""",
    """{"op":"BoxLayout","componentId":-3,"animationId":-1,"horizontalPositioning":2,"verticalPositioning":2}""",
    """{"op":"BackgroundModifier","flags":2,"colorId":43,"reserved1":0,"reserved2":0,"red":0,"green":0,"blue":0,"alpha":0,"shapeType":0}""",
    """{"op":"ContainerEnd"}""",
    """{"op":"ContainerEnd"}""",
  )

private data class FirstColor(
  val name: String,
  val document: ByteArray,
  val theme: String,
  val shown: String,
)

val EditToolsTest by testSuite {
  testSuite("rcsed") {
    // The script, and the texts it leaves.
    val edits =
      listOf(
        "s/HELLO/x/gi" to listOf("x", "World, x"),
        "s/\\(e\\)l/\\1-&-/" to listOf("He-el-lo", "World, he-el-lo"),
        "3s/Hello/a/" to listOf("a", "World, hello"),
        "/World/s/hello/b/" to listOf("Hello", "World, b"),
        "/text=/y/HW/JV/" to listOf("Jello", "Vorld, hello"),
        "TextData{s/H/J/}" to listOf("Jello", "World, hello"),
        "3d" to listOf("World, hello"),
        "s|Hello|a/b|; s/a.b/c/" to listOf("c", "World, hello"),
        "/BoxLayout/d" to listOf("Hello"),
        ":a;s/\\([Hh]el*\\)l/\\11/;ta" to listOf("He11o", "World, he11o"),
        "3{h;d};8{G;s/ text=.*text=/ text=/}" to listOf("Hello"),
      )
    for ((script, expected) in edits) {
      test(script) {
        val ran = tool("rcsed", script, input = CARD)
        assertEquals(0 to "", ran.status to ran.error)
        assertEquals(expected, texts(ran.bytes))
      }
    }

    val words =
      listOf(
        "s/l/L/" to listOf("HeLlo", "WorLd, hello"),
        "s/l/L/g" to listOf("HeLLo", "WorLd, heLLo"),
        "s/^./<&>/" to listOf("<H>ello", "<W>orld, hello"),
        "y/lo/01/" to listOf("He001", "W1r0d, he001"),
        "\$s/o$/0/" to listOf("Hello", "World, hell0"),
      )
    for ((script, expected) in words) {
      test("-t $script") {
        val ran = tool("rcsed", "-t", script, input = CARD)
        assertEquals(0 to "", ran.status to ran.error)
        assertEquals(expected, texts(ran.bytes))
      }
    }

    test("deleting a container deletes what is in it") {
      assertEquals(
        listOf("RootLayout componentId=-2", "ContainerEnd"),
        ok("rccat", input = ok("rcsed", "/BoxLayout/d", input = CARD).bytes).lines.takeLast(2),
      )
    }

    test("-n prints what p asks for, and writes no document") {
      assertEquals(
        listOf("""TextData id=42 text="Hello"""", """ColorConstant id=43 argb=#ff102030"""),
        ok("rcsed", "-n", "3,4p", input = CARD).lines,
      )
    }

    test("-E takes the extended patterns, and -f a script from a file") {
      val io =
        FakeIo("card.rc" to CARD, "script" to "# words\ns/\"(H)(e)/\"\\2\\1/\n".encodeToByteArray())
      assertEquals(
        0,
        run("rcsed", listOf("-E", "-f", "script", "card.rc"), io),
        io.errors.value,
      )
      assertEquals(listOf("eHllo", "World, hello"), texts(io.output))
    }

    test("scripts from -f and -e run in the order they are given") {
      val io = FakeIo("card.rc" to CARD, "script" to "s/Hello/Hi/".encodeToByteArray())
      val args = listOf("-f", "script", "-e", "s/Hi/Bye/", "card.rc")
      assertEquals(0, run("rcsed", args, io), io.errors.value)
      assertEquals(listOf("Bye", "World, hello"), texts(io.output))
    }

    for (command in listOf("a", "i", "c")) {
      test("a command follows the line of $command") {
        val done = tool("rcsed", "-n", "-e", "3$command added", "-e", "4p", input = CARD)
        assertEquals(0, done.status, done.error)
        assertEquals(2, done.text.lines().size)
        assertContains(done.text, "added\n")
      }
    }

    test("each file starts with nothing held") {
      val io = FakeIo("a" to CARD, "b" to CARD)
      assertEquals(0, run("rcsed", listOf("-i", "-t", "h;s/.*/Held/;x;\$!d;x", "a", "b"), io))
      assertContentEquals(io.files.getValue("a"), io.files.getValue("b"))
    }

    test("q leaves the files after it alone") {
      val io = FakeIo("a" to CARD, "b" to CARD)
      assertEquals(5, run("rcsed", listOf("-i", "s/Hello/Hi/;/Hi/q5", "a", "b"), io))
      assertEquals("Hi", texts(io.files.getValue("a")).first())
      assertContentEquals(CARD, io.files.getValue("b"))
    }

    test("a file that r cannot read adds nothing") {
      assertContentEquals(CARD, tool("rcsed", "r nowhere", input = CARD).bytes)
    }

    test("a container's end before its beginning is a mistake") {
      // The box's line takes the place of the last end, and the first of them its.
      val moved = tool("rcsed", "6{s/.*/ContainerEnd/};10s/.*/BoxLayout/", input = CARD)
      assertEquals(2, moved.status)
      assertEquals(0, moved.bytes.size)
    }

    test("a line that is no longer an operation is a mistake") {
      val ran = tool("rcsed", "3s/id=/di=/", input = CARD)
      assertEquals(2, ran.status)
      assertEquals(0, ran.bytes.size)
    }

    test("-i edits the file") {
      val io = FakeIo("card.rc" to CARD)
      assertEquals(0, run("rcsed", listOf("-i", "s/Hello/Hi/", "card.rc"), io))
      assertEquals(listOf("Hi", "World, hello"), texts(io.files.getValue("card.rc")))
      assertEquals(0, io.output.size)
    }

    test("a script that changes nothing writes the same bytes") {
      assertContentEquals(CARD, ok("rcsed", "s/nothing/x/", input = CARD).bytes)
    }
  }

  testSuite("rcawk") {
    // The program, and what it prints.
    val programs =
      listOf(
        "END { print NR }" to "10",
        "op == \"TextData\" { print NR, text }" to "3 Hello\n8 World, hello",
        "/Padding/ { print left + right * 2 }" to "7",
        "{ n[op]++ } END { print n[\"TextData\"], length(n) }" to "2 8",
        "NR == 3 { printf \"%-6s|%03d|%.2f\\n\", text, id, 1 / 3 }" to "Hello |042|0.33",
        "NR == 8 { print toupper(substr(text, 1, 5)), index(text, \"h\") }" to "WORLD 8",
        "NR == 8 { n = split(text, a, \", \"); print a[2], n; sub(/World/, \"x\", text); print text }" to
          "hello 2\nx, hello",
        "BEGIN { for (i = 0; i < 3; i++) s = s i; print s }" to "012",
        "BEGIN { while (i < 9) { i++; if (i == 2) continue; if (i > 3) break; print i } }" to
          "1\n3",
        "BEGIN { print 1 == 1.0, \"a\" < \"b\", 2 ^ 3, 7 % 4, !0 }" to "1 1 8 3 1",
        "BEGIN { x = 1 ? \"yes\" : \"no\"; print x }" to "yes",
        "depth == 2 && size" to
          "    PaddingModifier left=1 top=2 right=3 bottom=4\n" +
            "    TextData id=44 text=\"World, hello\"",
      )
    for ((program, expected) in programs) {
      test(program) {
        val printed = ok("rcawk", program, input = CARD).lines.joinToString("\n") { it.trimStart() }
        assertEquals(expected.lines().joinToString("\n") { it.trimStart() }, printed)
      }
    }

    test("setting a field changes the document") {
      val roomy =
        ok("rcawk", "-w", "op == \"PaddingModifier\" { left *= 10; top = \"@5\" }", input = CARD)
      assertContains(
        ok("rccat", input = roomy.bytes).text,
        "PaddingModifier left=10 top=@5 right=3",
      )
    }

    test("drop deletes a container whole") {
      val rest = ok("rcawk", "-w", "op == \"BoxLayout\" { drop }", input = CARD)
      assertEquals(6, ok("rccat", input = rest.bytes).lines.size)
    }

    test("a container made into something else is a mistake, and leaves the file alone") {
      val io = FakeIo("card.rc" to CARD)
      val program = "op == \"BoxLayout\" { $0 = \"TextData id=99 text=\\\"x\\\"\" }"
      assertEquals(2, run("rcawk", listOf("-i", program, "card.rc"), io))
      assertContains(io.errors.value, "ContainerEnd too many")
      assertContentEquals(CARD, io.files.getValue("card.rc"))
    }

    test("match says where each group is") {
      val program = "BEGIN { match(\"k=v\", /(.)=(.)/, m); print m[2], m[2, \"start\"] }"
      assertEquals("v 3", tool("rcawk", program).text)
    }

    for ((begin, read) in
      listOf(
        "" to "a b",
        "delete ARGV[1]" to "b",
        "ARGV[1] = \"\"" to "b",
        "ARGC = 2" to "a",
        "ARGV[2] = \"c\"" to "a c",
        "ARGV[ARGC++] = \"c\"" to "a b c",
        "ARGC = 1" to "-",
      )) {
      test("what is read after BEGIN { $begin }") {
        val io = FakeIo("a" to CARD, "b" to CARD, "c" to CARD, input = CARD)
        val program = "BEGIN { $begin } FNR == 1 { printf \"%s \", FILENAME }"
        assertEquals(0, run("rcawk", listOf(program, "a", "b"), io), io.errors.value)
        assertEquals(read, io.output.decodeToString().trim())
      }
    }

    for ((separator, length) in listOf(":" to 4, "\\n" to 3, "" to 3, "xx" to 4)) {
      test("the last record's newline where RS is '$separator'") {
        val io = FakeIo("in" to "abc\n".encodeToByteArray())
        val program = "BEGIN { RS = \"$separator\"; getline s < \"in\"; print length(s) }"
        assertEquals(0, run("rcawk", listOf(program), io), io.errors.value)
        assertEquals("$length", io.output.decodeToString().trim())
      }
    }

    test("a separator that matches nothing separates nothing") {
      val io = FakeIo("in" to "ab\ncxxd\n".encodeToByteArray())
      val program = "BEGIN { RS = \"x*\"; while ((getline s < \"in\") > 0) print ++n, s }"
      assertEquals(0, run("rcawk", listOf(program), io), io.errors.value)
      assertEquals("1 ab\nc\n2 d\n\n", io.output.decodeToString())
    }

    test("a value is found by the name an app binds it by") {
      val filled =
        ok(
          "rcawk",
          "-w",
          "op == \"TextData\" && name(id) == \"USER:title\" { text = \"Hi\" }",
          input = CARD,
        )
      assertEquals(1, texts(filled.bytes).count { it == "Hi" })
    }

    test("getline goes on to the next operation, and the next document") {
      val io = FakeIo("a.rc" to CARD, "b.rc" to CARD)
      val program =
        "BEGIN { getline; print op; while ((getline) > 0) n++; print n, NR, FNR, FILENAME }"
      assertEquals(0, run("rcawk", listOf(program, "a.rc", "b.rc"), io), io.errors.value)
      assertEquals("Header\n19 20 10 b.rc\n", io.output.decodeToString())
    }

    test("exit leaves the rest of a document as it was") {
      val edited = ok("rcawk", "-w", "op == \"TextData\" { text = \"Hi\"; exit }", input = CARD)
      assertEquals(listOf("Hi", "World, hello"), texts(edited.bytes))
    }

    // The last operation is END's too, unless it was dropped; CARD's last text is in line 8.
    val ends =
      listOf(
        "NR == 8 { exit } END { text = \"last\" }" to listOf("Hello", "last"),
        "NR == 8 { exit } END { \$0 = \"TextData id=44 text=\\\"last\\\"\" }" to
          listOf("Hello", "last"),
        "NR == 8 { drop } END { print op }" to listOf("Hello"),
        "BEGIN { exit } END { x = 1 }" to listOf("Hello", "World, hello"),
      )
    for ((program, expected) in ends) {
      test("-i $program") {
        val io = FakeIo("card.rc" to CARD)
        assertEquals(0, run("rcawk", listOf("-i", program, "card.rc"), io), io.errors.value)
        assertEquals(expected, texts(io.files.getValue("card.rc")))
      }
    }

    test("an operation that was dropped stays so when END sets it") {
      val program = "op == \"BoxLayout\" { drop } END { componentId = 5 }"
      val rest = ok("rcawk", "-w", program, input = CARD)
      assertEquals(6, ok("rccat", input = rest.bytes).lines.size)
    }

    test("fflush gives a command what was printed to it so far") {
      val io = FakeIo("card.rc" to CARD)
      io.shells += listOf("")
      val program =
        "BEGIN { print \"a\" | \"c\"; print \"b\" | \"c\"; fflush(\"c\"); print \"d\" | \"c\" }"
      assertEquals(0, run("rcawk", listOf(program, "card.rc"), io), io.errors.value)
      assertEquals(listOf("a\nb\n", "d\n"), io.fed)
    }

    test("a command reads what is printed to it, and prints what getline reads") {
      val io = FakeIo("card.rc" to CARD)
      io.shells += listOf("today\n", "")
      val program = "BEGIN { \"date\" | getline d } op == \"TextData\" { print d, text | \"sort\" }"
      assertEquals(0, run("rcawk", listOf(program, "card.rc"), io), io.errors.value)
      assertEquals(listOf("today Hello\ntoday World, hello\n"), io.shellInputs)
    }

    for ((separator, records) in
      listOf("\\n" to "né|ää", "[|\\n]+" to "né|ää", "" to "né\nää", "ä" to "né\n||\n")) {
      test("getline reads a command's records as they come, with RS \"$separator\"") {
        val io = FakeIo("card.rc" to CARD)
        io.shells += "né\nää\n"
        val program =
          "BEGIN { RS = \"$separator\"; while ((\"c\" | getline r) > 0) all = all (n++ ? \"|\" : \"\") r; printf \"%s\", all }"
        assertEquals(0, run("rcawk", listOf(program, "card.rc"), io), io.errors.value)
        assertEquals(records, io.output.decodeToString())
      }
    }

    test("substr drops the fractions, as gawk's") {
      val program = "BEGIN { print substr(\"abcdef\", 1.9, 2.9), substr(\"abcdef\", 1.4, 1.6) }"
      assertEquals("ab a", ok("rcawk", program, input = CARD).text)
    }

    test("-v sets a variable first") {
      assertEquals("7", ok("rcawk", "-v", "n=3", "BEGIN { print n + 4 }", input = CARD).text)
    }
  }

  testSuite("rcedit") {
    test("-e puts in what the document takes from elsewhere, as rcinfo names it") {
      val outside =
        document(
          """{"op":"BitmapData","imageId":42,"width":4,"height":4,"type":1,"encoding":1,"data":"aHR0cDovL2EvYi5wbmc="}""",
          """{"op":"TextData","id":43,"text":"google:Lobster"}""",
          """{"op":"TextData","id":44,"text":"Hello"}""",
          """{"op":"CoreText","textId":44,"properties":[{"kind":"IntValue","id":8,"value":43}]}""",
        )
      assertEquals(listOf("image http://a/b.png", "font google:Lobster"), elsewhere(outside))

      val program = """data == "http://a/b.png" { encoding = 2; data = "file:///b.png" }"""
      val moved = ok("rcawk", "-w", program, input = outside).bytes
      assertEquals("image file:///b.png", elsewhere(moved).first())

      val io = FakeIo("a.rc" to outside, "b.png" to byteArrayOf(1), "l.ttf" to byteArrayOf(2))
      val names = listOf("-e", "http://a/b.png=b.png", "-e", "google:Lobster=l.ttf")
      assertEquals(0, run("rcedit", names + listOf("-i", "embed", "a.rc"), io), io.errors.value)
      assertEquals(emptyList(), elsewhere(io.files.getValue("a.rc")))
      assertEquals(2, run("rcedit", listOf("-e", "Inter=l.ttf", "embed", "a.rc"), io))

      val local = FakeIo("a.rc" to moved, "b.png" to byteArrayOf(1))
      val file = listOf("-e", "file:///b.png=b.png", "-i", "embed", "a.rc")
      assertEquals(0, run("rcedit", file, local), local.errors.value)
      assertEquals(listOf("font google:Lobster"), elsewhere(local.files.getValue("a.rc")))
    }

    test("a background is drawn by a canvas behind its component, in a box of its size") {
      val lines = shown(ok("rcedit", "backgrounds", input = painted()).bytes)
      val canvas = lines.indexOfFirst { it.startsWith("CanvasLayout") }
      val component = lines.indexOfFirst { it.startsWith("BoxLayout componentId=-3") }
      val box = lines.indexOfFirst { it.startsWith("BoxLayout") }
      assertEquals(true, box < canvas && canvas < component, lines.joinToString("\n"))
      val boxId = lines[box].substringAfter("componentId=").substringBefore(' ')
      assertEquals("WidthModifier type=0 value=40", lines[box + 1])
      assertContains(lines, "ComponentValue type=0 componentId=$boxId valueId=42")
      assertEquals(true, lines.indexOfFirst { it.startsWith("PaddingModifier") } > component)
      assertEquals(false, lines.any { "DrawContent" in it })
    }

    val save = """{"op":"MatrixSave"}"""
    val clip = """{"op":"ClipRect","first":0,"second":0,"third":9,"fourth":9}"""
    val restore = """{"op":"MatrixRestore"}"""
    for ((how, drawing) in
      listOf(
        "a clip" to arrayOf(save, clip, DRAW_CONTENT, restore),
        "a clip that nothing ends" to arrayOf(clip, DRAW_CONTENT),
      )) {
      test("content that is drawn in $how stays there, and is no widget's") {
        val around = painted(*drawing)
        assertContentEquals(around, ok("rcedit", "backgrounds", input = around).bytes)
        val ran = tool("rcedit", "appwidget36", input = around)
        assertEquals(1, ran.status)
        assertContains(ran.error, "recursive-draw-content")
      }
    }

    test("a clip that ends before the content is no matter") {
      val around = painted(save, clip, DRAW_RECT, restore, DRAW_CONTENT, DRAW_RECT)
      val lines = shown(ok("rcedit", "backgrounds", input = around).bytes)
      assertEquals(false, "DrawContent" in lines)
      assertEquals(2, lines.count { it.startsWith("CanvasLayout") })
    }

    val theme =
      """{"op":"ColorTheme","outId":43,"colorGroupId":0,"lightModeIndex":0,"darkModeIndex":0,"lightModeFallback":-65536,"darkModeFallback":-16711936}"""
    val touch =
      """{"op":"TouchExpression","id":45,"defaultValue":1,"min":0,"max":1,"velocityId":0,"touchEffects":0,"expression":["@13"],"stopMode":0,"stopSpec":[],"easingSpec":[]}"""
    // From red to green by the value 45, whose id is in the bits of a float.
    val between =
      """{"op":"ColorExpression","outId":43,"modeAndAlpha":0,"first":-65536,"second":-16711936,"third":-8388563}"""
    // A box that ends in the dark theme's part, and then a color for both.
    val box =
      """{"op":"BoxLayout","componentId":-9,"animationId":-1,"horizontalPositioning":2,"verticalPositioning":2}"""
    val dark = """{"op":"Theme","theme":-2}"""
    val end = """{"op":"ContainerEnd"}"""
    val same =
      """{"op":"ColorExpression","outId":43,"modeAndAlpha":0,"first":-65536,"second":-65536,"third":0}"""
    for ((name, colored, option, color) in
      listOf(
        FirstColor("the theme's, light", painting(theme), "light", "red=1 green=0"),
        FirstColor("the theme's, dark", painting(theme), "dark", "red=0 green=1"),
        FirstColor(
          "what comes after a themed box",
          painting(box, dark, end, same),
          "light",
          "red=1 green=0",
        ),
        FirstColor("what a touch changes", painting(touch, between), "light", "red=0 green=1"),
      )) {
      test("the first color of $name is written in the background") {
        val lines = shown(tool("rcedit", "-t", option, "colors", input = colored).bytes)
        val background = lines.single { it.startsWith("BackgroundModifier") }
        assertContains(background, "$color blue=0 alpha=1")
      }
    }

    test("a widget's sizes come after the layout, and its values before it") {
      val ran = tool("rcedit", "appwidget36", input = painted())
      assertEquals(0, ran.status, ran.error)
      assertEquals("ComponentValue", shown(ran.bytes).last().substringBefore(' '))
      val card = shown(tool("rcedit", "appwidget36", input = CARD).bytes)
      assertEquals(
        true,
        card.indexOfFirst { "World" in it } < card.indexOf("RootLayout componentId=-2"),
      )
      assertEquals(false, card.any { "NamedVariable" in it })
    }

    test("the square root of a size is kept above zero, once") {
      val root =
        document(
          """{"op":"FloatExpression","id":42,"expression":["@5",":sqrt"],"animation":null}""",
        )
      val once = ok("rcedit", "roots", input = root).bytes
      assertContains(shown(once)[1], """["@5",0,":max",":sqrt"]""")
      assertContentEquals(once, ok("rcedit", "roots", input = once).bytes)
    }

    test("strip drops what is only for whoever debugs it") {
      val noted = document("""{"op":"Remark","text":"made by hand"}""")
      assertEquals(1, shown(ok("rcedit", "strip", input = noted).bytes).size)
    }

    test("-i edits each file, and more than one needs it") {
      val io = FakeIo("a.rc" to CARD, "b.rc" to CARD)
      assertEquals(2, run("rcedit", listOf("optimize", "a.rc", "b.rc"), io))
      assertEquals(0, run("rcedit", listOf("-i", "optimize", "a.rc", "b.rc"), io), io.errors.value)
      assertTrue(io.files.getValue("b.rc").size < CARD.size)
      assertContentEquals(io.files.getValue("a.rc"), io.files.getValue("b.rc"))
    }

    test("an edit or a theme that is not there is a mistake") {
      assertEquals(2, tool("rcedit", "everything", input = CARD).status)
      assertEquals(2, tool("rcedit", "-t", "sepia", "appwidget36", input = CARD).status)
      assertEquals(2, tool("rcedit", "wear,appwidget36", input = CARD).status)
    }
  }
}
