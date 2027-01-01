package ee.schimke.composeai.rcplayer.edit

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcColorAttribute
import ee.schimke.composeai.rcplayer.protocol.RcColorConstant
import ee.schimke.composeai.rcplayer.protocol.RcColorExpression
import ee.schimke.composeai.rcplayer.protocol.RcConditionalOperations
import ee.schimke.composeai.rcplayer.protocol.RcDebugMessage
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcIdList
import ee.schimke.composeai.rcplayer.protocol.RcIntegerConstant
import ee.schimke.composeai.rcplayer.protocol.RcIntegerExpression
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcRemark
import ee.schimke.composeai.rcplayer.protocol.RcRootContentDescription
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextFromFloat
import ee.schimke.composeai.rcplayer.protocol.RcTextInputLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextLookupInt
import ee.schimke.composeai.rcplayer.protocol.RcTextMerge
import ee.schimke.composeai.rcplayer.protocol.RcTextSubtext
import ee.schimke.composeai.rcplayer.protocol.RcValueFloatExpressionChangeAction
import ee.schimke.composeai.rcplayer.runtime.RcDocumentLinker
import ee.schimke.composeai.rcplayer.runtime.RcFloatExpressionEvaluator
import ee.schimke.composeai.rcplayer.runtime.RcPlayerState
import kotlin.test.assertEquals
import kotlin.test.assertSame
import kotlin.test.assertTrue

val RcOptimizeTest by testSuite {
  test("debug operations are stripped") {
    val result =
      document(RcRemark("note"), RcDebugMessage(100, f(1f), 0), RcTextData(100, "a"))
        .stripDebugOperations()
    assertEquals(listOf(RcTextData(100, "a")), result.operations)
  }

  test("constant integer and float expressions fold to their values") {
    val result =
      document(
          RcIntegerConstant(50, 2),
          RcIntegerExpression(51, mask = 0b101, values = listOf(50, 3, RcIntegerExpression.MUL)),
          RcFloatConstant(60, f(2f)),
          RcFloatExpression(61, listOf(ref(60), f(3f), op(MUL)), animation = null),
        )
        .foldConstantExpressions()
    assertEquals(
      listOf(
        RcIntegerConstant(50, 2),
        RcIntegerConstant(51, 6),
        RcFloatConstant(60, f(2f)),
        RcFloatConstant(61, f(6f)),
      ),
      result.operations,
    )
  }

  test("constant colour and text producers fold to what the player computes") {
    val red = 0xFFFF0000.toInt()
    val blue = 0xFF0000FF.toInt()
    val result =
      document(
          RcColorConstant(50, red),
          RcColorConstant(51, blue),
          // Halfway from red to blue, by id; then red's channels.
          RcColorExpression(52, RcColorExpression.ID_ID_INTERPOLATE, 50, 51, 0.5f.toRawBits()),
          RcColorAttribute(53, 50, RcColorAttribute.COLOR_RED),
          RcTextData(60, "Steps: "),
          RcFloatConstant(61, f(1234f)),
          RcTextFromFloat(62, ref(61), digitsBefore = 5, digitsAfter = 0, flags = 0),
          RcTextMerge(63, 60, 62),
          RcTextData(64, "zero"),
          RcTextData(65, "one"),
          RcIdList(LIST, listOf(64, 65)),
          RcIntegerConstant(66, 1),
          RcTextLookupInt(67, LIST, 66),
        )
        .foldConstantExpressions()

    val folded = result.operations.associateBy { (it.definedIds() ?: emptyList()).firstOrNull() }
    val player =
      RcPlayerState(result).apply {
        applyContentStateOperations(RcDocumentLinker.link(result).operations)
      }
    val original =
      RcPlayerState(
          document(
            RcColorConstant(50, red),
            RcColorConstant(51, blue),
            RcColorExpression(52, RcColorExpression.ID_ID_INTERPOLATE, 50, 51, 0.5f.toRawBits()),
          ),
        )
        .apply { applyContentStateOperations(RcDocumentLinker.link(document).operations) }
    assertEquals(RcColorConstant(52, original.color(52)), folded[52])
    assertEquals(RcFloatConstant(53, f(1f)), folded[53])
    assertEquals(RcTextData(63, "Steps: ${player.text(62)}"), folded[63])
    assertEquals(RcTextData(67, "one"), folded[67])
  }

  test("a piece cut from constant text folds, and not one of changing text") {
    val months = RcTextData(60, "JanFebMar")
    val start = RcFloatConstant(61, f(3f))
    val cut = RcTextSubtext(62, 60, ref(61), f(3f))
    assertEquals(
      listOf(months, start, RcTextData(62, "Feb")),
      document(months, start, cut).foldConstantExpressions().operations,
    )
    val named = RcNamedVariable(60, RcNamedVariable.STRING_TYPE, "USER:months")
    val changing = document(months, named, start, cut)
    assertEquals(changing.operations, changing.foldConstantExpressions().operations)
  }

  test("a producer reading a host value folds once the value is hardcoded") {
    val source =
      document(
        RcColorConstant(50, 0xFF000000.toInt()),
        RcNamedVariable(50, RcNamedVariable.COLOR_TYPE, "USER:accent"),
        RcColorAttribute(53, 50, RcColorAttribute.COLOR_ALPHA),
      )
    assertSame(source, source.foldConstantExpressions())

    val baked = source.hardcodeUnboundNamedValues().foldConstantExpressions()
    assertEquals(RcFloatConstant(53, f(1f)), baked.operations.last())
  }

  test("a float expression over a hardcoded flag folds") {
    // select(10, 0) on a named boolean, as Compose writes it: 0, 10, flag, IFELSE.
    val source =
      document(
        RcIntegerConstant(50, 0),
        RcNamedVariable(50, RcNamedVariable.INT_TYPE, "USER:has_cancel"),
        RcFloatExpression(51, listOf(f(0f), f(10f), ref(50), op(IFELSE)), animation = null),
      )
    assertSame(source, source.foldConstantExpressions())

    val shown = source.hardcodeNamedValues(mapOf("has_cancel" to RcHardcodedValue.Integer(1)))
    assertEquals(RcFloatConstant(51, f(10f)), shown.foldConstantExpressions().operations.last())
    val hidden = source.hardcodeNamedValues(mapOf("has_cancel" to RcHardcodedValue.Integer(0)))
    assertEquals(RcFloatConstant(51, f(0f)), hidden.foldConstantExpressions().operations.last())
  }

  test("an id written as both integer and float does not fold as either") {
    val source =
      document(
        RcIntegerConstant(50, 1),
        RcFloatConstant(50, f(2f)),
        RcFloatExpression(51, listOf(ref(50), f(3f), op(MUL)), animation = null),
      )
    assertSame(source, source.foldConstantExpressions())
  }

  test("a producer read before it runs does not fold") {
    // A constant is loaded when the document opens; the attribute before the expression would see
    // the folded colour rather than the one in force when it ran.
    val source =
      document(
        RcColorConstant(50, 0xFF000000.toInt()),
        RcColorAttribute(53, 52, RcColorAttribute.COLOR_ALPHA),
        RcColorExpression(52, RcColorExpression.COLOR_COLOR_INTERPOLATE, 1, 2, 0f.toRawBits()),
      )
    assertTrue(source.foldConstantExpressions().operations.any { it is RcColorExpression })
  }

  test("a text as long as a producers id does not keep it from folding") {
    // The text is 132 bytes and the colour's id is 132: the text's length is not a read of it.
    val source =
      document(
        RcTextData(42, "x".repeat(132)),
        RcColorConstant(110, 0xFFFF0000.toInt()),
        RcColorConstant(112, 0xFF0000FF.toInt()),
        RcFloatConstant(131, f(0f)),
        RcColorExpression(132, RcColorExpression.ID_ID_INTERPOLATE, 110, 112, ref(131).bits),
      )
    assertEquals(
      RcColorConstant(132, 0xFFFF0000.toInt()),
      source.foldConstantExpressions().operations.last(),
    )
  }

  test("a producer in drawn content folds") {
    val result =
      document(
          *rootLayout(
              RcColorConstant(50, 0xFF336699.toInt()),
              RcNoArg(RcOpcodes.CANVAS_OPERATIONS),
              RcColorAttribute(53, 50, RcColorAttribute.COLOR_ALPHA),
              END,
            )
            .toTypedArray(),
        )
        .foldConstantExpressions()
    assertTrue(RcFloatConstant(53, f(1f)) in result.operations)
  }

  test("expressions that can change do not fold") {
    val cases =
      listOf(
        // Reads a host-bound value.
        document(
          RcNamedVariable(60, RcNamedVariable.FLOAT_TYPE, "USER:x"),
          RcFloatConstant(60, f(2f)),
          RcFloatExpression(61, listOf(ref(60), f(3f), op(MUL)), animation = null),
        ),
        // Random.
        document(RcFloatExpression(61, listOf(op(RAND)), animation = null)),
        // Animated.
        document(RcFloatExpression(61, listOf(f(3f)), animation = listOf(f(1f)))),
        // An expression-change action evaluates it by id.
        document(
          RcFloatExpression(61, listOf(f(3f)), animation = null),
          RcValueFloatExpressionChangeAction(targetValueId = 62, expressionId = 61),
        ),
        // Typed by the user.
        document(
          RcTextData(60, "Hello, "),
          RcTextData(61, "you"),
          RcTextMerge(62, 60, 61),
          RcTextInputLayout(componentId = 1, animationId = -1, textId = 61),
        ),
        // Written only under a condition.
        document(
          RcConditionalOperations(RcConditionalOperations.EQUAL, f(0f), f(1f)),
          RcFloatExpression(61, listOf(f(3f)), animation = null),
          END,
        ),
      )
    cases.forEach { source -> assertSame(source, source.foldConstantExpressions(), "$source") }
  }

  test("identical repeated definitions collapse but differing ones stay") {
    assertEquals(
      listOf(RcTextData(100, "a")),
      document(RcTextData(100, "a"), RcTextData(100, "a")).removeDuplicateDefinitions().operations,
    )
    val differing = document(RcTextData(100, "a"), RcTextData(100, "b"), RcTextData(100, "a"))
    assertSame(differing, differing.removeDuplicateDefinitions())
  }

  test("unread definitions go including what only they read") {
    val result =
      document(
          RcTextData(100, "unread"),
          RcTextData(101, "described"),
          RcRootContentDescription(101),
          // 60 is read only by 61, which nothing reads: both go.
          RcFloatConstant(60, f(2f)),
          RcFloatExpression(61, listOf(ref(60), f(3f), op(MUL)), animation = null),
          // A host can bind 70, so it stays.
          RcNamedVariable(70, RcNamedVariable.INT_TYPE, "USER:n"),
          RcIntegerConstant(70, 1),
        )
        .removeUnreadDefinitions()
    assertEquals(
      listOf(
        RcTextData(101, "described"),
        RcRootContentDescription(101),
        RcNamedVariable(70, RcNamedVariable.INT_TYPE, "USER:n"),
        RcIntegerConstant(70, 1),
      ),
      result.operations,
    )
  }

  test("the size report adds up to the encoded document") {
    val document = document(RcTextData(100, "hello"), RcRootContentDescription(100))
    val report = document.sizeReport()
    assertEquals(RcDocumentCodec.encode(document).size, report.totalBytes)
    assertEquals(setOf("HEADER", "DATA_TEXT", "ROOT_CONTENT_DESCRIPTION"), report.byOperation.keys)
  }
}

private const val MUL = 3

private const val IFELSE = 26

/** An id list's id, in the array region AndroidX's writer allocates them in. */
private const val LIST = 0x20002A

private const val RAND = 39

private fun f(value: Float) = RcFloatWord.literal(value)

private fun ref(id: Int) = RcFloatWord(0x7fc00000 or id)

private fun op(operator: Int) =
  RcFloatExpressionEvaluator.operatorWord(RcFloatExpressionEvaluator.OFFSET + operator)
