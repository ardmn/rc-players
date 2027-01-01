package ee.schimke.composeai.rctools

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage
import ee.schimke.composeai.rcplayer.editstream.RcWireIndex
import kotlin.test.assertContains
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertTrue

val DocumentToolsTest by testSuite {
  test("rcinfo and rclint tell documents, recordings and anything else apart") {
    val files =
      mapOf(
        "card" to CARD,
        "demo" to SESSION,
        "cut" to CARD.copyOf(CARD.size - 3),
        "page" to "<html>".encodeToByteArray(),
      )
    assertEquals(
      listOf(
        "card: Remote Compose document 1.1.0, 200x100, 9 operations, 1 named value, profiles 512, " +
          "${CARD.size} bytes",
        "demo: Remote Compose stream recording, 1 document, 3 versions, 0.200 s",
      ),
      ok("rcinfo", "-s", "card", "demo", files = files).lines,
    )
    val ran = tool("rclint", "card", "demo", "cut", "page", "none", files = files)
    assertEquals(1, ran.status)
    assertEquals(
      listOf("cut:1: unreadable", "page:1: unreadable", "none:1: unreadable"),
      ran.lines.map { it.substringBeforeLast(": ").split(": ").take(2).joinToString(": ") },
    )
  }

  test("rcinfo says what a document needs, and what a host can set and hear") {
    val document =
      document(
        """{"op":"NamedVariable","id":42,"type":0,"name":"USER:title"}""",
        """{"op":"TextData","id":42,"text":"Hello"}""",
        """{"op":"TextData","id":43,"text":"open"}""",
        """{"op":"RootLayout","componentId":-2}""",
        """{"op":"BoxLayout","componentId":-3,"animationId":-1,"horizontalPositioning":2,"verticalPositioning":2}""",
        """{"op":"ClickModifier"}""",
        """{"op":"HostNamedAction","nameTextId":43,"value":{"kind":"TextValue","valueId":42}}""",
        """{"op":"HostAction","actionId":7}""",
        """{"op":"ContainerEnd"}""",
        """{"op":"ContainerEnd"}""",
        """{"op":"ContainerEnd"}""",
      )
    val lines = ok("rcinfo", input = document).lines
    val facts =
      listOf(
        "header version \"1.1.0\" (API level 7)",
        "needs 6",
        "player androidx yes",
        "operation ContainerEnd 3 6",
        "variable USER:title text \"Hello\"",
        "action \"open\" text \"Hello\"",
        "action 7 id",
      )
    assertEquals(facts, facts.filter { it in lines })
    assertContains(lines.first { it.startsWith("player appwidget36") }, "no ")
  }

  test("rccat indents what is inside a container, and says what an id holds") {
    val lines = ok("rccat", "-n", input = CARD).lines
    assertEquals("""    3  TextData id=42 text="Hello"  ; 42: USER:title""", lines[2])
    assertEquals("""    8      TextData id=44 text="World, hello"""", lines[7])
    assertEquals("   10  ContainerEnd", lines[9])
  }

  test("rccat -r makes the document that its text says") {
    val text = ok("rccat", "-qa", input = CARD).bytes
    assertContentEquals(CARD, ok("rccat", "-r", input = text).bytes)
    // Notes and blank lines are for the reader.
    val noted = ok("rccat", input = CARD).text.replace("\n", "\n\n")
    assertContentEquals(CARD, ok("rccat", "-r", input = noted.encodeToByteArray()).bytes)
  }

  // Text that is no document, and what is said of it.
  for ((text, problem) in
    listOf(
      "" to "starts with its header",
      "TextData id=42 text=\"a\"" to "starts with its header",
      "HEADER\nTextData id=42 text=\"a" to "a closing \"",
      "HEADER\nTextData id 42" to "NAME=VALUE expected",
      "HEADER\nBitmap id=42" to "line 2 of the result: Bitmap: No operation is called Bitmap",
      "HEADER\nBinaryData id=42 data=<9 bytes>" to "rccat -a prints them",
    )) {
    test("rccat -r refuses ${text.lines().last().ifEmpty { "nothing" }}") {
      val header = ok("rccat", "-q", input = CARD).lines[0]
      val ran = tool("rccat", "-r", input = text.replace("HEADER", header).encodeToByteArray())
      assertEquals(2, ran.status)
      assertContains(ran.error, problem)
    }
  }

  test("rccat follows a stream, and counts it") {
    val lines = ok("rccat", "-v", input = SESSION).lines
    assertEquals(1, lines.count { " Document " in it })
    assertEquals(2, lines.count { " Changeset " in it })
    assertContains(lines.joinToString("\n"), "text: added \"Hi\"; removed \"Hello\"")
    assertContains(lines.last(), "3 versions")
    assertContains(tool("rccat", input = SESSION.copyOf(CARD.size / 2)).error, "cut off")
  }

  test("a stream is read however its bytes are cut") {
    val whole = RecordReader().take(SESSION).map { it.micros to it.payload.toList() }
    val reader = RecordReader()
    val pieces = SESSION.toList().chunked(3).flatMap { reader.take(it.toByteArray()) }
    assertEquals(whole, pieces.map { it.micros to it.payload.toList() })
    assertEquals(true, reader.finished)
  }

  test("operators in an expression are named, and are no ids") {
    val sum =
      document("""{"op":"FloatExpression","id":42,"expression":["@5",2,":mul"],"animation":null}""")
    assertContains(ok("rccat", input = sum).text, """["@5",2,":mul"]""")
    assertEquals(emptyList(), ok("rclint", input = sum).lines)
  }

  testSuite("a patch") {
    val files by lazy {
      mapOf("old.rc" to CARD, "hi.rc" to HI, "bye.rc" to BYE, "s.rcrec" to SESSION)
    }

    test("from rcdiff makes the new document, and only from the old one") {
      val patch = tool("rcdiff", "-b", "old.rc", "hi.rc", files = files)
      assertEquals(1, patch.status)
      assertTrue(patch.bytes.size < HI.size / 2, "${patch.bytes.size} of ${HI.size}")
      assertContentEquals(HI, ok("rcpatch", "old.rc", input = patch.bytes, files = files).bytes)
      assertContains(
        tool("rcpatch", "hi.rc", input = patch.bytes, files = files).error,
        "already has this patch",
      )
      assertContains(
        tool("rcpatch", "bye.rc", input = patch.bytes, files = files).error,
        "the patch is for version",
      )
      assertContains(ok("rccat", input = patch.bytes).text, "Changeset")
      val instructions = ok("rccat", "-x", input = patch.bytes).lines
      assertTrue(instructions.size > ok("rccat", input = patch.bytes).lines.size)
    }

    for (old in listOf("old.rc", "hi.rc")) {
      test("through several versions starts from $old") {
        val patch = tool("rcdiff", "-b", "old.rc", "hi.rc", "bye.rc", files = files).bytes
        assertContentEquals(BYE, ok("rcpatch", old, input = patch, files = files).bytes)
      }

      test("may be a recorded stream, of which it takes what came after $old") {
        assertContentEquals(BYE, ok("rcpatch", old, "s.rcrec", files = files).bytes)
      }
    }

    // After the version held, a whole document that is cut short, or is not the one it is said to
    // be.
    for ((damage, bytes) in
      listOf("cut short" to { HI.copyOf(HI.size - 3) }, "another version" to { BYE })) {
      test("with a whole document that is $damage changes nothing") {
        val old = RcStreamMessage.Document(1, RcWireIndex.of(CARD).contentHash64, CARD)
        val new = RcStreamMessage.Document(2, RcWireIndex.of(HI).contentHash64, bytes())
        val stream = recordingOf(listOf(old.encode(), new.encode()))
        val io = FakeIo("old.rc" to CARD, "s.rcrec" to stream)
        assertEquals(2, run("rcpatch", listOf("-i", "old.rc", "s.rcrec"), io))
        assertContains(io.errors.value, "the patch is damaged")
        assertContentEquals(CARD, io.files["old.rc"])
      }
    }

    test("may be a single changeset, as a socket's frame holds it") {
      val patch = tool("rcdiff", "-b", "old.rc", "hi.rc", files = files).bytes
      val frame = RecordReader().take(patch).single().payload
      assertContentEquals(HI, ok("rcpatch", "old.rc", input = frame, files = files).bytes)
    }

    test("-i brings the file itself up to date") {
      val io = FakeIo("old.rc" to CARD, "s.rcrec" to SESSION)
      assertEquals(0, run("rcpatch", listOf("-i", "old.rc", "s.rcrec"), io))
      assertContentEquals(BYE, io.files["old.rc"])
    }

    test("is empty between two that are the same") {
      assertEquals(0, tool("rcdiff", "-b", "old.rc", "old.rc", files = files).status)
      assertEquals(0, tool("rcdiff", "old.rc", "old.rc", files = files).status)
    }
  }

  // Of the recording's three versions, a tenth of a second apart, each name and the one it is.
  for ((name, text) in
    listOf(
      "s.rcrec" to "Bye",
      "s.rcrec@0" to "Hello",
      "s.rcrec@0.15" to "Hi",
      "s.rcrec#1@0" to "Hello",
    )) {
    test("$name is the version that says $text") {
      val io = FakeIo("s.rcrec" to SESSION)
      assertContains(ok("rccat", input = io.version(name)).text, "text=\"$text\"")
    }
  }

  test("rclint reports what a player lacks, and an id that nothing defines") {
    assertEquals(emptyList(), ok("rclint", input = CARD).lines)
    val ran = tool("rclint", "-p", "appwidget36", input = CARD)
    assertEquals(1, ran.status)
    assertContains(ran.lines.first(), "-:1: header-api-level:")
    val broken = document("""{"op":"DrawRect","first":0,"second":0,"third":"@77","fourth":"@5"}""")
    assertEquals(
      listOf("-:2: undefined-id: DrawRect reads 77, which nothing defines"),
      tool("rclint", input = broken).lines,
    )
  }

  test("binary is not written to a terminal") {
    val io = FakeIo("card.rc" to CARD, "s.rcrec" to SESSION, terminal = true)
    assertEquals(2, run("rcpatch", listOf("card.rc", "s.rcrec"), io))
    assertEquals(0, io.output.size)
  }

  test("a tool is found by the name it is called by") {
    val io = FakeIo("card.rc" to CARD)
    assertEquals(0, run("/usr/bin/rcinfo", listOf("card.rc"), io))
    assertContains(io.output.decodeToString(), "card.rc: Remote Compose document")
    assertEquals(2, run("rctools", listOf("rcnothing"), FakeIo()))
  }

  for (tool in TOOLS) {
    test("${tool.name} --help shows how it is used") {
      val lines = ok(tool.name, "--help").lines
      assertContains(lines[2], "usage: ${tool.name}")
      for (line in lines) assertTrue(line.length <= 100, line)
    }
  }
}
