package ee.schimke.composeai.rctools

import de.infix.testBalloon.framework.core.testSuite
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

val OptionsTest by testSuite {
  test("options are read the POSIX way") {
    val options = Options.parse("abn:e:", listOf("-ab", "x", "-n3", "-e", "1", "-e2", "--", "-a"))
    assertEquals(listOf("x", "-a"), options.operands)
    assertEquals(3, options.whole('n', 0))
    assertEquals(listOf("1", "2"), options.all('e'))
    assertEquals(true, 'a' in options && 'b' in options)
  }

  test("- is a file, not an option") {
    assertEquals(listOf("-"), Options.parse("a", listOf("-")).operands)
  }

  test("in order, options end where a command starts") {
    val options = Options.parse("n:", listOf("-n", "1", "ls", "-l"), inOrder = true)
    assertEquals(listOf("ls", "-l"), options.operands)
  }

  for (wrong in listOf(listOf("-z"), listOf("-n"), listOf("--long"))) {
    test("refuses $wrong") {
      assertFailsWith<ToolFailure> { Options.parse("n:", wrong) }
    }
  }
}
