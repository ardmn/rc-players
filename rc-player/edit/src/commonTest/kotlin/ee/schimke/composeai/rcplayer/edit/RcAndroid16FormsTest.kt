package ee.schimke.composeai.rcplayer.edit

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcBoxLayout
import ee.schimke.composeai.rcplayer.protocol.RcCanvasContent
import ee.schimke.composeai.rcplayer.protocol.RcCanvasLayout
import ee.schimke.composeai.rcplayer.protocol.RcClickModifier
import ee.schimke.composeai.rcplayer.protocol.RcComponentValue
import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatExpression
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeaderProperty
import ee.schimke.composeai.rcplayer.protocol.RcHeaderValue
import ee.schimke.composeai.rcplayer.protocol.RcHeightInModifier
import ee.schimke.composeai.rcplayer.protocol.RcHeightModifier
import ee.schimke.composeai.rcplayer.protocol.RcHostAction
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcOffsetModifier
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcPaddingModifier
import ee.schimke.composeai.rcplayer.protocol.RcRoundedClipRectModifier
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcTextLayout
import ee.schimke.composeai.rcplayer.protocol.RcWidthModifier
import ee.schimke.composeai.rcplayer.runtime.RcFloatExpressionEvaluator
import kotlin.test.assertEquals
import kotlin.test.assertSame
import kotlin.test.assertTrue

val RcAndroid16FormsTest by testSuite {
  testSuite("clicks") {
    test("an outer click moves to the parts without a click of their own") {
      val card =
        clickable(10, OPEN, box(11), clickable(12, TOGGLE), box(13)).let { document(*it.root()) }
      assertEquals(mapOf(11 to OPEN, 12 to TOGGLE, 13 to OPEN), card.innermostClicks().clicks())
      assertRoundTrips(card.innermostClicks())
    }

    test("it goes round a part that holds a click, at any depth") {
      val row = box(20, *(box(21) + clickable(22, TOGGLE)).toTypedArray())
      val card = document(*clickable(10, OPEN, row, box(30)).root())
      assertEquals(mapOf(21 to OPEN, 22 to TOGGLE, 30 to OPEN), card.innermostClicks().clicks())
    }

    test("a click inside a click inside a click keeps each to its own part") {
      val inner = clickable(20, TOGGLE, box(21), clickable(22, STEP))
      val card = document(*clickable(10, OPEN, box(11), inner).root())
      assertEquals(mapOf(11 to OPEN, 21 to TOGGLE, 22 to STEP), card.innermostClicks().clicks())
    }

    test("a canvas takes the click itself, not its drawing") {
      val canvas =
        listOf(RcCanvasLayout(20, -1), RcLayoutContent(21), RcCanvasContent(-3), END, END, END)
      val card = document(*clickable(10, OPEN, canvas, clickable(12, TOGGLE)).root())
      assertEquals(mapOf(20 to OPEN, 12 to TOGGLE), card.innermostClicks().clicks())
    }

    test("a picture filling a box under a control takes no click") {
      val filling =
        listOf(
          RcWidthModifier(RcDimensionType.FILL, RcFloatWord.literal(1f)),
          RcHeightModifier(RcDimensionType.FILL, RcFloatWord.literal(1f)),
        )
      val picture = box(11).let { it.take(1) + filling + it.drop(1) }
      val stack = document(*clickable(10, OPEN, picture, clickable(12, TOGGLE), box(13)).root())
      assertEquals(mapOf(12 to TOGGLE, 13 to OPEN), stack.innermostClicks().clicks())
    }

    test("a picture filling a padded part of a box keeps the click, unless that part fills it") {
      val one = RcFloatWord.literal(1f)
      val filling =
        listOf(
          RcWidthModifier(RcDimensionType.FILL, one),
          RcHeightModifier(RcDimensionType.FILL, one),
        )
      val padding = RcPaddingModifier(one, one, one, one)
      val picture = box(14).let { it.take(1) + filling + it.drop(1) }
      fun part(sizes: List<RcOperation>) =
        box(11, *picture.toTypedArray()).let { it.take(1) + sizes + padding + it.drop(1) }
      fun clicks(part: List<RcOperation>) =
        document(*clickable(10, OPEN, part, clickable(12, TOGGLE)).root())
          .innermostClicks()
          .clicks()
      assertEquals(mapOf(12 to TOGGLE, 14 to OPEN), clicks(part(emptyList())))
      assertEquals(mapOf(12 to TOGGLE), clicks(part(filling)))
    }

    test("a label placed over a control by its padding takes the click without it") {
      val zero = RcFloatWord.literal(0f)
      val placed = RcPaddingModifier(RcFloatWord.literal(40f), RcFloatWord.literal(60f), zero, zero)
      val label = box(11, *box(14).toTypedArray()).let { it.take(1) + placed + it.drop(1) }
      val stack = document(*clickable(10, OPEN, clickable(12, TOGGLE), label).root())
      assertEquals(mapOf(12 to TOGGLE, 14 to OPEN), stack.innermostClicks().clicks())
    }

    test("what lies under a touch target takes no click, and what is beside it does") {
      fun sized(part: List<RcOperation>, size: Float) =
        part.take(1) +
          RcWidthModifier(RcDimensionType.EXACT, RcFloatWord.literal(size)) +
          RcHeightModifier(RcDimensionType.EXACT, RcFloatWord.literal(size)) +
          part.drop(1)
      fun at(id: Int, left: Float, part: List<RcOperation>): List<RcOperation> {
        val zero = RcFloatWord.literal(0f)
        val padding = RcPaddingModifier(RcFloatWord.literal(left), zero, zero, zero)
        return listOf(RcBoxLayout(id, -1, 1, 4), padding) + box(id, *part.toTypedArray()).drop(1)
      }
      val target = at(20, 10f, sized(clickable(21, TOGGLE), 48f))
      val icon = at(30, 20f, sized(box(31), 24f))
      val beside = at(40, 60f, sized(box(41), 24f))
      val label = at(50, 40f, box(51))
      val stack = document(*clickable(10, OPEN, icon, beside, label, target).root())
      assertEquals(mapOf(21 to TOGGLE, 41 to OPEN), stack.innermostClicks().clicks())
    }

    test("a component with two clicks keeps both where they are") {
      val single = clickable(10, OPEN, box(11), clickable(12, TOGGLE))
      val second = listOf(RcClickModifier, RcHostAction(STEP), END)
      val card = document(*(single.take(1) + second + single.drop(1)).root())
      assertSame(card, card.innermostClicks())
    }

    test("clicks that hold no other are left alone") {
      val card = document(*(clickable(10, OPEN, box(11)) + clickable(12, TOGGLE)).root())
      assertSame(card, card.innermostClicks())
    }

    test("only an Android 16 widget that asks for it is rewritten") {
      val card = document(*clickable(10, OPEN, box(11), clickable(12, TOGGLE)).root())
      val asked = setOf(RcApproximation.INNERMOST_CLICK)
      val moved = mapOf(11 to OPEN, 12 to TOGGLE)
      val kept = mapOf(10 to OPEN, 12 to TOGGLE)
      assertEquals(moved, card.adaptTo(RcTargetProfiles.WIDGETS_V6, asked).document.clicks())
      assertEquals(kept, card.adaptTo(RcTargetProfiles.WIDGETS_V6).document.clicks())
      assertEquals(kept, card.adaptTo(RcTargetProfiles.WIDGETS_V7, asked).document.clicks())
    }
  }

  testSuite("clips") {
    for ((name, operator) in listOf("divided by two" to 4, "times a half" to 3)) {
      test("half the shorter side, $name, becomes a radius that always fills it") {
        val half = RcFloatWord.literal(if (operator == 4) 2f else 0.5f)
        val clip = pill(half, operator).adapted()
        assertTrue(clip.topStart.value > 4000f, "$clip")
        assertEquals(1, setOf(clip.topStart, clip.topEnd, clip.bottomStart, clip.bottomEnd).size)
      }
    }

    test("a radius worked out from the size in another way is kept") {
      val third = pill(RcFloatWord.literal(3f), 4)
      assertEquals(ref(202), third.adapted().topStart)
    }

    test("one corner alone is kept, as its limit is the whole side") {
      val document = pill(RcFloatWord.literal(2f), 4, others = RcFloatWord.literal(0f))
      assertEquals(ref(202), document.adapted().topStart)
    }

    test("half of another component's side is kept") {
      val document = pill(RcFloatWord.literal(2f), 4, measured = 12)
      assertEquals(ref(202), document.adapted().topStart)
    }

    test("Android 17 keeps the radius") {
      val document = pill(RcFloatWord.literal(2f), 4)
      assertEquals(ref(202), document.adapted(RcTargetProfiles.WIDGETS_V7).topStart)
    }
  }

  testSuite("offsets") {
    val moved = document(*offset(RcFloatWord.literal(-8f), RcFloatWord.literal(0f)).root())

    test("a literal offset is read from a constant") {
      val adapted = moved.adaptTo(RcTargetProfiles.WIDGETS_V6).document
      val offset = adapted.operations.filterIsInstance<RcOffsetModifier>().single()
      val constants =
        adapted.operations.filterIsInstance<RcFloatConstant>().associate { it.id to it.value.value }
      assertEquals(-8f, constants[offset.x.referencedId])
      assertEquals(0f, constants[offset.y.referencedId])
      assertRoundTrips(adapted)
    }

    test("Android 17 keeps the literal") {
      val adapted = moved.adaptTo(RcTargetProfiles.WIDGETS_V7).document
      assertTrue(adapted.operations.none { it is RcFloatConstant })
    }
  }

  testSuite("weights") {
    val weight = RcHeightModifier(RcDimensionType.WEIGHT, RcFloatWord.literal(1f))
    val fromZero = RcHeightInModifier(RcFloatWord.literal(0f), RcFloatWord.literal(16384f))

    test("a weighted height is never less than none") {
      assertEquals(listOf(fromZero), heights(weight))
    }

    test("a weight with bounds keeps them") {
      val bounds = RcHeightInModifier(RcFloatWord.literal(20f), RcFloatWord.literal(40f))
      assertEquals(listOf(bounds), heights(weight, bounds))
    }

    test("another size and Android 17 are left alone") {
      val fill = RcHeightModifier(RcDimensionType.FILL, RcFloatWord.literal(1f))
      assertEquals(emptyList(), heights(fill))
      assertEquals(emptyList(), heights(weight, target = RcTargetProfiles.WIDGETS_V7))
    }
  }

  testSuite("ellipses") {
    test("the text's own padding is taken off its width") {
      val text = text(10).toMutableList()
      val side = RcFloatWord.literal(10f)
      text.add(1, RcPaddingModifier(side, side, side, side))
      val document = document(RcTextData(100, "Living room"), *text.root())
      val written = document.withEllipsesWritten(mapOf(10 to 110f), tenPerCharacter)
      assertEquals(listOf("Living r…"), written.lines())
    }

    test("padding in dp is scaled by the density") {
      val padded = paddedInDp("Living room")
      val written = padded.withEllipsesWritten(mapOf(10 to 130f), tenPerCharacter, density = 2f)
      assertEquals(listOf("Living r…"), written.lines())
    }

    test("padding in dp with no density given leaves the text alone") {
      val padded = paddedInDp("Living room")
      assertSame(padded, padded.withEllipsesWritten(mapOf(10 to 110f), tenPerCharacter))
    }

    test("a line too long for its width ends in an ellipsis") {
      assertEquals("Living r…", shown("Living room", width = 90f))
    }

    test("a space before the ellipsis is dropped") {
      assertEquals("Living…", shown("Living room", width = 80f))
    }

    test("a line that fits is left alone") {
      val document = line("Living room")
      assertSame(document, document.withEllipsesWritten(mapOf(10 to 110f), tenPerCharacter))
    }

    test("the ellipsis goes where the overflow puts it") {
      val start = RcTextLayout.OVERFLOW_START_ELLIPSIS
      val middle = RcTextLayout.OVERFLOW_MIDDLE_ELLIPSIS
      assertEquals("…ing room", shown("Living room", width = 90f, overflow = start))
      assertEquals("Livi…room", shown("Living room", width = 90f, overflow = middle))
    }

    test("an emoji is never cut in half") {
      assertEquals("ab…", shown("ab\uD83D\uDCA1cd", width = 40f))
    }

    test("two lines, a clipped line and an unknown width are left alone") {
      assertEquals("Living room", shown("Living room", width = 50f, maxLines = 2))
      val clip = RcTextLayout.OVERFLOW_CLIP
      assertEquals("Living room", shown("Living room", width = 50f, overflow = clip))
      assertEquals("Living room", shown("Living room", width = null))
    }

    test("a text a host can change is left alone") {
      val named = RcNamedVariable(100, RcNamedVariable.STRING_TYPE, "USER:name")
      val document = document(named, *line("Living room").operations.toTypedArray())
      assertSame(document, document.withEllipsesWritten(mapOf(10 to 50f), tenPerCharacter))
    }

    test("a text drawn whole elsewhere keeps its words") {
      val texts = text(10) + text(11)
      val document = document(RcTextData(100, "Living room"), *texts.root())
      val written = document.withEllipsesWritten(mapOf(10 to 90f, 11 to 200f), tenPerCharacter)
      assertEquals(listOf("Living r…", "Living room"), written.lines())
      assertRoundTrips(written)
    }
  }
}

private const val OPEN = 1
private const val TOGGLE = 2
private const val STEP = 3

/** [words] with 10 dp of padding on each side, in a document whose sizes are in dp. */
private fun paddedInDp(words: String): RcDocument {
  val side = RcFloatWord.literal(10f)
  val text = text(10).toMutableList()
  text.add(1, RcPaddingModifier(side, side, side, side))
  val behavior = RcHeaderValue.IntValue(RcHeader.DENSITY_BEHAVIOR_DP)
  val property = RcHeaderProperty(RcHeader.DOC_DENSITY_BEHAVIOR, behavior)
  return document(RcTextData(100, words), *text.root()).let {
    it.copy(header = it.header.copy(properties = it.header.properties + property))
  }
}

private val tenPerCharacter = RcTextWidth { text, _, _ -> text.length * 10f }

private fun List<RcOperation>.root(): Array<RcOperation> =
  rootLayout(*toTypedArray()).toTypedArray()

private fun clickable(id: Int, action: Int, vararg content: List<RcOperation>): List<RcOperation> =
  listOf(RcBoxLayout(id, -1, 1, 4), RcClickModifier, RcHostAction(action), END) +
    RcLayoutContent(id - 1000) +
    content.toList().flatten() +
    listOf(END, END)

/** The action a tap on each clickable component runs. */
private fun RcDocument.clicks(): Map<Int, Int> = buildMap {
  operations.forEachIndexed { index, operation ->
    if (operation !is RcClickModifier) return@forEachIndexed
    val component = operations.take(index).last { it.declaredComponentId() != null }
    val id = checkNotNull(component.declaredComponentId())
    assertTrue(id !in this, "one click on $id")
    put(id, (operations[index + 1] as RcHostAction).actionId)
  }
}

private fun ref(id: Int) = RcFloatWord(0x7fc00000 or id)

/** Box 10, clipped by a radius worked out from the sides of the component [measured]. */
private fun pill(
  half: RcFloatWord,
  operator: Int,
  others: RcFloatWord = ref(202),
  measured: Int = 10,
): RcDocument {
  fun code(id: Int) =
    RcFloatExpressionEvaluator.operatorWord(RcFloatExpressionEvaluator.OFFSET + id)
  return document(
    *listOf(
        RcFloatExpression(202, listOf(ref(200), ref(201), code(6), half, code(operator)), null),
        RcBoxLayout(10, -1, 0, 0),
        RcRoundedClipRectModifier(ref(202), others, others, others),
        RcComponentValue(RcComponentValue.WIDTH, measured, 200),
        RcComponentValue(RcComponentValue.HEIGHT, measured, 201),
        RcLayoutContent(11),
        END,
        END,
        RcBoxLayout(12, -1, 0, 0),
        RcLayoutContent(13),
        END,
        END,
      )
      .root(),
  )
}

private fun RcDocument.adapted(
  target: RcTargetProfile = RcTargetProfiles.WIDGETS_V6,
): RcRoundedClipRectModifier =
  adaptTo(target).document.operations.filterIsInstance<RcRoundedClipRectModifier>().single()

private fun heights(
  vararg modifiers: RcOperation,
  target: RcTargetProfile = RcTargetProfiles.WIDGETS_V6,
): List<RcHeightInModifier> =
  assertRoundTrips(document(*box(*modifiers).root()).adaptTo(target).document)
    .operations
    .filterIsInstance<RcHeightInModifier>()

private fun offset(x: RcFloatWord, y: RcFloatWord): List<RcOperation> = box(RcOffsetModifier(x, y))

private fun box(vararg modifiers: RcOperation): List<RcOperation> =
  listOf(RcBoxLayout(10, -1, 0, 0), *modifiers, RcLayoutContent(11), END, END)

private fun text(
  id: Int,
  overflow: Int = RcTextLayout.OVERFLOW_ELLIPSIS,
  maxLines: Int = 1,
): List<RcOperation> =
  listOf(
    RcTextLayout(
      id,
      -1,
      100,
      -1,
      RcFloatWord.literal(20f),
      0,
      RcFloatWord.literal(400f),
      -1,
      RcTextLayout.ALIGN_START,
      overflow,
      maxLines,
    ),
    RcLayoutContent(id - 1000),
    END,
    END,
  )

private fun line(
  value: String,
  overflow: Int = RcTextLayout.OVERFLOW_ELLIPSIS,
  maxLines: Int = 1,
): RcDocument = document(RcTextData(100, value), *text(10, overflow, maxLines).root())

private fun shown(
  value: String,
  width: Float?,
  overflow: Int = RcTextLayout.OVERFLOW_ELLIPSIS,
  maxLines: Int = 1,
): String =
  line(value, overflow, maxLines)
    .withEllipsesWritten(listOfNotNull(width).associateBy { 10 }, tenPerCharacter)
    .lines()
    .single()

private fun RcDocument.lines(): List<String> {
  val texts = operations.filterIsInstance<RcTextData>().associate { it.id to it.text }
  return operations.filterIsInstance<RcTextLayout>().map { texts.getValue(it.textId) }
}
