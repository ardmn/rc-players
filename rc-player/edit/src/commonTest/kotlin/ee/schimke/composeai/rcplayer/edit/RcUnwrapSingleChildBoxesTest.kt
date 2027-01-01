package ee.schimke.composeai.rcplayer.edit

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcComponentValue
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDrawToBitmap
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaddingModifier
import ee.schimke.composeai.rcplayer.protocol.RcRowLayout
import ee.schimke.composeai.rcplayer.protocol.RcScrollModifier
import ee.schimke.composeai.rcplayer.protocol.RcStateLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextStyle
import ee.schimke.composeai.rcplayer.protocol.RcTextStyleProperty
import ee.schimke.composeai.rcplayer.protocol.RcVisibilityModifier
import ee.schimke.composeai.rcplayer.protocol.RcWidthInModifier
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import ee.schimke.composeai.rcplayer.protocol.RcZIndexModifier
import kotlin.test.assertEquals
import kotlin.test.assertSame

val RcUnwrapSingleChildBoxesTest by testSuite {
  test("boxes without a size leave their child, however many there are") {
    val value = RcFloatConstant(70, one)
    assertUnwraps(
      from = boxed(20, content = listOf(value) + boxed(21, content = boxed(30, exact))),
      to = listOf(value) + boxed(30, exact),
    )
  }

  test("a box that fills goes when its child fills too") {
    assertUnwraps(
      from = boxed(20, fill, content = boxed(30, fill, padding)),
      to = boxed(30, fill, padding),
    )
  }

  test("a weighted box hands its weight to a child that fills it") {
    assertUnwraps(
      from = boxed(20, weight, content = boxed(30, padding, fill)),
      to = boxed(30, padding, weight),
    )
  }

  test("what measured the box measures its child") {
    assertUnwraps(
      from =
        boxed(20, RcComponentValue(RcComponentValue.WIDTH, 20, 71), content = boxed(30, exact)) +
          RcComponentValue(RcComponentValue.HEIGHT, -980, 72),
      to =
        listOf(RcComponentValue(RcComponentValue.WIDTH, 30, 71)) +
          boxed(30, exact) +
          RcComponentValue(RcComponentValue.HEIGHT, 30, 72),
    )
  }

  test("a measurement of no component stays one") {
    val unbound = RcComponentValue(RcComponentValue.WIDTH, -1, 71)
    assertUnwraps(
      from =
        listOf(RcBoxLayout(20, -1, 0, 0), RcLayoutContent(-1)) +
          boxed(30, exact) +
          listOf(END, END, unbound),
      to = boxed(30, exact) + unbound,
    )
  }

  val style = RcTextStyle(listOf(RcTextStyleProperty.IntValue(1, 5)))
  val halfWidth = RcWidthModifier(RcDimensionType.FILL, RcFloatWord.literal(0.5f))
  val weightedHeight = RcHeightModifier(RcDimensionType.WEIGHT, one)
  val fillHeight = RcHeightModifier(RcDimensionType.FILL, one)
  val kept: Map<String, List<RcOperation>> =
    mapOf(
      "has two children" to boxed(20, content = boxed(30) + boxed(31)),
      "has none" to boxed(20),
      "has a modifier" to boxed(20, padding, content = boxed(30)),
      "has a size of its own" to boxed(20, exact, content = boxed(30, fill)),
      "fills around a child that doesn't" to boxed(20, fill, content = boxed(30, exact)),
      "fills half" to boxed(20, halfWidth, content = boxed(30, halfWidth)),
      "has no size around a child that fills" to boxed(20, content = boxed(30, fill)),
      "is weighted across its row" to boxed(20, weightedHeight, content = boxed(30, fillHeight)),
      "has no share of its row" to
        boxed(20, RcWidthModifier(RcDimensionType.WEIGHT, zero), content = boxed(30, fill)),
      "has a weight that can change" to
        boxed(
          20,
          RcWidthModifier(RcDimensionType.WEIGHT, RcFloatWord(0x7fc00000 or 70)),
          content = boxed(30, fill),
        ),
      "is animated" to
        listOf(RcBoxLayout(20, 5, 0, 0), RcLayoutContent(-980)) + boxed(30) + listOf(END, END),
      "holds more than values" to boxed(20, content = listOf(style) + boxed(30)),
      "holds a child that can be gone" to boxed(20, content = boxed(30, RcVisibilityModifier(70))),
      "holds a child with a z-index" to boxed(20, content = boxed(30, RcZIndexModifier(one))),
      "holds a child with a limit to its size" to
        boxed(20, fill, content = boxed(30, RcWidthInModifier(one, one), fill)),
      "holds a child that scrolls" to
        boxed(
          20,
          fill,
          content =
            boxed(
              30,
              RcScrollModifier(RcScrollModifier.HORIZONTAL, zero, zero, zero),
              END,
              fill,
            ),
        ),
      "is drawn into a bitmap" to
        boxed(20, content = boxed(30)) + RcDrawToBitmap(90, RcDrawToBitmap.MODE_COMPONENT_ID, 20),
      "holds a state layout" to
        boxed(
          20,
          content =
            listOf(RcStateLayout(30, -1, 0, 0, indexId = 0), RcLayoutContent(-970)) +
              boxed(31) +
              listOf(END, END),
        ),
      "has its child's position read" to
        boxed(20, content = boxed(30)) + RcComponentValue(RcComponentValue.LOCAL_X, 30, 71),
    )
  for ((name, content) in kept) {
    test("a box that $name stays") {
      val source = inRow(content)
      assertSame(source, source.unwrapSingleChildBoxes())
    }
  }

  test("a state layout's branch stays") {
    val source =
      document(
        *rootLayout(
            RcStateLayout(10, -1, 0, 0, indexId = 0),
            RcLayoutContent(9),
            *boxed(20, content = boxed(30)).toTypedArray(),
            END,
            END,
          )
          .toTypedArray(),
      )
    assertSame(source, source.unwrapSingleChildBoxes())
  }
}

private val zero = RcFloatWord.literal(0f)
private val one = RcFloatWord.literal(1f)
private val exact = RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(20f))
private val fill = RcWidthModifier(RcDimensionType.FILL, one)
private val weight = RcWidthModifier(RcDimensionType.WEIGHT, RcFloatWord.literal(2f))
private val padding = RcPaddingModifier(one, one, one, one)

private fun boxed(
  id: Int,
  vararg modifiers: RcOperation,
  content: List<RcOperation> = emptyList(),
): List<RcOperation> =
  listOf(RcBoxLayout(id, -1, 0, 0), *modifiers, RcLayoutContent(id - 1000)) +
    content +
    listOf(END, END)

private fun inRow(content: List<RcOperation>) =
  document(
    *rootLayout(
        RcRowLayout(10, -1, 0, 0, RcFloatWord.literal(0f)),
        RcLayoutContent(9),
        *content.toTypedArray(),
        END,
        END,
      )
      .toTypedArray(),
  )

private fun assertUnwraps(from: List<RcOperation>, to: List<RcOperation>) =
  assertEquals(
    inRow(to).operations,
    assertRoundTrips(inRow(from).unwrapSingleChildBoxes()).operations,
  )
