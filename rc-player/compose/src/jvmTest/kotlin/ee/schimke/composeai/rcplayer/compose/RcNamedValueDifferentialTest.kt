package ee.schimke.composeai.rcplayer.compose

import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.fail

/**
 * The Kotlin player as the oracle for the native Swift player's named values. It runs the directed
 * and seeded sequences and writes every answer and changed variable to [FIXTURE_PATH], which the
 * Swift suite `NativeControllerDifferentialTests` replays.
 *
 * The fixture is generated, never edited. After a deliberate change to the document, the sequences
 * or the Kotlin player, regenerate it (the same run then passes), then run the Swift suite:
 * ```
 * scripts/agent-gradle.sh :rc-player-compose:jvmTest --tests '*RcNamedValueDifferentialTest*' -Prc.namedValueDifferential.update=true
 * RC_COMPOSE_PLAYER_NATIVE_ONLY=1 swift test --filter NativeControllerDifferentialTests
 * ```
 */
class RcNamedValueDifferentialTest {
  @Test
  fun theCommittedFixtureIsWhatTheKotlinPlayerProduces() {
    val generated = generatedFixture()
    val file = File(requiredProperty(FIXTURE_PROPERTY))
    assertEquals(FIXTURE_PATH, file.invariantSeparatorsPath.takeLast(FIXTURE_PATH.length))
    if (requiredProperty(UPDATE_PROPERTY).toBooleanStrict()) file.writeText(generated)

    if (!file.isFile) fail("$file is missing; regenerate it as this class's KDoc says")
    assertSameLines(committed = file.readText().replace("\r\n", "\n"), generated = generated)
  }

  @Test
  fun theSeededSequencesWriteEveryNameWithEverySetterAndClickEveryComponent() {
    val everyWrite =
      DifferentialHostNames.WRITES_BY_NAME.flatMap { (name, _) ->
        DifferentialHostNames.ALL_WRITES.map { DifferentialReach.Write(name, it) }
      }
    val everyClick = DifferentialDocument.CLICKS.keys.map { DifferentialReach.Clicked(it) }

    val reached = seededSequences().flatMap { DifferentialReach.of(it.ops, oracleTargetOf) }.toSet()

    assertEquals(everyWrite.toSet(), reached.filterIsInstance<DifferentialReach.Write>().toSet())
    assertEquals(everyClick.toSet(), reached.filterIsInstance<DifferentialReach.Clicked>().toSet())
  }

  private fun generatedFixture(): String =
    DifferentialFixtureWriter.write(DOCUMENT, DIRECTED_SEQUENCES + seededSequences())

  private fun seededSequences(): List<DifferentialSeedOps> =
    DifferentialGenerator.keepNewCoverage(DifferentialGenerator.candidates(), oracleTargetOf)

  /** Fails with the first line that differs, so a stale fixture names the step that changed. */
  private fun assertSameLines(committed: String, generated: String) {
    val committedLines = committed.lines()
    val generatedLines = generated.lines()
    val firstDifference =
      (0 until maxOf(committedLines.size, generatedLines.size)).firstOrNull {
        committedLines.getOrNull(it) != generatedLines.getOrNull(it)
      } ?: return
    fail(
      "$FIXTURE_PATH is stale; regenerate it as this class's KDoc says. Line ${firstDifference + 1}:\n" +
        "  committed: ${committedLines.getOrNull(firstDifference)?.take(REPORTED_CHARACTERS)}\n" +
        "  generated: ${generatedLines.getOrNull(firstDifference)?.take(REPORTED_CHARACTERS)}",
    )
  }

  private fun requiredProperty(name: String): String =
    requireNotNull(System.getProperty(name)) { "$name is unset; run this test through Gradle" }

  private companion object {
    /** Set on every run by `rc-player/compose/build.gradle.kts`. */
    const val FIXTURE_PROPERTY = "rc.namedValueDifferential.fixture"
    const val UPDATE_PROPERTY = "rc.namedValueDifferential.update"

    /** Where the Swift suite reads the fixture, from the checkout's root. */
    const val FIXTURE_PATH = "Tests/RcNativePlayerCoreTests/Fixtures/named-value-differential.json"

    /** Enough of a step's line to see what changed; a 4,000-byte string would bury it. */
    const val REPORTED_CHARACTERS = 200

    val DOCUMENT = DifferentialDocument.encode()

    /** Name resolution by the Kotlin player itself, so the coverage rule cannot drift from it. */
    val oracleTargetOf = DifferentialKotlinPlayer(DOCUMENT)::targetOf
  }
}
