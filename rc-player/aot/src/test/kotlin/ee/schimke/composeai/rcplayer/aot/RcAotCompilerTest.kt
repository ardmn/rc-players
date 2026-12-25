package ee.schimke.composeai.rcplayer.aot

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcNamedVariable
import ee.schimke.composeai.rcplayer.protocol.RcValueIntegerExpressionChangeAction
import java.io.File
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue

val RcAotCompilerTest by testSuite {
  test("names are kotlin identifiers") {
    assertEquals(
      "AppcardIdealDefaultCompactRc",
      rcAotIdentifier("appcard__ideal__default__compact.rc"),
    )
    assertEquals("Rc3dCubeRc", rcAotIdentifier("3d-cube.rc"))
    assertEquals("USER_WEAR_M3_ON_PRIMARY", rcAotConstantName("USER:WearM3.onPrimary"))
    assertEquals("onPrimary", rcAotParameterName("USER:WearM3.onPrimary"))
  }

  test("literals round trip") {
    assertEquals("\"a\\\"b\\\\c\\\$d\\n\"", RcAotLiteralEmitter.stringLiteral("a\"b\\c\$d\n"))
    assertEquals("Float.fromBits(2143289344)", RcAotLiteralEmitter.floatLiteral(Float.NaN))
    assertEquals("Int.MIN_VALUE", RcAotLiteralEmitter.intLiteral(Int.MIN_VALUE))
    // Control characters are escaped; the rest of Latin-1 is written as itself.
    assertEquals("\"\\u0000\u00ffA\"", RcAotLiteralEmitter.latin1Literal(byteArrayOf(0, -1, 65)))
  }

  test("long strings are split below the class file constant limit") {
    val literal = RcAotLiteralEmitter.stringLiteral("x".repeat(70_000))
    assertTrue(literal.startsWith("(\""))
    assertEquals(3, Regex("\"x+\"").findAll(literal).count())
  }

  test("document mode writes constructor calls in chunks") {
    val output =
      RcAotCompiler.compile(
        "button.rc",
        button,
        RcAotOptions("p", RcAotMode.DOCUMENT, optimize = false, chunkChars = 500),
      )
    assertEquals("ButtonRc", output.functionName)
    assertEquals(RcDocumentCodec.decode(button).operations.size, output.operations)
    assertTrue("operations.add(RcRootLayout(" in output.source)
    assertTrue(Regex("private fun part\\d+").findAll(output.source).count() > 1)
    assertTrue("const val USER_WEAR_M3_PRIMARY: String = \"USER:WearM3.primary\"" in output.source)
  }

  test("bytes mode embeds the encoded document") {
    val output =
      RcAotCompiler.compile(
        "button.rc",
        button,
        RcAotOptions("p", RcAotMode.BYTES, optimize = false),
      )
    assertTrue("RcDocumentCodec.decode(bytes)" in output.source)
    assertTrue("operations.add(" !in output.source)
  }

  test("direct mode writes compose with typed named values") {
    val output = RcAotDirectCompiler.compile("button.rc", button, "p")
    assertTrue("primary: Color = Color(0xFFE9DDFF.toInt())" in output.source)
    assertTrue("mutableIntStateOf(0)" in output.source)
    // The click blocks sit beside the ordered modifiers; the state they write has to be reached.
    assertTrue(".clickable(" in output.source)
    assertTrue(".intValue = " in output.source)
    assertTrue("RcComposePlayer" !in output.source)
    assertTrue("drawPath(" in output.source)
  }

  test("direct mode exposes a named integer as a parameter") {
    val document = RcDocumentCodec.decode(button)
    val target =
      document.operations
        .filterIsInstance<RcValueIntegerExpressionChangeAction>()
        .first()
        .targetValueId
        .toInt()
    val named =
      document.copy(
        operations =
          listOf(RcNamedVariable(target, RcNamedVariable.INT_TYPE, "selected")) +
            document.operations,
      )
    val output = RcAotDirectCompiler.compile("b.rc", RcDocumentCodec.encode(named), "p")
    assertTrue("selected: Int = 0" in output.source)
    assertTrue("remember(selected) { mutableIntStateOf(selected) }" in output.source)
  }

  test("direct mode refuses what it cannot compile") {
    val appcard = File(corpus, "appcard__ideal__default__compact.rc").readBytes()
    val refusal =
      assertFailsWith<RcAotUnsupportedValue> { RcAotDirectCompiler.compile("a.rc", appcard, "p") }
    assertEquals("layout Image", refusal.message)
  }

  test("direct mode compiles keyframe lists and the animation clock") {
    val spinner = File("../aot-sample/fixtures/lottie/spinner.rc").readBytes()
    val source = RcAotDirectCompiler.compile("spinner.rc", spinner, "p").source
    assertTrue("val rcTime = rcAnimationTime()" in source, source)
    assertTrue("rcTime.value" in source)
    assertTrue(Regex("rcDeref\\(rcArray\\d+, ").containsMatchIn(source))
    assertTrue(
      Regex("private val rcArray\\d+: FloatArray = floatArrayOf\\(").containsMatchIn(source),
    )
  }

  test("direct mode without the clock keeps none") {
    val source = RcAotDirectCompiler.compile("button.rc", button, "p").source
    assertTrue("rcAnimationTime()" !in source)
  }
}

private val corpus = File("../../scripts/rc-catalog-corpus/corpus")

private val button = File(corpus, "button-filled__ideal__default__compact.rc").readBytes()
