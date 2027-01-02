package ee.schimke.composeai.rcexpansion

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcExtendedOpcode
import ee.schimke.composeai.rcplayer.protocol.RcExtensionBody
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcIdOperation
import ee.schimke.composeai.rcplayer.protocol.RcMacroDefine
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcOperationCodec
import ee.schimke.composeai.rcplayer.protocol.RcOperationSpec
import ee.schimke.composeai.rcplayer.protocol.RcPathData
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextMerge
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcWireExtensions
import ee.schimke.composeai.rcplayer.protocol.RcWireLimits
import ee.schimke.composeai.rcplayer.protocol.RcWireReader
import ee.schimke.composeai.rcplayer.protocol.RcWireWriter
import ee.schimke.composeai.rcplayer.runtime.RcLinkException
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNotEquals
import kotlin.test.assertNull
import kotlin.test.assertSame
import kotlin.test.assertTrue

private const val EXTENSION = "com.example.rows"

private val End = RcNoArg(RcOpcodes.CONTAINER_END)

/** A container whose body has [itemId] as its own. */
private data class Rows(val itemId: Int) : RcExtensionOperation {
  override val extensionId
    get() = EXTENSION

  override val codec
    get() = RowsCodec

  override val opcode
    get() = codec.spec.opcode

  override val declaredIds
    get() = setOf(itemId)

  override val opensContainer
    get() = true

  override fun expand(body: RcExtensionBody) = body.play()
}

private object RowsCodec : RcOperationCodec<Rows> {
  override val spec = RcOperationSpec(RcExtendedOpcode.of(0x5A5B, 1), "Rows")

  override fun decode(input: RcWireReader) = Rows(input.readDeclaredId("itemId"))

  override fun encode(output: RcWireWriter, value: Rows) = output.writeInt(value.itemId)
}

/** An operation that leaves its codec to its extension: it reads [textId]. */
private data class Bare(val textId: Int) : RcExtensionOperation {
  override val extensionId
    get() = BareExtension.id

  override val opcode
    get() = BareCodec.spec.opcode
}

private object BareCodec : RcOperationCodec<Bare> {
  override val spec = RcOperationSpec(RcExtendedOpcode.of(0x5A5C, 1), "Bare")

  override fun decode(input: RcWireReader) = Bare(input.readId("textId"))

  override fun encode(output: RcWireWriter, value: Bare) = output.writeInt(value.textId)
}

private object BareExtension : RcWireExtension {
  override val id = "com.example.bare"

  override val codecs
    get() = listOf(BareCodec)
}

private fun document(vararg operations: RcOperation) =
  RcDocument(
    RcHeader(RcVersion(1, 0, 0), legacyWidth = 20, legacyHeight = 20, modern = false),
    operations.toList(),
  )

/** A shared text, and one made of it and the row's. */
private val rows =
  document(RcTextData(42, "- "), Rows(43), RcTextMerge(44, 42, 43), End, RcTextData(50, "after"))

/** A shared text, and a container of [body] whose row is 46. */
private fun container(vararg body: RcOperation) =
  document(RcTextData(42, "- "), Rows(46), *body, End)

/** Version [index] of a document, with a merge of its own in a row that stays. */
private fun mergeVersion(index: Int) =
  document(RcTextData(42, "- "), Rows(43), RcTextMerge(100 + index, 42, 43), End)

/** Repeats each container for each of [names]. */
private fun repeating(names: () -> List<String>) =
  object : RcExtensionExpansion {
    override fun expand(operation: RcExtensionOperation, body: RcExpansionBody) {
      val item = (operation as Rows).itemId
      for (name in names()) {
        body.repeat(declarations = listOf(RcTextData(item, name)), key = name)
      }
    }
  }

private fun RcDocumentExpander.show(vararg names: String): List<RcOperation> =
  expand(mapOf(EXTENSION to repeating { names.toList() })).operations

private fun List<RcOperation>.merges() = filterIsInstance<RcTextMerge>()

/** What each [RcTextMerge] reads. */
private fun List<RcOperation>.merged(): List<String> {
  val texts = filterIsInstance<RcTextData>().associate { it.id to it.text }
  return merges().map { texts.getValue(it.leftId) + texts.getValue(it.rightId) }
}

/** Expands `Rows` with [expand]. */
private fun expanding(expand: (RcExpansionBody) -> Unit): List<RcOperation> =
  RcDocumentExpander(rows)
    .expand(
      mapOf(
        EXTENSION to
          object : RcExtensionExpansion {
            override fun expand(operation: RcExtensionOperation, body: RcExpansionBody) =
              expand(body)
          },
      ),
    )
    .operations

/** Shows [names], each also declaring a [Bare], and has [visited] hold the operations visited. */
private fun RcDocumentExpander.showBare(
  visited: MutableList<RcExtensionOperation>,
  vararg names: String,
): List<RcOperation> {
  visited.clear()
  val declaring =
    object : RcExtensionExpansion {
      override fun expand(operation: RcExtensionOperation, body: RcExpansionBody) {
        val item = (operation as Rows).itemId
        for (name in names) {
          body.repeat(declarations = listOf(RcTextData(item, name), Bare(item)), key = name[0])
        }
      }
    }
  val visiting =
    object : RcExtensionExpansion {
      override fun visit(operation: RcExtensionOperation) {
        visited += operation
      }

      override fun expand(operation: RcExtensionOperation, body: RcExpansionBody) = body.play()
    }
  return expand(mapOf(EXTENSION to declaring, BareExtension.id to visiting)).operations
}

/** Repeats the container once, with [declarations]. */
private fun RcDocumentExpander.declaring(declarations: List<RcOperation>): List<RcOperation> =
  expand(
      mapOf(
        EXTENSION to
          object : RcExtensionExpansion {
            override fun expand(operation: RcExtensionOperation, body: RcExpansionBody) =
              body.repeat(declarations = declarations)
          },
      ),
    )
    .operations

val RcDocumentExpanderTest by testSuite {
  test("copies take the container's place, each with its own ids and what it declares") {
    val made = RcDocumentExpander(rows).show("a", "b")
    assertEquals(listOf("- a", "- b"), made.merged())
    assertEquals(2, made.merges().map { it.outId }.toSet().size)
    assertEquals(rows.operations.first(), made.first())
    assertEquals(rows.operations.last(), made.last())
    assertEquals(6, made.size)
  }

  test("each copy has its own path, and draws that") {
    val path = RcPathData(1 shl 24 or 44, listOf(RcFloatWord.literal(1f)))
    val expander =
      RcDocumentExpander(document(Rows(43), path, RcIdOperation(RcOpcodes.DRAW_PATH, 44), End))
    val shown = expander.show("a", "b")
    val paths = shown.filterIsInstance<RcPathData>()
    assertEquals(2, paths.map { it.id }.distinct().size)
    assertEquals(listOf(1, 1), paths.map { it.winding })
    assertEquals(paths.map { it.id }, shown.filterIsInstance<RcIdOperation>().map { it.id })
  }

  test("a copy keeps its ids by its key, whatever its place") {
    val expander = RcDocumentExpander(rows)
    val before = expander.show("a", "b").merges()
    val after = expander.show("c", "b", "a")
    assertEquals(listOf("- c", "- b", "- a"), after.merged())
    assertEquals(before, listOf(after.merges()[2], after.merges()[1]))
  }

  test("a copy that didn't change is the same operations, and what it declares is visited again") {
    val visited = ArrayList<RcExtensionOperation>()
    val expander = RcDocumentExpander(rows, extensions = RcWireExtensions(BareExtension))
    val before = expander.showBare(visited, "a", "b")
    val first = visited.toList()
    val after = expander.showBare(visited, "a", "b2")
    assertEquals(first, visited)
    assertEquals(listOf("- a", "- b2"), after.merged())
    assertEquals(before.merges(), after.merges())
    // The first copy: its text, its `Bare` and its body, after the document's own text.
    for (i in 1..3) assertSame(before[i], after[i])
  }

  test("a list of declarations that is changed and given again is read again") {
    val declarations = mutableListOf<RcOperation>(RcTextData(43, "a"))
    val expander = RcDocumentExpander(rows)
    assertEquals(listOf("- a"), expander.declaring(declarations).merged())
    declarations[0] = RcTextData(43, "b")
    assertEquals(listOf("- b"), expander.declaring(declarations).merged())
  }

  test("ids of a copy that went are given out again, but not in the same pass") {
    val expander = RcDocumentExpander(rows)
    val a = expander.show("a").merges().single()
    val b = expander.show("b").merges().single()
    assertNotEquals(a.outId, b.outId)
    assertEquals(a, expander.show("b", "c").merges().last())
  }

  test("a copy keeps its ids by its key when the document changes as well") {
    val first = RcDocumentExpander(rows)
    val before = first.show("a", "b").merges()
    // A text declared ahead moves every id the document had, and one takes a copy's.
    val taken = before[1].outId
    val changed =
      document(
        RcTextData(42, "new"),
        RcTextData(43, "- "),
        Rows(44),
        RcTextData(60, "in row"),
        RcTextMerge(45, 43, 44),
        End,
        RcTextData(51, "after"),
        RcTextData(taken, "taken"),
      )
    val second = first.next(changed) { it + 1 }
    val after = second.show("c", "b", "a")
    assertEquals(listOf("- c", "- b", "- a"), after.merged())
    assertEquals(
      before.map { second.movedIds[it.outId] },
      listOf(after.merges()[2].outId, after.merges()[1].outId),
    )
    assertEquals(before[0].outId, after.merges()[2].outId)
    val declared = after.mapNotNull { (it as? RcTextData)?.id ?: (it as? RcTextMerge)?.outId }
    assertEquals(declared.size, declared.toSet().size, "each id is declared once")
    assertEquals(43, second.movedIds[42])
  }

  test("an operation that goes from a body leaves its id to none of those after it") {
    val first = RcDocumentExpander(container(RcTextData(47, "in row"), RcTextMerge(48, 42, 46)))
    val before = first.show("a", "b").merges()
    // The merge takes the id of the text that went, which itself moves as the id below it does.
    val second = first.next(container(RcTextMerge(47, 42, 46))) { if (it >= 48) it - 1 else it }
    assertEquals(before.map { it.outId }, second.show("a", "b").merges().map { it.outId })
  }

  test("ids of what a changing document's body no longer declares are given out again") {
    var expander = RcDocumentExpander(mergeVersion(0))
    val used =
      List(12) { index ->
        if (index > 0) expander = expander.next(mergeVersion(index)) { it }
        expander.show("a").merges().single().outId
      }
    assertTrue(used.toSet().size <= 3, "$used")
  }

  test("a body that is no longer placed gives up the copies made in it") {
    val nested =
      document(
        RcTextData(42, "- "),
        Rows(43),
        Rows(44),
        RcTextMerge(45, 42, 44),
        End,
        End,
        Rows(46),
        RcTextMerge(47, 42, 46),
        End,
      )
    val expander = RcDocumentExpander(nested)
    fun show(placed: Boolean, after: Boolean) =
      expander
        .expand(
          mapOf(
            EXTENSION to
              object : RcExtensionExpansion {
                override fun expand(operation: RcExtensionOperation, body: RcExpansionBody) {
                  val item = (operation as Rows).itemId
                  if (item == 43) {
                    if (placed) body.play()
                  } else if (item != 46 || after) {
                    body.repeat(declarations = listOf(RcTextData(item, "a")), key = "a")
                  }
                }
              },
          ),
        )
        .operations
        .merges()
    val inner = show(placed = true, after = false).single()
    assertEquals(emptyList(), show(placed = false, after = false))
    assertEquals(inner, show(placed = false, after = true).single())
  }

  test("copies in copies keep their ids when the document changes as well") {
    val nested = document(Rows(43), Rows(44), RcTextMerge(45, 43, 44), End, End)
    val first = RcDocumentExpander(nested)
    val before = first.show("a", "b")
    val changed =
      document(
        Rows(60),
        End,
        Rows(43),
        RcTextData(70, "x"),
        Rows(44),
        RcTextMerge(45, 43, 44),
        End,
        End,
      )
    val second = first.next(changed) { it }
    assertEquals(
      before.merged().zip(before.merges().map { it.outId }).toMap(),
      second.show("b", "a").let { it.merged().zip(it.merges().map { m -> m.outId }).toMap() },
    )
  }

  test("a container in a copy is expanded in each, and keeps the copies it made there") {
    val nested =
      document(
        Rows(43),
        Rows(44),
        RcTextMerge(45, 43, 44),
        End,
        End,
      )
    val expander = RcDocumentExpander(nested)
    val before = expander.show("a", "b")
    assertEquals(listOf("aa", "ab", "ba", "bb"), before.merged())
    assertEquals(4, before.merges().map { it.outId }.toSet().size)
    val after = expander.show("b")
    assertEquals(listOf("bb"), after.merged())
    assertEquals(before.merges().last(), after.merges().single())
  }

  test("copies in a copy keep their ids when what the copy reads changes") {
    val nested =
      document(
        RcTextData(41, "1"),
        RcTextData(42, "2"),
        Rows(43),
        Rows(44),
        RcTextMerge(45, 43, 44),
        End,
        End,
      )
    val expander = RcDocumentExpander(nested)
    fun show(outer: Int): List<RcOperation> =
      expander
        .expand(
          mapOf(
            EXTENSION to
              object : RcExtensionExpansion {
                private var depth = 0

                override fun expand(operation: RcExtensionOperation, body: RcExpansionBody) {
                  val item = (operation as Rows).itemId
                  if (depth++ == 0) {
                    body.repeat(ids = mapOf(item to outer), key = "row")
                  } else {
                    for (name in listOf("a", "b")) {
                      body.repeat(declarations = listOf(RcTextData(item, name)), key = name)
                    }
                  }
                }
              },
          ),
        )
        .operations
    val before = show(41)
    assertEquals(listOf("1a", "1b"), before.merged())
    val after = show(42)
    assertEquals(listOf("2a", "2b"), after.merged())
    assertEquals(before.merges().map { it.outId }, after.merges().map { it.outId })
    assertEquals(before.merges().map { it.rightId }, after.merges().map { it.rightId })
  }

  test("a copy that no longer reads an id for its own declares one") {
    val expander = RcDocumentExpander(rows)
    fun show(shared: Boolean): List<RcOperation> =
      expander
        .expand(
          mapOf(
            EXTENSION to
              object : RcExtensionExpansion {
                override fun expand(operation: RcExtensionOperation, body: RcExpansionBody) =
                  if (shared) body.repeat(ids = mapOf(43 to 50), key = "row")
                  else body.repeat(declarations = listOf(RcTextData(43, "own")), key = "row")
              },
          ),
        )
        .operations
    val before = show(shared = true)
    assertEquals(listOf("- after"), before.merged())
    val own = show(shared = false)
    assertEquals(listOf("- own"), own.merged())
    assertEquals("after", own.filterIsInstance<RcTextData>().single { it.id == 50 }.text)
    assertEquals(before.merges().single().outId, own.merges().single().outId)
    assertEquals(before, show(shared = true))
  }

  test("a copy's body follows what is declared ahead of it, and only while it is") {
    val expander =
      RcDocumentExpander(
        document(RcTextData(45, "shared"), Rows(43), Rows(44), RcTextMerge(46, 44, 45), End, End),
      )
    fun show(local: Boolean): List<RcOperation> =
      expander
        .expand(
          mapOf(
            EXTENSION to
              object : RcExtensionExpansion {
                private var outer = true

                override fun expand(operation: RcExtensionOperation, body: RcExpansionBody) {
                  val declared = RcTextData((operation as Rows).itemId, "a ")
                  val own = if (outer && local) listOf(RcTextData(45, "local")) else emptyList()
                  outer = false
                  body.repeat(declarations = listOf(declared) + own, key = "row")
                }
              },
          ),
        )
        .operations
    val before = show(local = false)
    assertEquals(listOf("a shared"), before.merged())
    val after = show(local = true)
    assertEquals(listOf("a local"), after.merged())
    assertEquals(before.merges().single().outId, after.merges().single().outId)
    assertEquals(before, show(local = false))
    assertEquals(after, show(local = true))
  }

  test("a body can be placed once, with the ids it has") {
    assertEquals(rows.operations.filterNot { it is Rows || it == End }, expanding { it.play() })
    assertFailsWith<RcLinkException> {
      expanding {
        it.play()
        it.play()
      }
    }
  }

  test("a key names one copy") {
    assertFailsWith<RcLinkException> { RcDocumentExpander(rows).show("a", "a") }
  }

  test("a container of an extension with no expansion stays as it is") {
    assertEquals(rows.operations, RcDocumentExpander(rows).expand(emptyMap()).operations)
  }

  test("a container in a macro's definition stays as it is, and one after it is expanded") {
    val body =
      listOf(RcMacroDefine(70, listOf(43), ByteArray(0)), *rows.operations.toTypedArray(), End)
    val made =
      RcDocumentExpander(document(*body.toTypedArray(), *rows.operations.toTypedArray())).show("a")
    assertEquals(body, made.take(body.size))
    assertEquals(0, made.drop(body.size).count { it is Rows })
    assertEquals(listOf("- a"), made.drop(body.size).merged())
  }

  for (terminated in listOf(true, false)) {
    val form = if (terminated) "with an end of its own" else "with no end"
    test("a definition $form is part of the body it is in, and ends nothing") {
      val body = RcWireWriter()
      RcDocumentCodec.encodeOperation(body, RcTextData(80, "macro"))
      val definition = RcMacroDefine(70, emptyList(), body.toByteArray())
      val operations = buildList {
        add(RcTextData(42, "- "))
        add(Rows(43))
        add(definition)
        if (terminated) add(End)
        add(RcTextMerge(44, 42, 43))
        add(End)
      }
      val made = RcDocumentExpander(document(*operations.toTypedArray())).show("a", "b")
      assertEquals(listOf("- a", "- b"), made.merged())
      assertEquals(0, made.count { it == End })
    }
  }

  test("a body can name an id ahead of its declaration") {
    val document = document(Rows(43), RcTextMerge(44, 43, 45), RcTextData(45, "later"), End)
    val made = RcDocumentExpander(document).show("a", "b")
    val declared = made.filterIsInstance<RcTextData>().filter { it.text == "later" }
    assertEquals(2, declared.map { it.id }.toSet().size)
    assertEquals(declared.map { it.id }, made.merges().map { it.rightId })
  }

  test("what a copy declares can name an id its body declares") {
    val made =
      RcDocumentExpander(document(Rows(43), RcTextData(45, "body"), End))
        .expand(
          mapOf(
            EXTENSION to
              object : RcExtensionExpansion {
                override fun expand(operation: RcExtensionOperation, body: RcExpansionBody) {
                  repeat(2) { body.repeat(declarations = listOf(RcTextMerge(43, 45, 45))) }
                }
              },
          ),
        )
        .operations
    val declared = made.filterIsInstance<RcTextData>().map { it.id }
    assertEquals(2, declared.toSet().size)
    assertEquals(declared, made.merges().map { it.leftId })
  }

  test("an operation can leave its codec to its extension") {
    val document = document(RcTextData(42, "- "), Bare(42), Rows(43), Bare(43), End)
    val expander = RcDocumentExpander(document, extensions = RcWireExtensions(BareExtension))
    val made = expander.show("a", "b")
    val rows = made.filterIsInstance<RcTextData>().map { it.id }
    assertEquals(3, rows.toSet().size)
    assertEquals(rows, made.filterIsInstance<Bare>().map { it.textId })
    assertEquals(made, expander.next(document) { it }.show("a", "b"))
  }

  test("copies past the operation limit are refused, though their bodies are empty") {
    val expander = RcDocumentExpander(document(Rows(43), End), RcWireLimits(maxOperations = 10))
    fun repeated(times: Int) =
      expander.expand(
        mapOf(
          EXTENSION to
            object : RcExtensionExpansion {
              override fun expand(operation: RcExtensionOperation, body: RcExpansionBody) =
                repeat(times) { body.repeat() }
            },
        ),
      )
    assertEquals(emptyList(), repeated(10).operations)
    assertFailsWith<RcLinkException> { repeated(11) }
  }

  test("a rewriter says how each document it makes continues the last") {
    val names = mutableListOf("a", "b")
    val rewriter =
      RcExpansionRewriter(EXTENSION, RcWireExtensions(BareExtension)) { repeating { names } }
    val first = checkNotNull(rewriter.rewrite(rows, null))
    assertNull(first.moved)
    names.reverse()
    val second = checkNotNull(rewriter.rewrite(rows) { it })
    assertEquals(emptyMap(), second.moved)
    assertEquals(
      first.document.operations.merges().map { it.outId },
      second.document.operations.merges().map { it.outId }.reversed(),
    )
    // The document has another text ahead, so it numbers its ids one higher.
    val next =
      document(
        RcTextData(43, "- "),
        Rows(44),
        RcTextMerge(45, 43, 44),
        End,
        RcTextData(51, "after"),
      )
    val third = checkNotNull(rewriter.rewrite(next) { it + 1 })
    val moved = checkNotNull(third.moved)
    assertEquals(
      second.document.operations.merges().map { moved.getValue(it.outId) },
      third.document.operations.merges().map { it.outId },
    )
    assertNull(rewriter.rewrite(document(RcTextData(43, "- "))) { it })
    assertNull(checkNotNull(rewriter.rewrite(rows, null)).moved)
  }
}
