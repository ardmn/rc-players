package ee.schimke.composeai.rclowering

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rclowering.RcLoweringNote.Change
import ee.schimke.composeai.rcplayer.protocol.RcConditionalOperations
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcExtendedOpcode
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeaderProperty
import ee.schimke.composeai.rcplayer.protocol.RcHeaderValue
import ee.schimke.composeai.rcplayer.protocol.RcIdList
import ee.schimke.composeai.rcplayer.protocol.RcIncludeReferencedOperations
import ee.schimke.composeai.rcplayer.protocol.RcIntegerConstant
import ee.schimke.composeai.rcplayer.protocol.RcLoopOperation
import ee.schimke.composeai.rcplayer.protocol.RcMacroArgument
import ee.schimke.composeai.rcplayer.protocol.RcMacroBlock
import ee.schimke.composeai.rcplayer.protocol.RcMacroCall
import ee.schimke.composeai.rcplayer.protocol.RcMacroDefine
import ee.schimke.composeai.rcplayer.protocol.RcMacroForEach
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcOperationCodec
import ee.schimke.composeai.rcplayer.protocol.RcOperationSpec
import ee.schimke.composeai.rcplayer.protocol.RcPaintData
import ee.schimke.composeai.rcplayer.protocol.RcReferencedOperations
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextMerge
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWireExtension
import ee.schimke.composeai.rcplayer.protocol.RcWireExtensions
import ee.schimke.composeai.rcplayer.protocol.RcWireReader
import ee.schimke.composeai.rcplayer.protocol.RcWireWriter
import ee.schimke.composeai.rcplayer.runtime.RcDocumentLinker
import ee.schimke.composeai.rcplayer.runtime.RcLinkedNode
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertSame
import kotlin.test.assertTrue

/** Declares the text [outId], which is the text [nameId] with a greeting. */
private data class Greeting(val outId: Int, val nameId: Int) : RcExtensionOperation {
  override val extensionId: String
    get() = Greetings.id

  override val codec: RcOperationCodec<Greeting>
    get() = GreetingCodec

  override val opcode: Int
    get() = codec.spec.opcode

  override val declaredIds: Set<Int>
    get() = setOf(outId)
}

private object Greetings : RcWireExtension {
  override val id = "test.greetings"
  override val codecs = listOf(GreetingCodec)
}

private object GreetingCodec : RcOperationCodec<Greeting> {
  override val spec = RcOperationSpec(RcExtendedOpcode.of(0x7001, 1), "Greeting")

  override fun decode(input: RcWireReader) =
    Greeting(input.readDeclaredId("outId"), input.readId("nameId"))

  override fun encode(output: RcWireWriter, value: Greeting) {
    output.writeInt(value.outId)
    output.writeInt(value.nameId)
  }
}

/** Lowers a [Greeting] as [write] says. */
private fun lowering(write: RcLoweringScope.(Greeting) -> Unit) =
  object : RcExtensionLowering {
    override val extension = Greetings

    override fun lower(operation: RcExtensionOperation, scope: RcLoweringScope) =
      scope.write(operation as Greeting)
  }

/** The constant that the last [Greeting] of [document] has for a name, or null. */
private fun nameIn(document: RcDocument): String? {
  var text: String? = null
  document.lowerExtensions(listOf(lowering { text = constantText(it.nameId) }))
  return text
}

private fun document(vararg operations: RcOperation) =
  RcDocument(
    RcHeader(
      RcVersion(1, 1, 0),
      listOf(
        RcHeaderProperty(
          RcHeader.DOC_PROFILES,
          RcHeaderValue.IntValue(0x200 or RcExtendedOpcode.PROFILE_OEM),
        ),
      ),
    ),
    operations.toList(),
  )

private val RcDocument.profiles
  get() = header.properties.single().value

/** The body of a macro whose one parameter is 51. */
private val BODY = listOf<RcOperation>(Greeting(43, 51))

private const val END = RcOpcodes.CONTAINER_END
private const val LIST = 0x200000

private fun word(value: Float) = RcFloatWord.literal(value)

private val GREETING = lowering {
  emitText(it.outId, listOf(RcText.Literal("Hi "), RcText.Id(it.nameId)))
}

/** Macro [id] with its [body] in bytes. */
private fun inBytes(body: List<RcOperation>, id: Int = 50): Array<RcOperation> {
  val extensions = RcWireExtensions.of(body)
  val output = RcWireWriter()
  body.forEach { RcDocumentCodec.encodeOperation(output, it, extensions) }
  return arrayOf(RcMacroDefine(id, listOf(51), output.toByteArray()).with(extensions))
}

/** The ways to write macro 50 with [BODY]. */
private val MACROS =
  mapOf(
    "a macro's bytes" to inBytes(BODY).toList(),
    "a macro's bytes with an end" to inBytes(BODY).toList() + RcNoArg(END),
    "the operations after a macro" to
      listOf(RcMacroDefine(50, listOf(51), ByteArray(0))) + BODY + RcNoArg(END),
    "a macro that a macro calls" to
      listOf(
        *inBytes(BODY, id = 52),
        *inBytes(listOf(RcMacroCall(52, listOf(51)), RcNoArg(END))),
      ),
  )

/** An operation that nothing lowers. */
private data object Other : RcExtensionOperation, RcOperationCodec<Other>, RcWireExtension {
  override val id = "test.other"
  override val extensionId = id
  override val codecs = listOf(this)
  override val codec = this
  override val spec = RcOperationSpec(RcExtendedOpcode.of(0x7001, 2), "Other")
  override val opcode = spec.opcode

  override fun decode(input: RcWireReader) = this

  override fun encode(output: RcWireWriter, value: Other) = Unit
}

private val HELLO = document(RcTextData(42, "Ada"), Greeting(43, 42))

val RcExtensionLoweringTest by testSuite {
  test("what is written takes the operation's place, with its constants ahead of the document") {
    val lowered =
      HELLO.lowerExtensions(
          listOf(
            lowering { emitText(it.outId, listOf(RcText.Literal("Hi "), RcText.Id(it.nameId))) },
          ),
        )
        .document
    assertEquals(
      listOf("TextData", "TextData", "TextMerge"),
      lowered.operations.map { it::class.simpleName?.removePrefix("Rc") },
    )
    assertEquals("Hi ", (lowered.operations.first() as RcTextData).text)
    // The decoder that knows no extension reads it.
    assertEquals(
      lowered.operations,
      RcDocumentCodec.decode(RcDocumentCodec.encode(lowered)).operations,
    )
  }

  test("the header no longer says that there may be a vendor's operations") {
    val lowered = HELLO.lowerExtensions(listOf(lowering {})).document
    assertEquals(RcHeaderValue.IntValue(0x200), lowered.profiles)
  }

  test("a document without the extension is left as it is") {
    val plain = document(RcTextData(42, "Ada"))
    assertSame(plain, plain.lowerExtensions(listOf(lowering {})).document)
  }

  test("a note is there once, with the operation's name") {
    val twice = document(RcTextData(42, "Ada"), Greeting(43, 42), Greeting(44, 42))
    val notes =
      twice.lowerExtensions(listOf(lowering { note(Change.Removed, "no greeting") })).notes
    assertEquals(listOf(RcLoweringNote("Greeting", Change.Removed, "no greeting")), notes)
  }

  test("a new id is none that the document has") {
    val taken = document(RcTextData(9_999, "Ada"), RcTextData(9_998, "Eve"), Greeting(43, 9_999))
    taken.lowerExtensions(
      listOf(
        lowering {
          assertEquals(9_997, newId())
          assertEquals(9_996, newId())
        },
      ),
    )
  }

  test("a text that is only read is a constant") {
    assertEquals("Ada", nameIn(HELLO))
    val read = RcTextMerge(44, 42, 42)
    assertEquals("Ada", nameIn(document(RcTextData(42, "Ada"), read, Greeting(43, 42))))
  }
  val writers =
    mapOf(
      "the app sets by name" to RcNamedVariable(42, RcNamedVariable.STRING_TYPE, "USER:name"),
      "an expression sets" to RcTextMerge(42, 44, 44),
      "an extension sets" to Greeting(42, 44),
    )
  for ((what, writer) in writers) {
    test("a text that $what is not a constant") {
      val initial = listOf(RcTextData(44, "Eve"), RcTextData(42, "Ada"))
      assertNull(nameIn(document(*initial.toTypedArray(), writer, Greeting(43, 42))))
    }
  }

  test("values with the same name are copies of the first") {
    val twice = document(RcTextData(42, "Ada"), Greeting(43, 42), Greeting(44, 42))
    val lowered =
      twice.lowerExtensions(listOf(lowering { emitNamedInt(it.outId, "count", 7) })).document
    assertEquals(
      listOf(RcNamedVariable(43, RcNamedVariable.INT_TYPE, "USER:count")),
      lowered.operations.filterIsInstance<RcNamedVariable>(),
    )
    assertTrue(RcIntegerConstant(43, 7) in lowered.operations)
    assertTrue(lowered.operations.none { it is RcIntegerConstant && it.id == 44 })
  }

  for ((form, macro) in MACROS) {
    test("what is in $form is lowered there, and each call has its own") {
      val calls = listOf(42, 44).flatMap { listOf(RcMacroCall(50, listOf(it)), RcNoArg(END)) }
      val document =
        document(RcTextData(42, "Ada"), RcTextData(44, "Eve"), *(macro + calls).toTypedArray())
      val lowered = document.lowerExtensions(listOf(GREETING))
      assertEquals(RcHeaderValue.IntValue(0x200), lowered.document.profiles)
      // The decoder and the player that know no extension play it.
      val read = RcDocumentCodec.decode(RcDocumentCodec.encode(lowered.document))
      assertEquals(lowered.document.operations, read.operations)
      val played =
        RcDocumentLinker.link(read).operations.map {
          (it as RcLinkedNode.Operation).operation
        }
      val hi = played.filterIsInstance<RcTextData>().single { it.text == "Hi " }.id
      val merged = played.filterIsInstance<RcTextMerge>()
      assertEquals(listOf(hi to 42, hi to 44), merged.map { it.leftId to it.rightId })
      assertEquals(2, merged.map { it.outId }.distinct().size)
    }
  }

  test("what a macro is called with is not a constant in it") {
    assertNull(nameIn(document(RcTextData(42, "Ada"), RcTextData(51, "Eve"), *inBytes(BODY))))
  }

  test("a new id is none that is in a macro's body") {
    val taken = document(RcTextData(42, "Ada"), *inBytes(listOf(Greeting(9_999, 51))))
    taken.lowerExtensions(listOf(lowering { assertEquals(9_998, newId()) }))
  }

  test("a macro with an extension's operation that isn't lowered keeps it, and so the header") {
    val document = document(Greeting(43, 42), *inBytes(listOf(Other)))
    val lowered = document.lowerExtensions(listOf(lowering {})).document
    assertEquals(document.profiles, lowered.profiles)
    assertEquals(document.operations.drop(1), lowered.operations)
  }

  test("a paint is put back as it was, with the alpha that a color would have reset") {
    val alpha = 0.5f.toRawBits()
    val document =
      document(
        RcTextData(42, "Ada"),
        RcPaintData(listOf(4, 0x11223344, 12, alpha, 5, 3f.toRawBits())),
        Greeting(43, 42),
      )
    document.lowerExtensions(
      listOf(
        lowering {
          val paint = paint()
          assertEquals(0x11223344, paint.color)
          val changed = RcPaintSettings.verticalGradient(1, 2, areIds = false, 100f.toRawBits())
          assertEquals(listOf(4, 0x11223344, 8, 9, 0, 12, alpha), paint.restoring(changed))
        },
      ),
    )
  }

  test("a texture is put back, with its matrix") {
    val texture = listOf(24, 46, 1 or (1 shl 16), 0)
    val words = listOf(4, 0x11223344) + texture + listOf(22, 47)
    val document = document(RcTextData(42, "Ada"), RcPaintData(words), Greeting(43, 42))
    document.lowerExtensions(
      listOf(
        lowering {
          assertEquals(
            listOf(8) + texture + listOf(22, 47),
            paint().restoring(RcPaintSettings.Fill),
          )
        },
      ),
    )
  }

  test("a paint in a macro's body is that of the macro only") {
    val red = RcPaintData(listOf(4, 0xffff0000.toInt()))
    val blue = RcPaintData(listOf(4, 0xff0000ff.toInt()))
    val colors = ArrayList<Int?>()
    val document =
      document(
        RcTextData(42, "Ada"),
        red,
        *inBytes(listOf(Greeting(43, 51), blue, Greeting(44, 51))),
        Greeting(45, 42),
      )
    document.lowerExtensions(listOf(lowering { colors += paint().color }))
    assertEquals(listOf(0xff000000, 0xff0000ff, 0xffff0000).map { it.toInt() }, colors.toList())
  }

  val blue = RcPaintData(listOf(4, 0xff0000ff.toInt()))
  val end = RcNoArg(END)
  val used =
    mapOf(
      "a macro" to inBytes(listOf(blue)).toList() + RcMacroCall(50, listOf(42)) + end,
      "referenced operations" to
        listOf(RcReferencedOperations(50), blue, end, RcIncludeReferencedOperations(50)),
      "content given to a macro" to
        inBytes(listOf(RcMacroArgument(0))).toList() +
          listOf(RcMacroCall(50, listOf(42)), RcMacroBlock(0), blue, end, end),
    )
  for ((what, operations) in used) {
    test("the paint that $what set is still there after it") {
      val document = document(RcTextData(42, "Ada"), *operations.toTypedArray(), Greeting(43, 42))
      document.lowerExtensions(
        listOf(lowering { assertEquals(0xff0000ff.toInt(), paint().color) }),
      )
    }
  }

  test("a color that a macro is called with is the paint after it") {
    val colored = inBytes(listOf(RcPaintData(listOf(19, 51))))
    val call = arrayOf(RcMacroCall(50, listOf(44)), end)
    val document = document(RcTextData(42, "Ada"), *colored, *call, Greeting(43, 42))
    document.lowerExtensions(listOf(lowering { assertEquals(44, paint().colorId) }))
  }

  for ((items, color) in mapOf(emptyList<Int>() to 44, listOf(45, 46) to 46)) {
    test("the paint after a loop over $items is color $color") {
      val document =
        document(
          RcIdList(LIST, items),
          RcTextData(42, "Ada"),
          RcPaintData(listOf(19, 44)),
          RcMacroForEach(LIST, 51),
          RcPaintData(listOf(19, 51)),
          end,
          Greeting(43, 42),
        )
      document.lowerExtensions(listOf(lowering { assertEquals(color, paint().colorId) }))
    }
  }

  val conditions =
    listOf(
      Triple("a loop that runs", RcLoopOperation(60, word(0f), word(1f), word(2f)), 45),
      Triple("a loop that never runs", RcLoopOperation(60, word(0f), word(1f), word(0f)), 44),
      Triple(
        "a condition that is met",
        RcConditionalOperations(RcConditionalOperations.EQUAL, word(1f), word(1f)),
        45,
      ),
      Triple(
        "a condition that is never met",
        RcConditionalOperations(RcConditionalOperations.LESS_THAN, word(1f), word(1f)),
        44,
      ),
      // The seconds of the clock.
      Triple(
        "a condition that can change",
        RcConditionalOperations(RcConditionalOperations.LESS_THAN, RcFloats.value(2), word(9f)),
        45,
      ),
    )
  for ((what, operation, color) in conditions) {
    test("the paint after $what") {
      val document =
        document(
          RcTextData(42, "Ada"),
          RcPaintData(listOf(19, 44)),
          operation,
          RcPaintData(listOf(19, 45)),
          end,
          Greeting(43, 42),
        )
      val notes =
        document.lowerExtensions(listOf(lowering { assertEquals(color, paint().colorId) })).notes
      assertEquals(if ("can change" in what) 1 else 0, notes.size)
    }
  }

  test("operations are there to take until there are none left") {
    HELLO.lowerExtensions(
      listOf(
        lowering {
          assertTrue(takeOperations(6_000))
          assertFalse(takeOperations(6_000))
          assertTrue(takeOperations(4_000))
        },
      ),
    )
  }
}
