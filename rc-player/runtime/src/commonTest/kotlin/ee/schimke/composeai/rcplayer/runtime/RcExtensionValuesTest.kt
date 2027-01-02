package ee.schimke.composeai.rcplayer.runtime

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcConditionalOperations
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcExtendedOpcode
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperationCodec
import ee.schimke.composeai.rcplayer.protocol.RcOperationSpec
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextFromFloat
import ee.schimke.composeai.rcplayer.protocol.RcTextMerge
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWireReader
import ee.schimke.composeai.rcplayer.protocol.RcWireWriter
import kotlin.test.assertEquals

/** What an extension evaluates gives way to what its action, or the host, sets. */
val RcExtensionValuesTest by testSuite {
  val kinds =
    listOf(
      Kind("text", { values, n -> values.setText(ID, "$n") }, { it.text(ID) }),
      Kind("float", { values, n -> values.setFloat(ID, n.toFloat()) }, { it.float(ID) }),
      Kind("integer", { values, n -> values.setInteger(ID, n) }, { it.integer(ID) }),
      Kind("colour", { values, n -> values.setColor(ID, n) }, { it.color(ID) }),
    )
  val colour = kinds.last().write
  for ((kind, write, read) in kinds) {
    test("a $kind an action sets is not evaluated over") {
      val state = state(write)
      state.evaluateExtension(Compute)
      val evaluated = read(state)
      state.executeClick(RcClickActionBlock(listOf(RcLinkedNode.Operation(Act))))
      val performed = read(state)
      state.evaluateExtension(Compute)
      assertEquals(performed, read(state))
      assertEquals(false, evaluated == performed)
    }
  }

  test("an action reads a text made of what an extension evaluates, as it is now") {
    var now = "before"
    var read: String? = null
    val document =
      RcDocument(
        RcHeader(RcVersion(1, 0, 0), legacyWidth = 20, legacyHeight = 20, modern = false),
        listOf(RcTextData(60, "!"), Compute, RcTextMerge(61, ID, 60)),
      )
    val state = RcPlayerState(RcPlayerStateSeed(document))
    state.extensionHandler =
      object : RcExtensionHandler {
        override fun evaluate(operation: RcExtensionOperation, values: RcExtensionValues) =
          values.setText(ID, now)

        override fun perform(operation: RcExtensionOperation, values: RcExtensionValues) {
          read = values.state.currentText(61)
        }
      }
    now = "after"
    state.beginFrame()
    state.executeClick(RcClickActionBlock(listOf(RcLinkedNode.Operation(Act))))
    assertEquals("after!", read)
  }

  for (loops in listOf(false, true)) {
    val input = if (loops) "one that reads it" else "a computed one"
    test("a text an extension makes of $input is computed again after what it reads") {
      val document =
        RcDocument(
          RcHeader(RcVersion(1, 0, 0), legacyWidth = 20, legacyHeight = 20, modern = false),
          listOf(
            RcTextData(60, "n="),
            RcFloatConstant(62, RcFloatWord.literal(1f)),
            RcTextFromFloat(63, RcFloatWord(0x7fc00000 or 62), 255, 0, 517),
            RcTextMerge(61, 60, if (loops) ID else 63),
            Compute,
          ),
        )
      val state = RcPlayerState(RcPlayerStateSeed(document))
      state.extensionHandler =
        object : RcExtensionHandler {
          override fun evaluate(operation: RcExtensionOperation, values: RcExtensionValues) =
            values.setText(ID, "[${values.state.text(61)}]")

          override fun perform(operation: RcExtensionOperation, values: RcExtensionValues) = Unit
        }
      state.setFloat(62, 5f)
      state.beginFrame()
      assertEquals(if (loops) "[n=]" else "[n=5]", state.currentText(ID))
    }
  }

  for ((branch, right) in listOf("taken" to 0f, "not taken" to 1f)) {
    test("what comes after a branch that is $branch reads what an extension evaluates in it") {
      val document =
        RcDocument(
          RcHeader(RcVersion(1, 0, 0), legacyWidth = 20, legacyHeight = 20, modern = false),
          listOf(
            RcTextData(60, "!"),
            RcConditionalOperations(
              RcConditionalOperations.EQUAL,
              RcFloatWord.literal(0f),
              RcFloatWord.literal(right),
            ),
            Compute,
            RcNoArg(RcOpcodes.CONTAINER_END),
            RcTextMerge(61, ID, 60),
          ),
        )
      val state = RcPlayerState(RcPlayerStateSeed(document))
      state.extensionHandler =
        object : RcExtensionHandler {
          override fun evaluate(operation: RcExtensionOperation, values: RcExtensionValues) =
            values.setText(ID, "now")

          override fun perform(operation: RcExtensionOperation, values: RcExtensionValues) = Unit
        }
      state.beginFrame()
      state.applyLayoutContentStateOperations(RcDocumentLinker.link(document).operations)
      assertEquals("now!", state.text(61))
    }
  }

  test("a colour an action set carries into the next version") {
    val before = state(colour)
    before.executeClick(RcClickActionBlock(listOf(RcLinkedNode.Operation(Act))))
    val after = state(colour).apply { carryFrom(before) { it } }
    after.evaluateExtension(Compute)
    assertEquals(PERFORMED, after.color(ID))
  }

  test("a colour the host names keeps the host's value, and is evaluated again once cleared") {
    val state = state(colour)
    state.executeClick(RcClickActionBlock(listOf(RcLinkedNode.Operation(Act))))
    state.setNamedValue("tint", RcNamedValue.Color(9))
    state.executeClick(RcClickActionBlock(listOf(RcLinkedNode.Operation(Act))))
    assertEquals(9, state.color(ID))
    state.clearNamedValue("tint")
    state.evaluateExtension(Compute)
    assertEquals(EVALUATED, state.color(ID))
  }
}

private data class Kind(
  val name: String,
  val write: (RcExtensionValues, Int) -> Unit,
  val read: (RcPlayerState) -> Any?,
)

private const val ID = 50
private const val EVALUATED = 1
private const val PERFORMED = 2

private fun state(write: (RcExtensionValues, Int) -> Unit): RcPlayerState {
  val header = RcHeader(RcVersion(1, 0, 0), legacyWidth = 20, legacyHeight = 20, modern = false)
  val named = RcNamedVariable(ID, RcNamedVariable.COLOR_TYPE, "tint")
  val document = RcDocument(header, listOf(named, Compute))
  return RcPlayerState(RcPlayerStateSeed(document)).apply {
    extensionHandler =
      object : RcExtensionHandler {
        override fun evaluate(operation: RcExtensionOperation, values: RcExtensionValues) =
          write(values, EVALUATED)

        override fun perform(operation: RcExtensionOperation, values: RcExtensionValues) =
          write(values, PERFORMED)
      }
  }
}

private data object Compute : TestOperation(1)

private data object Act : TestOperation(2)

private sealed class TestOperation(local: Int) : RcExtensionOperation {
  override val extensionId = "test"
  override val opcode = RcExtendedOpcode.of(0x5A5A, local)
  override val declaredIds = setOf(ID)
  override val codec: RcOperationCodec<TestOperation> =
    object : RcOperationCodec<TestOperation> {
      override val spec = RcOperationSpec(opcode, "Test")

      override fun decode(input: RcWireReader) = this@TestOperation

      override fun encode(output: RcWireWriter, value: TestOperation) = Unit
    }
}
