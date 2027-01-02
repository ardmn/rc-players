package ee.schimke.composeai.rcplayer.editstream

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcDrawText
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import kotlin.test.assertTrue

/**
 * Every short order of what can happen between a creator and a player; see [RcStreamExplorer] for
 * what is checked. `Display`, `Event`, extensions, [RcStreamSource.adopt] and several players are
 * not explored.
 */
val RcStreamModelCheckTest by testSuite {
  val twoWay = StreamStep.entries - StreamStep.Lose
  val small = RcStreamOptions(historyBytes = 0, maxInFlight = 1)
  test("two ends recover from any two faults") {
    holds(RcStreamExplorer(depth = 8, faults = 2, twoWay))
  }
  test("two ends recover with no history, one message in flight and no remap") {
    holds(RcStreamExplorer(depth = 8, faults = 2, twoWay, small, features = 0))
  }
  // The protocol asks its channel not to lose messages, but one on its own is recovered from.
  test("two ends recover from a lost message") {
    val steps = StreamStep.entries.filter { !it.fault } + StreamStep.Lose
    holds(RcStreamExplorer(depth = 10, faults = 1, steps))
  }
  test("a one way player recovers from any two faults by the next keyframe") {
    val steps = StreamStep.entries - StreamStep.ToCreator - StreamStep.Forget
    holds(RcStreamExplorer(8, faults = 2, steps, RcStreamOptions(keyframeEvery = 3), oneWay = true))
  }
}

private fun holds(explorer: RcStreamExplorer) {
  val broken = explorer.explore()
  assertTrue(broken.isEmpty(), broken.joinToString("\n\n", prefix = "\n"))
}

/** What the creator makes, in turn: a label changes and changes back, then a row moves every id. */
internal val VERSIONS: List<RcWireIndex> =
  listOf(
      screen("10:41"),
      screen("10:42"),
      screen("10:41"),
      screen("Row", "10:41"),
      screen("Row", "10:43"),
    )
    .map { RcWireIndex.of(it) }

/** More than the player reads. */
internal val UNREADABLE: RcWireIndex = RcWireIndex.of(screen("x".repeat(1_000)))

private fun screen(vararg labels: String): ByteArray {
  val operations =
    labels.withIndex().flatMap { (i, text) ->
      listOf<RcOperation>(
        RcTextData(42 + i, text),
        RcDrawText(
          42 + i,
          0,
          text.length,
          0,
          text.length,
          RcFloatWord.literal(0f),
          RcFloatWord.literal(10f * i),
          false,
        ),
      )
    }
  return RcDocumentCodec.encode(RcDocument(RcHeader(RcVersion(1, 1, 0)), operations))
}
