package ee.schimke.composeai.rcplayer.editstream

import de.infix.testBalloon.framework.core.testSuite
import kotlin.test.assertEquals

/**
 * Every window of every small recording: a document that changes at any of four times and may end
 * at any, with a second one that opens and ends over it.
 */
val RcRecordingEditsModelCheckTest by testSuite {
  val recordings = recordings()

  test("a trimmed recording shows what its window showed") {
    val wrong = recordings.flatMap { recording ->
      windows().flatMap { (from, to) ->
        val edited = RcStreamRecording.read(recording.source.edit { trim(from * TICK, to * TICK) })
        (from..to)
          .filter { at ->
            // A document that ends where the window does is left shown in its last frame.
            val ending = recording.source.tracks.filter { at == to && it.endMicros == to * TICK }
            val before = recording.source.tracks.filter { it !in ending }
            val shown = before.mapNotNull { it.versionAt(at * TICK)?.let(::nameOf) }
            val left = ending.mapNotNull { it.versionAt(at * TICK - 1)?.let(::nameOf) }
            val now = edited.versionsAt((at - from) * TICK).map { nameOf(it.second) }
            now.sorted() != (shown + if (from < to) left else emptyList()).sorted()
          }
          .map { "$recording, $from to $to, at $it" }
      }
    }
    assertEquals(emptyList(), wrong.take(5), "${wrong.size} wrong")
  }

  for ((what, edit) in
    listOf<Pair<String, RcRecordingEditor.() -> Unit>>(
      "squeezed" to { squeezeIdle(TICK / 2) },
      "slowed" to { speed(TICK, 3 * TICK, 0.5) },
      "hurried" to { speed(TICK, 3 * TICK, 2.0) },
    )) {
    test("a $what recording shows the same things in the same order") {
      val wrong = recordings.filter { recording ->
        recording.source.story() != RcStreamRecording.read(recording.source.edit(edit)).story()
      }
      assertEquals(emptyList(), wrong.take(5), "${wrong.size} wrong")
    }
  }

  test("joined recordings show one and then the other") {
    val some = recordings.filterIndexed { i, _ -> i % 7 == 0 }
    val wrong = some.flatMap { one ->
      some
        .filter { other ->
          val joined =
            RcStreamRecording.read(
              RcStreamRecording.concat(listOf(one.source, other.source), gapMicros = TICK),
            )
          val rest = (END + 1) * TICK
          val apart =
            (0 until END * TICK step TICK / 2).any {
              one.source.shownAt(it) != joined.shownAt(it)
            } ||
              (0 until END * TICK step TICK / 2).any {
                other.source.shownAt(it) != joined.shownAt(rest + it)
              }
          apart || joined.shownAt(END * TICK + TICK / 2).isNotEmpty()
        }
        .map { "$one then $it" }
    }
    assertEquals(emptyList(), wrong.take(5), "${wrong.size} wrong")
  }
}

private const val TICK = 1_000L
private const val END = 4L

private fun windows() = (0..END).flatMap { from -> (from..END).map { from to it } }

private class Recorded(val name: String, val source: RcStreamRecording) {
  override fun toString() = name
}

private fun recordings(): List<Recorded> {
  val changes =
    (0 until 8).map { bits -> (1..3L).filter { (bits shr (it - 1).toInt()) and 1 == 1 } }
  val ends = listOf(null) + (1..END)
  val over = listOf(null) + windows().filter { (from, to) -> from < to }
  return changes.flatMap { at ->
    ends.flatMap { end ->
      over.map { second ->
        Recorded(
          "changes at $at, ends at $end, another over it $second",
          record(at.filter { end == null || it < end }, end, second),
        )
      }
    }
  }
}

private fun record(changes: List<Long>, end: Long?, over: Pair<Long, Long>?): RcStreamRecording {
  val chunks = ArrayList<ByteArray>()
  val recorder = RcStreamRecorder(sink = { chunks += it })
  val main = recorder.track(0)
  main.version(0, VERSIONS[0].bytes)
  var version = 0
  var second: RcStreamRecorder.Track? = null
  for (tick in 0..END) {
    val at = tick * TICK
    if (tick in changes) main.version(at, VERSIONS[++version].bytes)
    if (tick == end) main.end(at)
    if (tick == over?.first) second = recorder.track(at).also { it.version(at, OVER.bytes) }
    if (tick == over?.second) second!!.end(at)
  }
  recorder.finish(END * TICK)
  return RcStreamRecording.read(chunks.fold(ByteArray(0), ByteArray::plus))
}

private val OVER = VERSIONS.last()

private fun nameOf(version: ByteArray): Int = VERSIONS.indexOfFirst {
  it.bytes.contentEquals(version)
}

private fun RcStreamRecording.shownAt(micros: Long): List<Int> =
  versionsAt(micros).map { nameOf(it.second) }

/**
 * What is on screen, each time it changes, up to the last instant: there an edit leaves a document
 * that ends with the recording in its last frame.
 */
private fun RcStreamRecording.story(): List<List<Int>> {
  val story = ArrayList<List<Int>>()
  for (at in 0 until durationMicros step TICK / 4) {
    val shown = shownAt(at)
    if (story.lastOrNull() != shown) story += shown
  }
  return story
}
