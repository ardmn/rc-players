package ee.schimke.composeai.rctools

import de.infix.testBalloon.framework.core.testSuite
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

val PosixTest by testSuite {
  for ((pattern, text, found) in
    listOf(
      Triple("a|ab|abc", "xabcd", "abc"),
      Triple("(a|ab)(c|bcd)", "abcd", "abcd"),
      Triple("(a*)*", "aab", "aa"),
      Triple("(a*)+b", "aab", "aab"),
      Triple("x**", "axx", ""),
      Triple("[]a]+", "b]a]", "]a]"),
      Triple("[^]a]+", "]bc]", "bc"),
      Triple("[a\\]+", "a\\b", "a\\"),
      Triple("a{2,3}", "aaaa", "aaa"),
      Triple("a{,2}", "aaaa", "aa"),
      Triple("a{x", "a{x", "a{x"),
      Triple("(.)\\1", "abccd", "cc"),
      Triple("(a*)\\1", "aaaaa", "aaaa"),
      Triple("(a|ab)(bc|c)?\\1", "abab", "abab"),
      Triple("\\<b\\w*\\>", "ab bc", "bc"),
      Triple("^.$", "\uD83C\uDF89", "\uD83C\uDF89"),
      Triple("[[:digit:][.-.]]+", "a1-2", "1-2"),
    )) {
    test("$pattern in $text") {
      assertEquals(found, posixPattern(pattern, Syntax.EXTENDED).find(text)?.value)
    }
  }

  for (pattern in listOf("[a", "(a", "[b-a]", "a{3,2}", "a\\", "[[:none:]]", "\\1(a)")) {
    test("$pattern is a mistake") {
      assertFailsWith<ToolFailure> { posixPattern(pattern, Syntax.EXTENDED) }
    }
  }

  for (pattern in listOf("(a|b)*c", "((a*)*)*c", "a.*b.*c", "([ab]+)+$|c")) {
    test("$pattern reads a long text without running out of time or stack") {
      val text = "ab".repeat(50_000)
      assertEquals(pattern.endsWith("$|c"), posixPattern(pattern, Syntax.EXTENDED).matches(text))
      assertEquals(
        text.length + 1,
        posixPattern("$pattern|.*c", Syntax.EXTENDED).find(text + "c")?.value?.length,
      )
    }
  }
}
