package ee.schimke.composeai.rcplayer.edit

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcBitmapFontData
import ee.schimke.composeai.rcplayer.protocol.RcClickModifier
import ee.schimke.composeai.rcplayer.protocol.RcColorConstant
import ee.schimke.composeai.rcplayer.protocol.RcComponentValue
import ee.schimke.composeai.rcplayer.protocol.RcConditionalOperations
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDraw4
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHostAction
import ee.schimke.composeai.rcplayer.protocol.RcIntegerConstant
import ee.schimke.composeai.rcplayer.protocol.RcIntegerExpression
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcLoopOperation
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaddingModifier
import ee.schimke.composeai.rcplayer.protocol.RcPathCreate
import ee.schimke.composeai.rcplayer.protocol.RcScrollModifier
import ee.schimke.composeai.rcplayer.protocol.RcStateLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextStyle
import ee.schimke.composeai.rcplayer.protocol.RcTextStyleProperty
import ee.schimke.composeai.rcplayer.protocol.RcTheme
import ee.schimke.composeai.rcplayer.protocol.RcValueFloatChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcValueIntegerChangeAction
import ee.schimke.composeai.rcplayer.runtime.RcDocumentLinker
import ee.schimke.composeai.rcplayer.runtime.RcLayoutNode
import ee.schimke.composeai.rcplayer.runtime.RcLayoutTree
import kotlin.test.assertEquals
import kotlin.test.assertSame

val RcCollapseStateLayoutsTest by testSuite {
  test("a constant index keeps only the selected branch") {
    val source =
      stateDocument(
        RcIntegerConstant(INDEX, 1),
        after =
          listOf(
            RcComponentValue(RcComponentValue.HEIGHT, 20, 201),
            RcComponentValue(RcComponentValue.WIDTH, 30, 202),
          ),
      )

    val result = assertRoundTrips(source.collapseConstantStateLayouts())

    assertEquals(
      listOf(
        RcIntegerConstant(INDEX, 1),
        *rootLayout(
            RcStateLayout(10, -1, 0, 0, indexId = 0),
            RcLayoutContent(9),
            *box(30).toTypedArray(),
            END,
            END,
          )
          .toTypedArray(),
        // A removed component publishes the zero a hidden branch does; the kept one still measures.
        RcFloatConstant(201, zero),
        RcComponentValue(RcComponentValue.WIDTH, 30, 202),
      ),
      result.operations,
    )
    assertEquals(listOf(30), shownBranches(result))
  }

  test("a branch of layout modifiers drawing and handlers is removed") {
    val local =
      box(
        30,
        RcPaddingModifier(one, one, one, one),
        RcClickModifier,
        RcHostAction(5),
        RcValueIntegerChangeAction(70, 1),
        END,
        RcDraw4(RcOpcodes.DRAW_RECT, zero, zero, one, one),
      )
    val result = branches(0, box(20), local).collapseConstantStateLayouts()
    assertEquals(listOf(20), shownBranches(result))
  }

  test("a branch holding anything else is not collapsed") {
    val blockers: List<List<RcOperation>> =
      listOf(
        listOf(RcTextStyle(listOf(RcTextStyleProperty.IntValue(1, 5)))),
        listOf(RcBitmapFontData(300, emptyList())),
        listOf(RcPathCreate(302, zero, zero)),
        // A value written inside a handler is written when it fires, not when the document opens.
        listOf(RcClickModifier, RcFloatConstant(303, one), END),
        listOf(RcTheme(RcTheme.DARK)),
        listOf(RcConditionalOperations(RcConditionalOperations.EQUAL, zero, zero), END),
        // An action outside a handler runs as the branch draws, not on touch.
        listOf(RcValueIntegerChangeAction(70, 1)),
      )
    blockers.forEach { content ->
      val source = branches(0, box(20), box(30, *content.toTypedArray()))
      assertSame(source, source.collapseConstantStateLayouts(), content.toString())
    }
  }

  test("a removed branch leaves its plain values behind") {
    // Ids are document-wide: the text and the expression may be read outside the branch.
    val values =
      listOf(
        RcTextData(100, "hidden"),
        RcFloatExpression(301, listOf(one), animation = null),
        RcColorConstant(302, 0x11223344),
        RcNamedVariable(302, RcNamedVariable.COLOR_TYPE, "USER:accent"),
        // Measures the branch being removed: a hidden branch publishes zero.
        RcComponentValue(RcComponentValue.WIDTH, 30, 303),
      )
    val hidden = box(30, *values.toTypedArray(), RcDraw4(RcOpcodes.DRAW_RECT, zero, zero, one, one))
    val result = assertRoundTrips(branches(0, box(20), hidden).collapseConstantStateLayouts())

    assertEquals(listOf(20), shownBranches(result))
    assertEquals(
      values.dropLast(1) + RcFloatConstant(303, zero),
      result.operations.filter { it.isPlainValue() && it != RcIntegerConstant(INDEX, 0) },
    )
  }

  test("a collapsed state layout is replaced by its branch") {
    val source =
      branches(
        1,
        box(20),
        box(30, RcPaddingModifier(one, one, one, one)),
        after =
          listOf(
            RcComponentValue(RcComponentValue.WIDTH, 10, 201),
            RcComponentValue(RcComponentValue.HEIGHT, 9, 202),
            RcComponentValue(RcComponentValue.HEIGHT, 30, 203),
          ),
      )

    val result =
      assertRoundTrips(source.collapseConstantStateLayouts().unwrapSingleBranchStateLayouts())

    assertEquals(
      listOf(
        RcIntegerConstant(INDEX, 1),
        *rootLayout(*box(30, RcPaddingModifier(one, one, one, one)).toTypedArray()).toTypedArray(),
        // What measured the state layout or its content measures the branch in their place.
        RcComponentValue(RcComponentValue.WIDTH, 30, 201),
        RcComponentValue(RcComponentValue.HEIGHT, 30, 202),
        RcComponentValue(RcComponentValue.HEIGHT, 30, 203),
      ),
      result.operations,
    )
  }

  test("a state layout that is more than its branch is not unwrapped") {
    fun state(vararg inside: RcOperation, index: Int = 0, animation: Int = -1) =
      document(*rootLayout(RcStateLayout(10, animation, 0, 0, index), *inside, END).toTypedArray())
    val content = arrayOf(RcLayoutContent(9), *box(20).toTypedArray(), END)
    val kept =
      listOf(
        // Still choosing between branches, or between one and nothing.
        state(RcLayoutContent(9), *box(20).toTypedArray(), *box(30).toTypedArray(), END),
        state(*content, index = INDEX),
        // Modifiers and an animation of its own would be lost with it.
        state(RcPaddingModifier(one, one, one, one), *content),
        state(*content, animation = 5),
        // Something positional beside the branch.
        state(RcLayoutContent(9), RcTheme(RcTheme.DARK), *box(20).toTypedArray(), END),
      )
    kept.forEach { source ->
      assertSame(source, source.unwrapSingleBranchStateLayouts(), source.operations.toString())
    }
  }

  test("an index computed from constants folds as the player would compute it") {
    // 1 + 1, the id marked in slot 0 and the operator in slot 2.
    val expression =
      RcIntegerExpression(INDEX, mask = 0b101, values = listOf(SOURCE, 1, RcIntegerExpression.ADD))
    val result =
      stateDocument(RcIntegerConstant(SOURCE, 1), expression).collapseConstantStateLayouts()
    assertEquals(listOf(40), shownBranches(result))
  }

  test("a host bound index stays until it is hardcoded") {
    val source =
      stateDocument(
        RcNamedVariable(INDEX, RcNamedVariable.INT_TYPE, "USER:tab"),
        RcIntegerConstant(INDEX, 0),
      )
    assertSame(source, source.collapseConstantStateLayouts())

    val result =
      source
        .hardcodeNamedValues(mapOf("tab" to RcHardcodedValue.Integer(2)))
        .collapseConstantStateLayouts()
    assertEquals(listOf(40), shownBranches(result))
  }

  test("an index an action writes is not constant") {
    val source = stateDocument(RcIntegerConstant(INDEX, 1), RcValueIntegerChangeAction(INDEX, 2))
    assertSame(source, source.collapseConstantStateLayouts())
  }

  test("an index a loop writes is not constant") {
    val source =
      stateDocument(
        RcIntegerConstant(INDEX, 1),
        RcLoopOperation(INDEX, zero, one, RcFloatWord.literal(3f)),
        END,
      )
    assertSame(source, source.collapseConstantStateLayouts())
  }

  test("an index written only under a condition is not constant") {
    val source =
      stateDocument(
        RcConditionalOperations(RcConditionalOperations.EQUAL, zero, one),
        RcIntegerConstant(INDEX, 1),
        END,
      )
    assertSame(source, source.collapseConstantStateLayouts())
  }

  test("an index written only under one theme is not constant") {
    val source =
      stateDocument(
        RcTheme(RcTheme.DARK),
        RcIntegerConstant(INDEX, 1),
        RcTheme(RcTheme.UNSPECIFIED),
      )
    assertSame(source, source.collapseConstantStateLayouts())
  }

  test("a nested theme reset does not ungate its parent scope") {
    // DARK at the root; a nested content block resets to UNSPECIFIED, which stops at its end.
    val source =
      stateDocument(
        RcTheme(RcTheme.DARK),
        *box(80, RcTheme(RcTheme.UNSPECIFIED)).toTypedArray(),
        RcIntegerConstant(INDEX, 1),
      )
    assertSame(source, source.collapseConstantStateLayouts())
  }

  test("an out of range index is left for the player to interpret") {
    val source = stateDocument(RcIntegerConstant(INDEX, 5))
    assertSame(source, source.collapseConstantStateLayouts())
  }

  test("an index a float action or scroll writes is not constant") {
    // The player keeps an id's integer and float views in step, and scroll writes its position
    // back; neither is a definition, but each can change the index.
    val writers =
      listOf(
        listOf(RcClickModifier, RcValueFloatChangeAction(INDEX, f(2f)), END),
        listOf(RcScrollModifier(0, RcFloatWord(0x7fc00000 or INDEX), one, zero), END),
      )
    writers.forEach { writer ->
      val source = stateDocument(RcIntegerConstant(INDEX, 1), *writer.toTypedArray())
      assertSame(source, source.collapseConstantStateLayouts(), writer.toString())
    }
  }

  test("an index reading a value defined later is not constant") {
    // The player evaluates in wire order: the expression runs before SOURCE has its value.
    val source =
      stateDocument(
        RcIntegerExpression(
          INDEX,
          mask = 0b101,
          values = listOf(SOURCE, 1, RcIntegerExpression.ADD),
        ),
        RcIntegerConstant(SOURCE, 1),
      )
    assertSame(source, source.collapseConstantStateLayouts())
  }
}

private const val INDEX = 60

private const val SOURCE = 61

private val zero = RcFloatWord.literal(0f)

private val one = RcFloatWord.literal(1f)

/** A state layout over three empty boxes, its index id [INDEX]. */
private fun stateDocument(vararg before: RcOperation, after: List<RcOperation> = emptyList()) =
  branches(null, box(20), box(30), box(40), before = before.toList(), after = after)

/** A state layout over [branches]; [selected] becomes the index constant when not null. */
private fun branches(
  selected: Int?,
  vararg branches: List<RcOperation>,
  before: List<RcOperation> = emptyList(),
  after: List<RcOperation> = emptyList(),
) =
  document(
    *listOfNotNull(selected?.let { RcIntegerConstant(INDEX, it) }).toTypedArray(),
    *before.toTypedArray(),
    *rootLayout(
        RcStateLayout(10, -1, 0, 0, INDEX),
        RcLayoutContent(9),
        *branches.toList().flatten().toTypedArray(),
        END,
        END,
      )
      .toTypedArray(),
    *after.toTypedArray(),
  )

/** The component ids of the branches the player's layout tree gives the one state layout. */
private fun shownBranches(document: RcDocument): List<Int> {
  val root = RcLayoutTree.build(RcDocumentLinker.link(document))!!
  val content = root.children.single() as RcLayoutNode.Content
  val state = content.children.single() as RcLayoutNode.State
  return state.content.children.map { it.componentId }
}

private fun f(value: Float) = RcFloatWord.literal(value)
