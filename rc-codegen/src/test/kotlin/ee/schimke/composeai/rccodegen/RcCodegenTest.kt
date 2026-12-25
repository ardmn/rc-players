package ee.schimke.composeai.rccodegen

import androidx.compose.remote.generator.RemoteSerializationCodeGenerator
import de.infix.testBalloon.framework.core.testSuite
import java.nio.file.Path
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

val RcCodegenTest by testSuite {
  /**
   * The fork's schema, local patches included, passes upstream's own validation: what
   * `:compose:remote:remote-generator:updateGeneratedCode` runs in androidx-main. Its entry point
   * is `internal`, so it is reached by name.
   */
  test("schema passes upstream validation") {
    val updater = Class.forName("androidx.compose.remote.generator.AndroidXCodegenUpdater")
    updater.getMethod("main", Array<String>::class.java).invoke(null, arrayOf(root.toString()))
  }

  /**
   * The schema's field conditions name every value they compare against: a number in one would be
   * copied into generated Swift as a wire magic number. Zero stays, as the test of a flag.
   */
  test("conditions name every value") {
    val conditions =
      (schema.operations.flatMap { it.fields } + schema.structs.values.flatMap { it.fields })
        .flatMap { field ->
          listOfNotNull(field.presentIf) +
            field.conditionalTypes.map { it.condition } +
            field.conditionalRoles.map { it.condition }
        }
    val literal = Regex("""(?<![\w.])(?:0x[0-9A-Fa-f]+|[1-9][0-9]*)(?![\w.])""")
    val offending = conditions.filter { literal.containsMatchIn(it) }
    assertTrue(offending.isEmpty(), "conditions with bare numbers: $offending")
    val names =
      Regex("""\b[A-Z][A-Z0-9_]+\b""").findAll(conditions.joinToString(" ")).map { it.value }
    val unknown = names.toSet() - schema.conditionConstants.keys
    assertTrue(unknown.isEmpty(), "conditions name unknown constants: $unknown")
  }

  /** Every value RcCreation writes comes from the schema, through the bindings: none by hand. */
  test("bindings carry every value the writer needs") {
    val swift = swift()
    for (declaration in
      listOf(
        "public static let noId: Int32 = -1",
        "public static let magicNumber: Int32 = 76283904",
        "public static let roundedRectangle: Int32 = 2",
        "public static let version1: Int32 = 1",
        "public enum ComponentVisibility",
        "public static let gone: Int32 = 0",
        "public static let inlineValueShift: Int32 = 16",
        "public enum FloatExpressionOperator",
        "public enum IntegerExpressionOperator",
      )) {
      assertTrue(declaration in swift, "missing: $declaration")
    }
  }

  test("generation is deterministic") {
    assertEquals(swift(), swift())
  }

  test("swift uses no foundation") {
    val target = RcCodegenMain.allTargets().first { it.id == "swift" }
    val swift = target.generate(schema).values.single()
    assertFalse("import Foundation" in swift, "imports Foundation")
    assertFalse("NSError(" in swift, "throws NSError")
    val code = swift.lines().filterNot { it.trim().startsWith("//") }.joinToString("\n")
    assertFalse(Regex("""\bData\b""").containsMatchIn(code), "uses Data")
    assertTrue(
      "enum WireError: Error, Equatable, Hashable, Sendable" in swift,
      "defines the typed error",
    )
    assertFalse(Regex("""throws(?!\(WireError\))""").containsMatchIn(swift), "untyped throws")
  }

  /**
   * The portable Swift bindings carry no wire magic numbers: every number other than 0 and 1 is in
   * a named definition (`static let`, an enum case) or an error code. AGENTS.md's rule for native
   * wire constants, held over the whole generated file.
   */
  test("swift names every number") {
    val target = RcCodegenMain.allTargets().first { it.id == "swift" }
    val number = Regex("""(?<![\w.])(0x[0-9A-Fa-f_]+|\d[\d_]*)(?![\w.])""")
    val offending =
      target.generate(schema).values.single().lines().withIndex().filter { (_, raw) ->
        val line = raw.trim()
        if (line.startsWith("//") || "#available(" in line || "static let" in line) {
          return@filter false
        }
        if (Regex("""case \w+ = -?\d+""").matches(line)) return@filter false
        val code =
          line.replace(Regex(""""(?:[^"\\]|\\.)*""""), "\"\"").replace(Regex("""code: \d+"""), "")
        number.findAll(code).any { it.value != "0" && it.value != "1" }
      }
    assertTrue(
      offending.isEmpty(),
      "numbers in generated Swift: ${offending.take(5).map { "${it.index + 1}: ${it.value.trim()}" }}",
    )
  }

  test("swift operations are a closed enum") {
    val swift =
      RcCodegenMain.allTargets().first { it.id == "swift" }.generate(schema).values.single()
    assertTrue("public enum WireOperation: Equatable, Hashable, Sendable" in swift)
    assertTrue("public var operations: [WireOperation]" in swift)
    assertFalse("[RemoteOperation]" in swift, "existential operations")
    assertFalse("MAX_OPERATION_COUNT" in swift, "SCREAMING_SNAKE document limits")
  }

  test("target ids are unique") {
    val ids = RcCodegenMain.allTargets().map { it.id }
    assertEquals(ids.distinct(), ids)
  }
}

private val schema = RemoteSerializationCodeGenerator.loadBundledSchema()

/** The repository root: Gradle runs tests from the module's directory. */
private val root: Path = Path.of("").toAbsolutePath().parent

private fun swift(): String =
  RcCodegenMain.allTargets().first { it.id == "swift" }.generate(schema).values.single()
