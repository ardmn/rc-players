package ee.schimke.composeai.rcplayer.editstream

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.editstream.RcStreamRecording.Timed
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcDrawText
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** `RcStreamRecording.edit`: trim, squeeze, redact, crop and annotate a `.rcrec`. */
val RcStreamRecordingEditsTest by testSuite {
  test("trim keeps the window and opens with what was shown") {
    val original = RcStreamRecording.read(source())
    val trimmed = RcStreamRecording.read(original.edit { trim(3_500_000, 7 * SECOND) })
    assertTrue(trimmed.complete)
    assertEquals(3_500_000, trimmed.durationMicros)
    assertEquals("Demo", trimmed.meta[RcStreamRecordingFormat.META_TITLE])
    val (screen, dialog) = trimmed.tracks
    // Shown at 3.5 s: the screen's version of 3 s, now at 0.
    assertContentEquals(original.tracks[0].versionAt(3_500_000), screen.versionAt(0))
    for (micros in listOf(4, 5, 6).map { it * SECOND }) {
      assertContentEquals(
        original.tracks[0].versionAt(micros),
        screen.versionAt(micros - 3_500_000),
      )
    }
    // The dialog, shown from 3 s to 5 s, now from 0 to 1.5 s.
    assertEquals(0L, dialog.startMicros)
    assertEquals(1_500_000L, dialog.endMicros)
    assertEquals("0,0,10,10", dialog.meta[RcStreamRecordingFormat.META_BOUNDS])
    assertEquals(listOf(Timed(500_000L, "four")), trimmed.markers)
    // The tap at 2.5 s is cut; the text at 6 s is kept.
    assertEquals(listOf(Timed(2_500_000L, RcRecordedInput.Text("secret"))), screen.inputs)
    // The annotation (1 s to 3 s) is outside it.
    assertTrue(screen.annotations.isEmpty())
  }

  test("a trim cuts an annotation that crosses its start") {
    val original = RcStreamRecording.read(source())
    val trimmed = RcStreamRecording.read(original.edit { trim(2 * SECOND) })
    val annotation = trimmed.tracks[0].annotations.single()
    assertEquals(0L, annotation.micros)
    assertEquals(SECOND, annotation.value.durationMicros)
    assertEquals(1f, annotation.value.x)
  }

  test("squeeze cuts the waits and keeps every version") {
    val original = RcStreamRecording.read(source())
    val squeezed = RcStreamRecording.read(original.edit { squeezeIdle(SECOND / 2) })
    // Every gap was at least half a second: ten seconds of them, at most ~0.5 s each.
    assertTrue(squeezed.durationMicros < 6 * SECOND, "${squeezed.durationMicros}")
    val before = original.tracks[0].versions().map { it.value }
    val after = squeezed.tracks[0].versions().map { it.value }
    assertEquals(before.size, after.size)
    before.zip(after).forEach { (a, b) -> assertContentEquals(a, b) }
    // The tap's down and up, a microsecond apart, stay a microsecond apart.
    val (down, up) = squeezed.tracks[0].inputs.filter { it.value is RcRecordedInput.Pointer }
    assertEquals(1L, up.micros - down.micros)
  }

  test("redaction withholds text or drops input") {
    val original = RcStreamRecording.read(source())
    val withheld = RcStreamRecording.read(original.edit { withholdText() })
    assertEquals(
      RcRecordedInput.Text(null, 6),
      withheld.tracks[0].inputs.last().value,
      "its length and time are kept",
    )
    assertEquals(3, withheld.tracks[0].inputs.size)
    val dropped = RcStreamRecording.read(original.edit { dropInput() })
    assertTrue(dropped.tracks.all { it.inputs.isEmpty() })
    assertEquals(original.tracks[0].versions().size, dropped.tracks[0].versions().size)
  }

  test("crop and annotations are added in the source times") {
    val original = RcStreamRecording.read(source())
    val edited =
      RcStreamRecording.read(
        original.edit {
          trim(SECOND)
          crop(0, 0, 100, 50)
          marker(2 * SECOND, "two")
          annotate(
            3 * SECOND,
            RcRecordingAnnotation(RcRecordingAnnotation.HIGHLIGHT, SECOND, 0f, 0f, 5f, 5f),
            track = 2,
          )
          annotate(
            4 * SECOND,
            RcRecordingAnnotation(RcRecordingAnnotation.LABEL, SECOND, 0f, 0f, 0f, 0f, text = "Hi"),
          )
        },
      )
    assertEquals("0,0,100,50", edited.meta[RcStreamRecordingFormat.META_VIEWPORT])
    assertEquals(listOf(Timed(SECOND, "two"), Timed(3 * SECOND, "four")), edited.markers)
    val highlight = edited.tracks[1].annotations.single()
    assertEquals(2 * SECOND, highlight.micros)
    assertEquals(RcRecordingAnnotation.HIGHLIGHT, highlight.value.kind)
    val label = edited.annotations.single()
    assertEquals(Timed(3 * SECOND, "Hi"), Timed(label.micros, label.value.text))
  }

  test("a trim drops a track annotation after its end") {
    val original = RcStreamRecording.read(source())
    // The dialog (3 s to 5 s) has a note from 4.5 s; the window ends at 4 s, before the dialog
    // does.
    val annotated =
      RcStreamRecording.read(
        original.edit {
          annotate(
            4_500_000,
            RcRecordingAnnotation(RcRecordingAnnotation.BOX, SECOND, 0f, 0f, 1f, 1f),
            track = 2,
          )
        },
      )
    val trimmed = RcStreamRecording.read(annotated.edit { trim(0, 4 * SECOND) })
    assertTrue(trimmed.tracks[1].annotations.isEmpty())
  }

  test("slow motion spreads its window and moves the rest on") {
    val original = RcStreamRecording.read(source())
    // 2 s to 3 s at a quarter speed: 4 s long, so everything after moves 3 s later.
    val slow = RcStreamRecording.read(original.edit { speed(2 * SECOND, 3 * SECOND, 0.25) })
    assertEquals(13 * SECOND, slow.durationMicros)
    val (down, up) = slow.tracks[0].inputs.filter { it.value is RcRecordedInput.Pointer }
    // The tap at 2.5 s: 2 s + 0.5 s × 4; its 1 µs down-to-up now 4 µs.
    assertEquals(4 * SECOND, down.micros)
    assertEquals(4L, up.micros - down.micros)
    assertEquals(listOf(Timed(7 * SECOND, "four")), slow.markers)
    // The dialog opened at 3 s, the window's end: now at 6 s.
    assertEquals(6 * SECOND, slow.tracks[1].startMicros)
    val versions = slow.tracks[0].versions()
    assertEquals(original.tracks[0].versions().size, versions.size)
    assertEquals(listOf(0L, SECOND, 2 * SECOND, 6 * SECOND), versions.take(4).map { it.micros })
    // A fast-forward packs it instead; two windows may not overlap.
    val fast = RcStreamRecording.read(original.edit { speed(6 * SECOND, 9 * SECOND, 3.0) })
    assertEquals(8 * SECOND, fast.durationMicros)
    assertFailsWith<IllegalArgumentException> {
      original.edit {
        speed(0, 2 * SECOND, 0.5)
        speed(SECOND, 3 * SECOND, 0.5)
      }
    }
  }

  test("slow motion slows the documents animations with it") {
    val original = RcStreamRecording.read(source())
    assertEquals(emptyList(), original.speeds)
    val slow = RcStreamRecording.read(original.edit { speed(2 * SECOND, 3 * SECOND, 0.25) })
    assertEquals(listOf(RcRecordingSpeed(2 * SECOND, 6 * SECOND, 0.25)), slow.speeds)
    // An animation runs as far in the slowed 13 s as in the source's 10 s: a quarter in 2 s to 6 s.
    assertEquals(10 * SECOND, slow.speeds.animationMicros(0, 13 * SECOND))
    assertEquals(3 * SECOND, slow.speeds.animationMicros(0, 6 * SECOND))
    // 5 s to 9 s: 1 s of it slowed, 3 s not.
    assertEquals(3_250_000L, slow.speeds.animationMicros(5 * SECOND, 9 * SECOND))

    // Slowed again where it was slowed already: slower still, and the rest moved on.
    val slower = RcStreamRecording.read(slow.edit { speed(2 * SECOND, 4 * SECOND, 0.5) })
    assertEquals(
      listOf(
        RcRecordingSpeed(2 * SECOND, 6 * SECOND, 0.125),
        RcRecordingSpeed(6 * SECOND, 8 * SECOND, 0.25),
      ),
      slower.speeds,
    )
    assertEquals(10 * SECOND, slower.speeds.animationMicros(0, slower.durationMicros))

    // A trim keeps what is left of it, in the window's times; a join, where its recording plays.
    assertEquals(
      listOf(RcRecordingSpeed(0, 3 * SECOND, 0.25)),
      RcStreamRecording.read(slow.edit { trim(3 * SECOND) }).speeds,
    )
    assertEquals(
      listOf(RcRecordingSpeed(13 * SECOND, 17 * SECOND, 0.25)),
      RcStreamRecording.read(RcStreamRecording.concat(listOf(original, slow), SECOND)).speeds,
    )
  }

  test("a speed that cannot be read is skipped") {
    assertEquals(
      listOf(RcRecordingSpeed(0, 10, 0.5), RcRecordingSpeed(20, 30, 2.0)),
      RcRecordingSpeed.parse("20,30,2;x;0,10,0.5;5,25,0.5;40,30,1;50,60,-1;70,80,NaN"),
    )
    val speeds = listOf(RcRecordingSpeed(0, 10, 0.5), RcRecordingSpeed(20, 30, 2.0))
    assertEquals(speeds, RcRecordingSpeed.parse(RcRecordingSpeed.format(speeds)))
  }

  test("only track is a documents own recording") {
    val original = RcStreamRecording.read(source())
    val dialog = RcStreamRecording.read(original.edit { onlyTrack(2) })
    val track = dialog.tracks.single()
    assertEquals(1, track.id)
    // Shown at its own size: no bounds.
    assertNull(track.meta[RcStreamRecordingFormat.META_BOUNDS])
    assertEquals(3 * SECOND to 5 * SECOND, track.startMicros to track.endMicros)
    assertContentEquals(original.tracks[1].versionAt(4 * SECOND), track.versionAt(4 * SECOND))
    // The markers are the recording's timeline, and stay.
    assertEquals(original.markers, dialog.markers)
  }

  test("concat plays one after another and ends what was left shown") {
    val original = RcStreamRecording.read(source())
    val clip = RcStreamRecording.read(original.edit { trim(3 * SECOND, 4 * SECOND) })
    val joined = RcStreamRecording.read(RcStreamRecording.concat(listOf(clip, original), SECOND))
    // 1 s, a 1 s gap, then 10 s.
    assertEquals(12 * SECOND, joined.durationMicros)
    assertTrue(joined.complete)
    // The clip's screen and dialog, then the original's two: numbered on.
    assertEquals(listOf(1, 2, 3, 4), joined.tracks.map { it.id })
    val (clipScreen, clipDialog, screen, dialog) = joined.tracks
    // Neither of the clip's ended in it: each ends where the clip does, not over the next.
    assertEquals(SECOND, clipScreen.endMicros)
    assertEquals(SECOND, clipDialog.endMicros)
    assertEquals(2 * SECOND, screen.startMicros)
    assertEquals(5 * SECOND to 7 * SECOND, dialog.startMicros to dialog.endMicros)
    assertNull(screen.endMicros, "the last recording's are shown to its end")
    assertContentEquals(original.tracks[0].versionAt(SECOND), screen.versionAt(3 * SECOND))
    assertEquals(
      listOf(Timed(SECOND, "four"), Timed(6 * SECOND, "four")),
      joined.markers,
    )
    assertEquals(
      listOf(clipScreen.id, clipDialog.id),
      joined.versionsAt(500_000).map { it.first.id },
    )
    assertEquals(listOf(screen.id), joined.versionsAt(9 * SECOND).map { it.first.id })
  }

  test("concat refuses two images under one url") {
    fun withImage(content: Byte): RcStreamRecording {
      val out = ArrayList<Byte>()
      val recorder = RcStreamRecorder(sink = { out.addAll(it.toList()) })
      recorder.asset(0, "https://example.test/a.png", "image/png", byteArrayOf(content))
      recorder.track(0).version(0, document("A"))
      recorder.finish(SECOND)
      return RcStreamRecording.read(out.toByteArray())
    }
    // The same bytes are kept once.
    val same = RcStreamRecording.read(RcStreamRecording.concat(listOf(withImage(1), withImage(1))))
    assertEquals(1, same.assets.size)
    assertFailsWith<IllegalArgumentException> {
      RcStreamRecording.concat(listOf(withImage(1), withImage(2)))
    }
  }

  test("concat ends a recordings notes with it") {
    val out = ArrayList<Byte>()
    val recorder = RcStreamRecorder(sink = { out.addAll(it.toList()) })
    recorder.track(0).version(0, document("A"))
    // A blur for ten seconds on a recording of one.
    recorder.annotate(
      0,
      RcRecordingAnnotation(RcRecordingAnnotation.BLUR, 10 * SECOND, 0f, 0f, 5f, 5f),
    )
    recorder.finish(SECOND)
    val short = RcStreamRecording.read(out.toByteArray())
    val joined = RcStreamRecording.read(RcStreamRecording.concat(listOf(short, short)))
    assertEquals(
      listOf(0L to SECOND, SECOND to SECOND),
      joined.annotations.map { it.micros to it.value.durationMicros },
    )
  }

  test("a track ended before the window is dropped") {
    val original = RcStreamRecording.read(source())
    val trimmed = RcStreamRecording.read(original.edit { trim(5 * SECOND) })
    assertEquals(1, trimmed.tracks.size)
    assertNull(trimmed.tracks[0].endMicros)
  }
}

private const val SECOND = 1_000_000L

private fun document(text: String): ByteArray =
  RcDocumentCodec.encode(
    RcDocument(
      RcHeader(RcVersion(1, 1, 0)),
      listOf(
        RcTextData(42, text),
        RcDrawText(
          42,
          0,
          text.length,
          0,
          text.length,
          RcFloatWord.literal(0f),
          RcFloatWord.literal(10f),
          false,
        ),
      ),
    ),
  )

/**
 * A screen with a version every second for 10 s, a dialog from 3 s to 5 s, a tap at 2.5 s, typed
 * text at 6 s, a marker at 4 s, nothing at all from 6 s to 9 s but the screen's versions… and an
 * annotation on the screen from 1 s for 2 s.
 */
private fun source(): ByteArray {
  val out = ArrayList<Byte>()
  val recorder =
    RcStreamRecorder(
      sink = { out.addAll(it.toList()) },
      meta = mapOf(RcStreamRecordingFormat.META_TITLE to "Demo"),
      keepText = true,
    )
  val screen = recorder.track(0, mapOf(RcStreamRecordingFormat.META_TITLE to "Screen"))
  var dialog: RcStreamRecorder.Track? = null
  for (second in 0..6) {
    val micros = second * SECOND
    screen.version(micros, document("Screen $second"))
    if (second == 1) {
      screen.annotate(
        micros,
        RcRecordingAnnotation(RcRecordingAnnotation.BOX, 2 * SECOND, 1f, 2f, 3f, 4f),
      )
    }
    if (second == 2) {
      screen.input(micros + SECOND / 2, RcRecordedInput.Pointer(1, 0, 5f, 6f))
      screen.input(micros + SECOND / 2 + 1, RcRecordedInput.Pointer(3, 0, 5f, 6f))
    }
    if (second == 3) {
      dialog = recorder.track(micros, mapOf(RcStreamRecordingFormat.META_BOUNDS to "0,0,10,10"))
      dialog.version(micros, document("Dialog"))
    }
    if (second == 4) recorder.marker(micros, "four")
    if (second == 5) dialog!!.end(micros)
    if (second == 6) screen.input(micros, RcRecordedInput.Text("secret"))
  }
  // Nothing more until 9 s, then one last version.
  screen.version(9 * SECOND, document("Screen 9"))
  recorder.finish(10 * SECOND)
  return out.toByteArray()
}
