package ee.schimke.composeai.rccreation.common

import de.infix.testBalloon.framework.core.testSuite
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

private const val CURRENT = 1_000
private const val SPARE = 100

/** Twice as much is more than an Int holds. */
private const val TOO_LONG_TO_DOUBLE = Int.MAX_VALUE / 2 + 1

val GrownCapacityTest by testSuite {
  test("an array is doubled where that is enough") {
    val capacity = grownCapacity(CURRENT, required = CURRENT + 1L, spare = SPARE)

    assertEquals(2 * CURRENT, capacity)
  }

  test("an array has the spare room where doubling is not enough") {
    val capacity = grownCapacity(CURRENT, required = 2L * CURRENT, spare = SPARE)

    assertEquals(2 * CURRENT + SPARE, capacity)
  }

  test("an array that is too long when doubled is the longest, so that the next writes fit") {
    val required = TOO_LONG_TO_DOUBLE + 1L

    val capacity = grownCapacity(TOO_LONG_TO_DOUBLE, required, spare = SPARE)

    assertEquals(LONGEST_ARRAY, capacity)
  }

  test("an array that is too long with the spare room is the longest") {
    val required = LONGEST_ARRAY - 1L

    assertEquals(LONGEST_ARRAY, grownCapacity(CURRENT, required, spare = SPARE))
  }

  test("more than the longest array is refused") {
    assertFailsWith<IllegalArgumentException> {
      grownCapacity(CURRENT, required = LONGEST_ARRAY + 1L, spare = SPARE)
    }
  }
}
