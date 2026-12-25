package ee.schimke.composeai.rcplayer.editstream

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage.Changeset
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage.Display
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage.Document
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage.End
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage.Event
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcDrawText
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * `.rcrec` (docs/design/RC_STREAM_RECORDING.md): documents' streams recorded, read back and sought,
 * one alone and several that open and end at different times.
 */
val RcStreamRecordingTest by testSuite {
  test("a recording reads back its versions at their times") {
    val (file, versions) = record()
    val recording = RcStreamRecording.read(file)
    assertTrue(recording.complete)
    assertEquals("Clock", recording.meta[RcStreamRecordingFormat.META_TITLE])
    val track = recording.tracks.single()
    assertEquals(1, track.id)
    assertEquals("Screen", track.meta[RcStreamRecordingFormat.META_TITLE])
    assertEquals(0L, track.startMicros)
    assertNull(track.endMicros, "not ended: shown to the recording's end")
    assertEquals("phone", recording.meta["device"])
    assertContentEquals(
      byteArrayOf(1, 2, 3),
      recording.assets.getValue("https://example.test/a.png").content,
    )
    assertEquals(listOf(RcStreamRecording.Timed(4_000_001L, "halfway")), recording.markers)
    assertEquals(7_000_000, recording.durationMicros)
    // Every version, by its changesets from the keyframe before it.
    assertNull(track.versionAt(-1))
    for ((micros, document) in versions) {
      assertContentEquals(document, track.versionAt(micros), "at $micros")
      assertContentEquals(document, track.versionAt(micros + 50_000), "after $micros")
    }
    assertContentEquals(versions.last().second, track.versionAt(recording.durationMicros))
    val downstream = track.downstream.map { it.value }
    // One-way: a keyframe now and then, the rest changesets, and no End: it was not ended.
    val documents = downstream.count { it is Document }
    // A keyframe at least every 30 versions, and sooner once the changesets outgrow a document.
    assertTrue(documents in 3 until versions.size / 2, "keyframes: $documents")
    assertTrue(downstream.count { it is Changeset } >= versions.size - documents)
    assertTrue(downstream.none { it is End })
    assertEquals(documents, recording.keyframes.size)
    assertTrue(track.messages.any { it.value is Display })
    assertTrue(track.messages.any { it.value == Event(RcStreamEvent.HostAction(7)) })
  }

  test("the index names each keyframe") {
    val (file, _) = record()
    val recording = RcStreamRecording.read(file)
    val trailer = RcStreamRecordingFormat.TRAILER_MAGIC
    assertContentEquals(trailer, file.copyOfRange(file.size - trailer.size, file.size))
    for (keyframe in recording.keyframes) {
      // A record at the offset: its delta, its track, its length, then a Document.
      val r = RcStreamReader(file, keyframe.offset.toInt())
      r.varint()
      assertEquals(keyframe.track.toLong(), r.varint())
      val payload = r.bytes()
      val document = RcStreamMessage.decode(payload) as Document
      assertEquals(keyframe.version, document.to)
    }
    assertEquals(recording.keyframes, index(file))
  }

  /**
   * Three documents on one timeline: a screen for the whole recording, a dialog that opens late and
   * ends early, and a toast that opens after the dialog has gone and is never ended. Each changes
   * on its own, their versions interleave, and each reads back at its own times.
   */
  test("documents that open late and end early read back each at its times") {
    val out = ArrayList<Byte>()
    val recorder = RcStreamRecorder(sink = { out.addAll(it.toList()) })
    val main = recorder.track(0, mapOf(RcStreamRecordingFormat.META_TITLE to "Screen"))
    val expected = HashMap<Int, ArrayList<Pair<Long, ByteArray>>>()
    fun RcStreamRecorder.Track.at(micros: Long, document: ByteArray) {
      if (version(micros, document)) expected.getOrPut(id) { ArrayList() } += micros to document
    }
    var dialog: RcStreamRecorder.Track? = null
    var toast: RcStreamRecorder.Track? = null
    for (i in 0 until 100) {
      val micros = i * 100_000L
      main.at(micros, screen(rows = 3 + i % 4, clock = "screen $i"))
      when (i) {
        20 ->
          dialog =
            recorder.track(
              micros,
              mapOf(
                RcStreamRecordingFormat.META_TITLE to "Dialog",
                RcStreamRecordingFormat.META_BOUNDS to "40,200,320,240",
                RcStreamRecordingFormat.META_Z to "1",
              ),
            )
        50 -> dialog!!.end(micros + 1)
        70 -> toast = recorder.track(micros + 1, mapOf(RcStreamRecordingFormat.META_Z to "2"))
      }
      if (i in 20 until 50 && i % 2 == 0) dialog!!.at(micros, screen(rows = 1, clock = "dialog $i"))
      if (i >= 70 && i % 3 == 0) toast!!.at(micros + 2, screen(rows = 0, clock = "toast $i"))
    }
    assertFailsWith<IllegalStateException> { dialog!!.version(9_000_000, screen(1, "late")) }
    recorder.finish(10_000_000)

    val recording = RcStreamRecording.read(out.toByteArray())
    assertTrue(recording.complete)
    assertEquals(listOf(1, 2, 3), recording.tracks.map { it.id })
    assertEquals(listOf("Screen", "Dialog", null), recording.tracks.map { it.meta["title"] })
    val (_, d, t) = recording.tracks
    assertEquals("40,200,320,240", d.meta[RcStreamRecordingFormat.META_BOUNDS])
    assertEquals(2_000_000L, d.startMicros)
    assertEquals(5_000_001L, d.endMicros)
    assertEquals(7_200_002L, t.startMicros)
    assertNull(t.endMicros)
    assertEquals(End(RcStreamMessage.END_DONE), d.downstream.last().value)

    // Each track's versions at their times, whatever the others did between.
    for (track in recording.tracks) {
      val versions = expected.getValue(track.id)
      for ((micros, document) in versions) {
        assertContentEquals(document, track.versionAt(micros), "track ${track.id} at $micros")
      }
      assertTrue(track.keyframes.isNotEmpty())
      assertTrue(track.keyframes.all { it.track == track.id })
    }

    // Who is shown when: the dialog from its first version until its end, the toast to the end.
    assertEquals(listOf(1), recording.versionsAt(1_000_000).map { it.first.id })
    assertEquals(listOf(1, 2), recording.versionsAt(4_999_999).map { it.first.id })
    assertEquals(listOf(1), recording.versionsAt(5_000_001).map { it.first.id })
    assertNull(d.versionAt(6_000_000))
    assertEquals(listOf(1), recording.versionsAt(7_200_001).map { it.first.id })
    assertEquals(listOf(1, 3), recording.versionsAt(10_000_000).map { it.first.id })
    // Nothing is shown after the recording's end, an unended track included.
    assertEquals(emptyList(), recording.versionsAt(10_000_001))
    assertNull(t.versionAt(10_000_001))
    assertEquals(recording.keyframes, index(out.toByteArray()))
  }

  test("a recording cut short plays to its last whole record") {
    val (file, versions) = record(finish = false)
    val cut = file.copyOf(file.size - 3)
    val recording = RcStreamRecording.read(cut)
    assertFalse(recording.complete)
    // The last version's record was cut; the one before it is the last shown.
    val (micros, document) = versions[versions.size - 2]
    assertContentEquals(document, recording.tracks.single().versionAt(micros))
  }

  /** A file whose trailer is missing or cut is not complete, and plays all the same. */
  test("a recording without its whole trailer is not complete") {
    val (file, versions) = record()
    val trailer = 8 + RcStreamRecordingFormat.TRAILER_MAGIC.size
    for (cut in listOf(trailer, trailer - 1, 1)) {
      val recording = RcStreamRecording.read(file.copyOf(file.size - cut))
      assertFalse(recording.complete, "cut by $cut")
      val (micros, document) = versions.last()
      assertContentEquals(document, recording.tracks.single().versionAt(micros), "cut by $cut")
    }
  }

  /** A version whose bytes are not the ones its hash names is refused, not skipped. */
  test("a damaged version is refused") {
    val (file, versions) = record()
    val recording = RcStreamRecording.read(file)
    val keyframe = recording.keyframes.first()
    // The keyframe's record: its delta, its track, its length, then the Document, whose last byte
    // is the document's own. Changed, the document no longer has the hash the Document names.
    val r = RcStreamReader(file, keyframe.offset.toInt())
    r.varint()
    r.varint()
    val length = r.varint().toInt()
    val damaged = file.copyOf()
    val last = r.position + length - 1
    damaged[last] = (damaged[last] + 1).toByte()
    assertFailsWith<IllegalArgumentException> {
      RcStreamRecording.read(damaged).tracks.single().versionAt(versions.first().first)
    }
  }

  /** A record cut off in its payload adds nothing, its time included. */
  test("a cut record adds no time") {
    val (file, versions) = record(finish = false)
    val recording = RcStreamRecording.read(file.copyOf(file.size - 3))
    assertEquals(versions[versions.size - 2].first, recording.durationMicros)
  }

  /**
   * What the person did, recorded beside a document's versions: a drag (its moves thinned, its down
   * and up kept), a scroll, keys and text (withheld unless kept), and a back press that went to no
   * document. It changes nothing a player shows.
   */
  test("input is recorded beside the versions and typed text is withheld") {
    fun record(keepText: Boolean): Pair<RcStreamRecording, List<Boolean>> {
      val out = ArrayList<Byte>()
      val recorder = RcStreamRecorder(sink = { out.addAll(it.toList()) }, keepText = keepText)
      val track = recorder.track(0)
      track.version(0, screen(rows = 1, clock = "before"))
      val kept = ArrayList<Boolean>()
      kept += track.input(1_000, RcRecordedInput.Pointer(RcRecordedInput.Pointer.DOWN, 0, 10f, 20f))
      // Twenty moves a millisecond apart: one every 8 ms is kept.
      for (i in 1..20) {
        kept +=
          track.input(
            1_000 + i * 1_000L,
            RcRecordedInput.Pointer(RcRecordedInput.Pointer.MOVE, 0, 10f + i, 20f),
          )
      }
      kept += track.input(22_000, RcRecordedInput.Pointer(RcRecordedInput.Pointer.UP, 0, 30f, 20f))
      track.input(23_000, RcRecordedInput.Scroll(5f, 6f, 0f, -120f))
      // KEYCODE_A, typing "a"; then a text field's commit.
      track.input(24_000, RcRecordedInput.Key(down = true, keyCode = 29, typed = true))
      track.input(25_000, RcRecordedInput.Text("hunter2"))
      recorder.input(26_000, RcRecordedInput.Key(down = true, keyCode = 4)) // Back
      track.version(30_000, screen(rows = 2, clock = "after"))
      track.end(31_000)
      assertFailsWith<IllegalStateException> {
        track.input(32_000, RcRecordedInput.Scroll(0f, 0f, 0f, 1f))
      }
      recorder.finish(40_000)
      return RcStreamRecording.read(out.toByteArray()) to kept
    }

    val (withheld, kept) = record(keepText = false)
    // The down, the moves 8 and 16 ms after it (one every 8 ms, counted from the down), the up.
    assertEquals(listOf(true) + List(20) { it + 1 in setOf(8, 16) } + true, kept)
    val track = withheld.tracks.single()
    val pointers = track.inputs.map { it.value }.filterIsInstance<RcRecordedInput.Pointer>()
    assertEquals(
      listOf(
        RcRecordedInput.Pointer.DOWN,
        RcRecordedInput.Pointer.MOVE,
        RcRecordedInput.Pointer.MOVE,
        RcRecordedInput.Pointer.UP,
      ),
      pointers.map { it.action },
    )
    assertEquals(RcRecordedInput.Pointer(RcRecordedInput.Pointer.UP, 0, 30f, 20f), pointers.last())
    assertEquals(
      RcStreamRecording.Timed(23_000L, RcRecordedInput.Scroll(5f, 6f, 0f, -120f)),
      track.inputs.single { it.value is RcRecordedInput.Scroll },
    )
    // Typed text is withheld: the key's code and the text's characters, not that they happened.
    assertEquals(
      RcRecordedInput.Key(down = true, keyCode = RcRecordedInput.KEY_WITHHELD, typed = true),
      track.inputs.single { it.value is RcRecordedInput.Key }.value,
    )
    assertEquals(
      RcRecordedInput.Text(null, 7),
      track.inputs.single { it.value is RcRecordedInput.Text }.value,
    )
    assertEquals(
      listOf(RcStreamRecording.Timed(26_000L, RcRecordedInput.Key(true, 4))),
      withheld.inputs,
    )
    // None of it is a stream message, and the versions are the ones recorded.
    assertTrue(track.messages.none { it.value is Event || it.value is Display })
    assertContentEquals(screen(rows = 1, clock = "before"), track.versionAt(29_999))
    assertContentEquals(screen(rows = 2, clock = "after"), track.versionAt(30_000))
    assertTrue(withheld.complete)

    // Kept when the recorder is asked to.
    val withText = record(keepText = true).first.tracks.single()
    assertEquals(
      RcRecordedInput.Key(down = true, keyCode = 29, typed = true),
      withText.inputs.single { it.value is RcRecordedInput.Key }.value,
    )
    assertEquals(
      RcRecordedInput.Text("hunter2"),
      withText.inputs.single { it.value is RcRecordedInput.Text }.value,
    )
  }

  test("another file is refused") {
    assertFailsWith<IllegalArgumentException> {
      RcStreamRecording.read("RCSSnope".encodeToByteArray())
    }
  }
}

private fun screen(rows: Int, clock: String): ByteArray {
  val operations = ArrayList<RcOperation>()
  var id = 42
  fun label(text: String, y: Float) {
    operations += RcTextData(id, text)
    operations +=
      RcDrawText(
        id,
        0,
        text.length,
        0,
        text.length,
        RcFloatWord.literal(0f),
        RcFloatWord.literal(y),
        false,
      )
    id++
  }
  for (row in 0 until rows) label("Row $row", 10f * row)
  label(clock, 500f)
  return RcDocumentCodec.encode(RcDocument(RcHeader(RcVersion(1, 1, 0)), operations))
}

/** 70 versions a tenth of a second apart, with an image, a rotation, a tap and a marker. */
private fun record(finish: Boolean = true): Pair<ByteArray, List<Pair<Long, ByteArray>>> {
  val out = ArrayList<Byte>()
  val recorder =
    RcStreamRecorder(
      sink = { out.addAll(it.toList()) },
      meta = mapOf(RcStreamRecordingFormat.META_TITLE to "Clock", "device" to "phone"),
    )
  recorder.asset(0, "https://example.test/a.png", "image/png", byteArrayOf(1, 2, 3))
  val track = recorder.track(0, mapOf(RcStreamRecordingFormat.META_TITLE to "Screen"))
  val versions = ArrayList<Pair<Long, ByteArray>>()
  for (i in 0 until 70) {
    val micros = i * 100_000L
    val document = screen(rows = 1 + i % 5, clock = "10:${(i % 60).toString().padStart(2, '0')}")
    if (track.version(micros, document)) versions += micros to document
    if (i == 10) track.display(micros + 1, Display(915, 412, 2.625f, 1f, false, "en-US"))
    if (i == 20) track.event(micros + 1, Event(RcStreamEvent.HostAction(7)))
    if (i == 40) recorder.marker(micros + 1, "halfway")
  }
  if (finish) recorder.finish(7_000_000)
  return out.toByteArray() to versions
}

/** The keyframes the trailer's index lists. */
private fun index(file: ByteArray): List<RcStreamRecording.Keyframe> {
  val trailer = RcStreamRecordingFormat.TRAILER_MAGIC
  val at = RcStreamReader(file, file.size - trailer.size - 8).u64()
  val r = RcStreamReader(file, at.toInt())
  r.varint()
  assertEquals(RcStreamRecordingFormat.RECORDING_TRACK.toLong(), r.varint())
  val p = RcStreamReader(r.bytes(), 1)
  return List(p.varint().toInt()) {
    RcStreamRecording.Keyframe(p.varint().toInt(), p.varint(), p.varint(), p.u64())
  }
}
