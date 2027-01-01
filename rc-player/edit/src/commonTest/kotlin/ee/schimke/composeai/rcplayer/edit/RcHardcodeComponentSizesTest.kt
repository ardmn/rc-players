package ee.schimke.composeai.rcplayer.edit

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcAccessibilitySemantics
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcColumnLayout
import ee.schimke.composeai.rcplayer.protocol.RcComponentValue
import ee.schimke.composeai.rcplayer.protocol.RcDataMapEntry
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDraw4
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcHostNamedAction
import ee.schimke.composeai.rcplayer.protocol.RcHostNamedActionValue
import ee.schimke.composeai.rcplayer.protocol.RcIdList
import ee.schimke.composeai.rcplayer.protocol.RcIdMap
import ee.schimke.composeai.rcplayer.protocol.RcIntegerConstant
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcMatrixConstant
import ee.schimke.composeai.rcplayer.protocol.RcMatrixVectorMath
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaddingModifier
import ee.schimke.composeai.rcplayer.protocol.RcPaintData
import ee.schimke.composeai.rcplayer.protocol.RcStateLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextMeasure
import ee.schimke.composeai.rcplayer.protocol.RcValueFloatExpressionChangeAction
import ee.schimke.composeai.rcplayer.protocol.RcVisibilityModifier
import ee.schimke.composeai.rcplayer.protocol.RcWidthInModifier
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import kotlin.test.assertEquals
import kotlin.test.assertSame

val RcHardcodeComponentSizesTest by testSuite {
  test("a size only drawing reads stays measured") {
    assertEquals(null to null, laidOut(drawn(width, height)))
    val inset = RcFloatExpression(300, listOf(width, word(2f)), null)
    assertEquals(null to null, laidOut(inset, drawn(ref(300), height)))
  }

  test("a size a paint reads is fixed when text is measured") {
    val paint = RcPaintData(listOf(1, width.bits)) // its text size
    assertEquals(null to null, laidOut(paint, drawn(width, height)))
    assertEquals(400f to null, laidOut(paint, RcTextMeasure(300, 301, 0), drawn(width, height)))
  }

  testSuite("a size read by its id alone is fixed") {
    val readers =
      listOf(
        RcIdMap(300, listOf(RcDataMapEntry("w", RcIdMap.TYPE_FLOAT, 101))),
        RcIdList(300, listOf(101)),
        RcNamedVariable(101, RcNamedVariable.FLOAT_TYPE, "USER:w"),
        RcHostNamedAction(300, RcHostNamedActionValue.FloatValue(101)),
        RcValueFloatExpressionChangeAction(300, 101),
      )
    for (reader in readers) {
      test("$reader") {
        assertEquals(400f to null, laidOut(reader, drawn(width, height)), "$reader")
      }
    }
  }

  test("a size the layout reads is fixed though it is drawn too") {
    val state = RcStateLayout(110, -1, 0, 0, 300)
    val index = RcFloatExpression(300, listOf(width, word(2f)), null)
    assertEquals(400f to null, laidOut(drawn(width, height), index, state, END))
    val hidden = measured(120, fill + RcVisibilityModifier(300)).toTypedArray()
    assertEquals(400f to 200f, laidOut(index, *hidden), "nothing reads the height")
    val spacing = RcPaddingModifier(word(0f), height, word(0f), word(0f))
    assertEquals(null to 200f, laidOut(drawn(width, height), spacing))
    val matrix = RcMatrixConstant(400, 0, listOf(width, word(0f), word(0f), word(1f)))
    val product = RcMatrixVectorMath(0, listOf(300), 400, listOf(word(1f), word(0f)))
    val padded = RcPaddingModifier(ref(300), word(0f), word(0f), word(0f))
    assertEquals(400f to null, laidOut(drawn(width, height), matrix, product, padded))
    // From zero to its size on the first frames, if the player measured it.
    val animated = RcFloatExpression(300, listOf(width), listOf(word(1f)))
    assertEquals(400f to null, laidOut(animated, drawn(ref(300), height)))
  }

  test("a fill chain is the root less each padding") {
    val source =
      document(
        *rootLayout(
            *measured(100, fill + padding(10f), *measured(200, fill).toTypedArray()).toTypedArray(),
          )
          .toTypedArray(),
      )
    val sized = source.hardcodeComponentSizes(400f, 200f)
    assertEquals(400f to 200f, sized.sizeOf(100))
    assertEquals(380f to 180f, sized.sizeOf(200), "inside the outer box's padding")
  }

  test("a column's only child without a weight is offered its whole height") {
    assertEquals(400f to 200f, column(0f, weighted(200), measured(100, fill)).sizeOf(100))
    val two = column(0f, weighted(200), measured(100, fill), weighted(300))
    assertEquals(400f to 200f, two.sizeOf(100), "between two spacers")
    assertEquals(400f to null, two.sizeOf(200), "what is left isn't worked out")
  }

  test("a column's child is not offered what a sibling or the spacing may take") {
    val siblings = column(0f, measured(100, fill), measured(200, fill))
    assertEquals(400f to null, siblings.sizeOf(100))
    assertEquals(400f to null, column(8f, weighted(200), measured(100, fill)).sizeOf(100))
  }

  test("what a component says to a screen reader leaves its size alone") {
    val semantics = RcAccessibilitySemantics(0, 0, 0, 0, 0, enabled = true, clickable = false)
    val source =
      document(*rootLayout(*measured(100, fill + semantics).toTypedArray()).toTypedArray())
    assertEquals(400f to 200f, source.hardcodeComponentSizes(400f, 200f).sizeOf(100))
  }

  test("a wrapping box takes what it is offered when its children fill it") {
    val source =
      document(
        *rootLayout(*measured(100, emptyList(), *measured(200, fill).toTypedArray()).toTypedArray())
          .toTypedArray(),
      )
    assertEquals(400f to 200f, source.hardcodeComponentSizes(400f, 200f).sizeOf(100))
  }

  test("what the layout leaves in doubt stays measured") {
    // A wrapping box around nothing that fills it: its size is its content's.
    val wraps = document(*rootLayout(*measured(100, emptyList()).toTypedArray()).toTypedArray())
    assertSame(wraps, wraps.hardcodeComponentSizes(400f, 200f))
    // Padding before the size modifier is an outer margin: not modelled.
    val margin =
      document(
        *rootLayout(*measured(100, listOf(padding(10f)) + fill).toTypedArray()).toTypedArray(),
      )
    assertSame(margin, margin.hardcodeComponentSizes(400f, 200f))
    // A modifier that may change the size (here widthIn) leaves the whole component.
    val bounded =
      document(
        *rootLayout(*measured(100, fill + RcWidthInModifier(word(0f), word(100f))).toTypedArray())
          .toTypedArray(),
      )
    assertSame(bounded, bounded.hardcodeComponentSizes(400f, 200f))
  }

  test("a breakpoint collapses once its size is known") {
    // index = width >= 300 ? 1 : 0, folded to a float, as a size breakpoint's comparison is.
    val index = 300
    val source =
      document(
        *rootLayout(
            *measured(
                100,
                fill,
                RcFloatConstant(index, word(1f)),
                RcStateLayout(10, -1, 0, 0, index),
                RcLayoutContent(9),
                *box(20).toTypedArray(),
                *box(30).toTypedArray(),
                END,
                END,
              )
              .toTypedArray(),
          )
          .toTypedArray(),
      )
    val collapsed = source.collapseConstantStateLayouts()
    assertEquals(
      listOf(10),
      collapsed.operations.filterIsInstance<RcStateLayout>().map { it.componentId },
    )
    assertEquals(
      listOf(0),
      collapsed.operations.filterIsInstance<RcStateLayout>().map { it.indexId },
      "the float-written index read as the integer 1",
    )
    assertEquals(
      listOf(100, 30),
      collapsed.operations.filterIsInstance<RcBoxLayout>().map { it.componentId },
    )
  }

  test("a state layout is its branches size whatever its own modifiers say") {
    // Filling, around a branch that doesn't fill: the player sizes it to the branch, so it stays
    // measured.
    val around =
      document(*rootLayout(*measuredState(100, fill, box(20)).toTypedArray()).toTypedArray())
    assertSame(around, around.hardcodeComponentSizes(400f, 200f))
    // Its own padding takes nothing from its branches: a filling branch is the whole space offered.
    val padded =
      document(
        *rootLayout(*measuredState(100, fill + padding(10f), measured(200, fill)).toTypedArray())
          .toTypedArray(),
      )
    val sized = padded.hardcodeComponentSizes(400f, 200f)
    assertEquals(400f to 200f, sized.sizeOf(100))
    assertEquals(400f to 200f, sized.sizeOf(200))
  }

  test("a state layouts other constraints leave it measured") {
    // The player drops a state layout's size and padding modifiers but still applies a widthIn.
    val bounded =
      document(
        *rootLayout(
            *measuredState(100, fill + RcWidthInModifier(word(0f), word(100f)), measured(200, fill))
              .toTypedArray(),
          )
          .toTypedArray(),
      )
    assertSame(bounded, bounded.hardcodeComponentSizes(400f, 200f))
  }

  test("a component that may be gone stays measured") {
    // GONE measures 0 × 0; a visibility a host can change could be GONE.
    val bound =
      document(
        RcNamedVariable(50, RcNamedVariable.INT_TYPE, "USER:shown"),
        RcIntegerConstant(50, 1),
        *rootLayout(*measured(100, fill + RcVisibilityModifier(50)).toTypedArray()).toTypedArray(),
      )
    assertSame(bound, bound.hardcodeComponentSizes(400f, 200f))
    // Constantly visible keeps its size.
    val visible =
      document(
        RcIntegerConstant(50, 1),
        *rootLayout(*measured(100, fill + RcVisibilityModifier(50)).toTypedArray()).toTypedArray(),
      )
    assertEquals(400f to 200f, visible.hardcodeComponentSizes(400f, 200f).sizeOf(100))
  }

  test("an exact size stays measured") {
    // The player clamps it to its parent's constraints, which this doesn't model.
    val exact =
      document(
        *rootLayout(
            *measured(
                100,
                listOf(
                  RcWidthModifier(RcDimensionType.EXACT, word(500f)),
                  RcHeightModifier(RcDimensionType.EXACT, word(50f)),
                ),
              )
              .toTypedArray(),
          )
          .toTypedArray(),
      )
    assertSame(exact, exact.hardcodeComponentSizes(400f, 200f))
  }

  test("only the selected branch is offered the space") {
    // The other branches publish 0 × 0: a host-bound index leaves every branch measured.
    val bound =
      stateOver(
        listOf(RcNamedVariable(60, RcNamedVariable.INT_TYPE, "USER:tab"), RcIntegerConstant(60, 1)),
        60,
        measured(200, fill),
        measured(300, fill),
      )
    assertSame(bound, bound.hardcodeComponentSizes(400f, 200f))
    // A constant index resolves its branch alone.
    val fixed =
      stateOver(listOf(RcIntegerConstant(60, 1)), 60, measured(200, fill), measured(300, fill))
    val sized = fixed.hardcodeComponentSizes(400f, 200f)
    assertEquals(null to null, sized.sizeOf(200))
    assertEquals(400f to 200f, sized.sizeOf(300))
  }

  test("a state layout that may be gone does not fill its parent") {
    // A wrapping box around a GONE-able state layout whose branch fills: the box may measure 0.
    val source =
      document(
        RcNamedVariable(50, RcNamedVariable.INT_TYPE, "USER:shown"),
        RcIntegerConstant(50, 1),
        RcIntegerConstant(61, 0),
        *rootLayout(
            *measured(
                100,
                emptyList(),
                RcStateLayout(10, -1, 0, 0, 61),
                RcVisibilityModifier(50),
                RcLayoutContent(9),
                *box(20).toTypedArray(),
                END,
                END,
              )
              .toTypedArray(),
          )
          .toTypedArray(),
      )
    assertSame(source, source.hardcodeComponentSizes(400f, 200f))
  }

  test("content that may be gone leaves its children measured") {
    // A visibility on the state layout's content wrapper: when GONE the player lays every branch
    // out as gone, so even the selected branch stays measured.
    val source =
      document(
        RcNamedVariable(50, RcNamedVariable.INT_TYPE, "USER:shown"),
        RcIntegerConstant(50, 1),
        RcIntegerConstant(61, 0),
        *rootLayout(
            RcStateLayout(100, -1, 0, 0, 61),
            RcLayoutContent(99),
            RcVisibilityModifier(50),
            *measured(200, fill).toTypedArray(),
            END,
            END,
          )
          .toTypedArray(),
      )
    assertSame(source, source.hardcodeComponentSizes(400f, 200f))
  }
}

private fun word(value: Float) = RcFloatWord.literal(value)

private val fill =
  listOf(
    RcWidthModifier(RcDimensionType.FILL, word(1f)),
    RcHeightModifier(RcDimensionType.FILL, word(1f)),
  )

private fun padding(all: Float) = RcPaddingModifier(word(all), word(all), word(all), word(all))

/**
 * Box [id] with [modifiers], publishing its width and height into [id] + 1 and [id] + 2, around
 * [content].
 */
private fun measured(
  id: Int,
  modifiers: List<RcOperation>,
  vararg content: RcOperation,
): List<RcOperation> =
  listOf(
    RcBoxLayout(id, -1, 0, 0),
    *modifiers.toTypedArray(),
    RcComponentValue(RcComponentValue.WIDTH, id, id + 1),
    RcComponentValue(RcComponentValue.HEIGHT, id, id + 2),
    RcLayoutContent(id - 1),
    *content,
    END,
    END,
  )

private fun RcDocument.sizeOf(id: Int): Pair<Float?, Float?> {
  fun value(valueId: Int) =
    operations.filterIsInstance<RcFloatConstant>().firstOrNull { it.id == valueId }?.value?.value
  return value(id + 1) to value(id + 2)
}

/** The sizes box 100 publishes, once [hardcodeLayoutSizes] has fixed those [readers] lay out by. */
private fun laidOut(vararg readers: RcOperation): Pair<Float?, Float?> =
  document(*rootLayout(*measured(100, fill, *readers).toTypedArray()).toTypedArray())
    .hardcodeLayoutSizes(400f, 200f)
    .sizeOf(100)

private fun ref(id: Int) = RcFloatWord(0x7fc00000 or id)

private val width = ref(101)

private val height = ref(102)

private fun drawn(right: RcFloatWord, bottom: RcFloatWord) =
  RcDraw4(RcOpcodes.DRAW_RECT, word(0f), word(0f), right, bottom)

/**
 * State layout [id] with [modifiers], publishing its size into [id] + 1 and [id] + 2, over
 * [branches].
 */
private fun measuredState(
  id: Int,
  modifiers: List<RcOperation>,
  vararg branches: List<RcOperation>,
): List<RcOperation> =
  listOf(
    RcIntegerConstant(id + 3, 0),
    RcStateLayout(id, -1, 0, 0, id + 3),
    *modifiers.toTypedArray(),
    RcComponentValue(RcComponentValue.WIDTH, id, id + 1),
    RcComponentValue(RcComponentValue.HEIGHT, id, id + 2),
    RcLayoutContent(id - 1),
    *branches.toList().flatten().toTypedArray(),
    END,
    END,
  )

/** State layout 100 over [branches], its index [indexId] written by [index]. */
private fun stateOver(
  index: List<RcOperation>,
  indexId: Int,
  vararg branches: List<RcOperation>,
) =
  document(
    *index.toTypedArray(),
    *rootLayout(
        RcStateLayout(100, -1, 0, 0, indexId),
        RcLayoutContent(99),
        *branches.toList().flatten().toTypedArray(),
        END,
        END,
      )
      .toTypedArray(),
  )

/** Box [id], as wide as its column and weighted in height. */
private fun weighted(id: Int) =
  measured(
    id,
    listOf(
      RcWidthModifier(RcDimensionType.FILL, word(1f)),
      RcHeightModifier(RcDimensionType.WEIGHT, word(1f)),
    ),
  )

/** A column over [children], [spacing] apart, filling 400 × 200, with its sizes fixed. */
private fun column(spacing: Float, vararg children: List<RcOperation>) =
  document(
      *rootLayout(
          RcColumnLayout(90, -1, 0, 0, word(spacing)),
          *fill.toTypedArray(),
          RcLayoutContent(89),
          *children.toList().flatten().toTypedArray(),
          END,
          END,
        )
        .toTypedArray(),
    )
    .hardcodeComponentSizes(400f, 200f)
