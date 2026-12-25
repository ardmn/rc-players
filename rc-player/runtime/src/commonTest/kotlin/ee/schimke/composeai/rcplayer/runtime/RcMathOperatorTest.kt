package ee.schimke.composeai.rcplayer.runtime

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import kotlin.test.assertEquals

/**
 * `FRACT`, `MIN`, `MAX`, `CLAMP`, `A_MIN` and `A_MAX` as AndroidX's `AnimatedFloatExpression`
 * computes them with Java's `(int)` cast and `Math.min` / `Math.max` (AnimatedFloatExpression.java
 * :903, :907, :987, :1022, :1037, :1163 at androidx 4cd983e9), where Java orders -0 below 0. The
 * Swift player's `NativeSwiftMathOperatorTests` checks the same cases.
 */
val RcMathOperatorTest by testSuite {
  testSuite("fract keeps the operands sign") {
    for ((value, expected) in FRACT_RESULTS) {
      test("$value") {
        val actual = evaluate(listOf(RcFloatWord.literal(value), operator(FRACT)))

        assertEquals(expected, actual, "fract($value)")
      }
    }
  }

  test("fract past int subtracts the saturated integer") {
    val pastInt = 3e9f

    val actual = evaluate(listOf(RcFloatWord.literal(pastInt), operator(FRACT)))

    assertEquals(pastInt - Int.MAX_VALUE.toFloat(), actual)
  }

  test("min and max order negative zero below zero") {
    val cases =
      listOf(
        Triple(MIN, 0f to -0f, -0f),
        Triple(MIN, -0f to 0f, -0f),
        Triple(MAX, 0f to -0f, 0f),
        Triple(MAX, -0f to 0f, 0f),
      )

    for ((operation, operands, expected) in cases) {
      val actual =
        evaluate(
          listOf(
            RcFloatWord.literal(operands.first),
            RcFloatWord.literal(operands.second),
            operator(operation),
          ),
        )

      assertEquals(expected.toRawBits(), actual.toRawBits(), "operator $operation of $operands")
    }
  }

  test("clamp orders negative zero below zero") {
    val positiveZeroValue = 0f
    val upperBound = 1f
    val negativeZeroLowerBound = -0f

    val actual =
      evaluate(
        listOf(
          RcFloatWord.literal(positiveZeroValue),
          RcFloatWord.literal(upperBound),
          RcFloatWord.literal(negativeZeroLowerBound),
          operator(CLAMP),
        ),
      )

    assertEquals(positiveZeroValue.toRawBits(), actual.toRawBits())
  }

  test("array max and min fold negative zero below zero") {
    val cases =
      listOf(
        Triple(A_MAX, floatArrayOf(-0f, 0f), 0f),
        Triple(A_MIN, floatArrayOf(0f, -0f), -0f),
        Triple(A_MAX, floatArrayOf(), 0f),
        Triple(A_MIN, floatArrayOf(3f, -1f, 2f), -1f),
      )

    for ((operation, list, expected) in cases) {
      val evaluator = RcFloatExpressionEvaluator(arrays = { id -> list.takeIf { id == ARRAY_ID } })

      val actual = evaluator.evaluate(listOf(arrayReference(ARRAY_ID), operator(operation)))

      assertEquals(
        expected.toRawBits(),
        actual.toRawBits(),
        "operator $operation over ${list.toList()}",
      )
    }
  }
}

/** AndroidX `OP_MIN`, `OP_MAX`, `OP_CLAMP`, `OP_A_MAX`, `OP_A_MIN`, `OP_FRACT`: `OFFSET + n`. */
private const val MIN = 6

private const val MAX = 7

private const val CLAMP = 27

private const val A_MAX = 33

private const val A_MIN = 34

private const val FRACT = 53

/** The quiet-NaN bits a reference word carries its id under. */
private const val NAN_BOX = 0xff800000.toInt()

/** An id in AndroidX's array region (`0x200000`), as a document's float list has. */
private const val ARRAY_ID = 0x200000 or 1

/** AndroidX `AnimatedFloatExpressionTest:385-386`'s 1.2 and -1.2, and a fraction alone. */
private val FRACT_RESULTS = listOf(1.2f to 1.2f - 1, -1.2f to -1.2f - -1, -0.25f to -0.25f)

private fun evaluate(words: List<RcFloatWord>): Float =
  RcFloatExpressionEvaluator().evaluate(expression = words)

private fun operator(operation: Int): RcFloatWord =
  RcFloatExpressionEvaluator.operatorWord(RcFloatExpressionEvaluator.OFFSET + operation)

/** The NaN-boxed word that names array [id]. */
private fun arrayReference(id: Int): RcFloatWord = RcFloatWord(NAN_BOX or id)
