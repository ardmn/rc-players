package ee.schimke.composeai.rcplayer.compose

import de.infix.testBalloon.framework.core.testSuite
import java.io.File
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlin.test.fail

/**
 * The Kotlin player as the oracle for the native Swift player's named values. After a deliberate
 * change, run this test with `-Prc.namedValueDifferential.update=true` to regenerate
 * [FIXTURE_PATH], then `RC_COMPOSE_PLAYER_NATIVE_ONLY=1 swift test --filter Differential`.
 */
val RcNamedValueDifferentialTest by testSuite {
  test("the committed fixture is what the kotlin player produces") {
    val fixtureFile = fixtureFileFromGradle()
    val generated = generatedFixture()
    if (requiredProperty(UPDATE_PROPERTY).toBooleanStrict()) {
      rewrite(fixtureFile = fixtureFile, generated = generated)
    }

    assertTrue(
      actual = fixtureFile.isFile,
      message = "$fixtureFile is missing; regenerate it as this class's KDoc says",
    )
    assertSameLines(
      committed = fixtureFile.readText().replace(oldValue = "\r\n", newValue = "\n"),
      generated = generated,
    )
  }

  test("the seeded sequences write with every setter and clear every host name") {
    val everyHostCall = DifferentialHostNames.ALL_WRITES + DifferentialStepKind.CLEAR
    val everyWrite =
      DifferentialHostNames.WRITES_BY_NAME.map { it.first }
        .flatMap { name -> everyHostCall.map { DifferentialReach.Write(name = name, kind = it) } }

    val reached = SEEDED_SEQUENCES.flatMap {
      DifferentialReach.of(ops = it.ops, variableIndexOf = variableIndexOf)
    }

    assertEquals(
      expected = everyWrite.toSet(),
      actual = reached.filterIsInstance<DifferentialReach.Write>().toSet(),
    )
  }

  test("the seeded sequences click every component") {
    val everyClick = DifferentialDocument.CLICKS.keys.map { DifferentialReach.Clicked(it) }

    val reached = SEEDED_SEQUENCES.flatMap {
      DifferentialReach.of(ops = it.ops, variableIndexOf = variableIndexOf)
    }

    assertEquals(
      expected = everyClick.toSet(),
      actual = reached.filterIsInstance<DifferentialReach.Clicked>().toSet(),
    )
  }

  test("the seeded sequences contain every kind of step") {
    val kinds = SEEDED_SEQUENCES.flatMap { it.ops }.map { it.kind }.toSet()

    assertEquals(expected = DifferentialStepKind.entries.toSet(), actual = kinds)
  }
}

/** Set on every run by `rc-player/compose/build.gradle.kts` under the same names. */
private const val FIXTURE_PROPERTY = "rc.namedValueDifferential.fixture"

private const val UPDATE_PROPERTY = "rc.namedValueDifferential.update"

/** Where the Swift suite reads the fixture, from the checkout's root. */
private const val FIXTURE_PATH =
  "Tests/RcComposePlayerSwiftUITests/Fixtures/named-value-differential.json"

/** Enough of a step's line to see what changed; a string at the limit would bury it. */
private const val REPORTED_CHARACTERS = 200

private val DOCUMENT = DifferentialDocument.encode()

/** Name resolution by the Kotlin player itself, so the coverage rule cannot drift from it. */
private val variableIndexOf = DifferentialKotlinPlayer(DOCUMENT)::variableIndexOf

/** Selected once for every test from [DifferentialGenerator.candidates]. */
private val SEEDED_SEQUENCES =
  DifferentialGenerator.keepNewCoverage(
    candidates = DifferentialGenerator.candidates(),
    variableIndexOf = variableIndexOf,
  )

/** The fixture file Gradle passes, checked to be the one the Swift suite reads. */
private fun fixtureFileFromGradle(): File {
  val fixtureFile = File(requiredProperty(FIXTURE_PROPERTY))
  assertEquals(
    expected = FIXTURE_PATH,
    actual = fixtureFile.invariantSeparatorsPath.takeLast(FIXTURE_PATH.length),
    message = "Gradle passes a different fixture than the Swift suite reads",
  )
  return fixtureFile
}

private fun rewrite(fixtureFile: File, generated: String) {
  fixtureFile.parentFile.mkdirs()
  fixtureFile.writeText(generated)
}

private fun generatedFixture(): String =
  DifferentialFixtureWriter.write(
    document = DOCUMENT,
    sequences = DIRECTED_SEQUENCES + SEEDED_SEQUENCES,
  )

/** Fails with the first line that differs, so a stale fixture names the step that changed. */
private fun assertSameLines(committed: String, generated: String) {
  val committedLines = committed.lines()
  val generatedLines = generated.lines()
  val firstDifference =
    (0 until maxOf(committedLines.size, generatedLines.size)).firstOrNull {
      committedLines.getOrNull(it) != generatedLines.getOrNull(it)
    } ?: return
  val committedLine = committedLines.getOrElse(firstDifference) { "" }
  val generatedLine = generatedLines.getOrElse(firstDifference) { "" }
  // From where the lines part, so a long line (the document, the strings) shows the change.
  val from = committedLine.commonPrefixWith(generatedLine).length
  val stale = "$FIXTURE_PATH is stale; regenerate it as this class's KDoc says."
  fail(
    "$stale Line ${firstDifference + 1}, from character ${from + 1}:\n" +
      "  committed: ${committedLine.drop(from).take(REPORTED_CHARACTERS)}\n" +
      "  generated: ${generatedLine.drop(from).take(REPORTED_CHARACTERS)}",
  )
}

private fun requiredProperty(name: String): String =
  requireNotNull(System.getProperty(name)) { "$name is unset; run this test through Gradle" }
