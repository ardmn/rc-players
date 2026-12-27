package ee.schimke.composeai.rctools

import de.infix.testBalloon.framework.core.testSuite
import kotlin.test.assertContains
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals

private fun texts(document: ByteArray): List<String> =
  ok("rcawk", "text { print text }", input = document).lines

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
}
