package ee.schimke.composeai.rcplayer.editstream

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage.Changeset
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage.Document
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage.Resync
import ee.schimke.composeai.rcplayer.editstream.RcStreamMessage.Start
import ee.schimke.composeai.rcplayer.protocol.RcColumnLayout
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcLayoutContent
import ee.schimke.composeai.rcplayer.protocol.RcNoArg
import ee.schimke.composeai.rcplayer.protocol.RcOpcodes
import ee.schimke.composeai.rcplayer.protocol.RcOperation
import ee.schimke.composeai.rcplayer.protocol.RcRootLayout
import ee.schimke.composeai.rcplayer.protocol.RcTextData
import ee.schimke.composeai.rcplayer.protocol.RcVersion
import ee.schimke.composeai.rcplayer.protocol.RcWireException
import kotlin.random.Random
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals

/**
 * What a player does with stream data that arrived damaged: it reads it as something, or refuses it
 * with an exception that says so. Any other failure is a fault even where a caller catches every
 * `RuntimeException`: a Wasm build without range checks traps on an index out of bounds, which
 * cannot be caught at all.
 *
 * Every damaged copy depends only on the test and the attempt, so a failing one can be run again.
 */
val RcDamagedStreamSuite by testSuite {
  val previous = screen(listOf(1, 2, 3, 4))
  val next = screen(listOf(4, 1, 7, 3), label = "Now")
  val changeset = RcChangeset.derive(previous, next)

  testSuite("a damaged message") {
    val messages =
      listOf(
        Start(stream = 77L, oneWay = true),
        Document(seq = 300, to = -5L, bytes = byteArrayOf(1, 2, 3, 4)),
        Changeset(seq = 300, from = 9L, to = -5L, changeset = byteArrayOf(1, 2, 3, 4)),
        RcStreamMessage.End(RcStreamMessage.END_GONE),
        RcStreamMessage.Hello(stream = 77L, held = -5L),
        RcStreamMessage.Display(1080, 2400, 2.6f, 1.3f, dark = true, locale = "ga-IE"),
        RcStreamMessage.Ack(seq = 300, version = -5L),
        Resync(held = -5L, reason = RcStreamMessage.RESYNC_GAP),
        RcStreamMessage.Event(RcStreamEvent.HostActionMetadata(7, "metadata")),
        RcStreamMessage.Event(
          RcStreamEvent.HostNamedAction("name", RcStreamValue.FloatListValue(floatArrayOf(1f, 2f))),
        ),
      )
    for (message in messages) {
      val name = (message as? RcStreamMessage.Event)?.event ?: message
      test("${name::class.simpleName}") {
        val frame = message.encode()
        assertEquals(message, RcStreamMessage.decode(frame))
        forEachDamaged(frame) { RcStreamMessage.decode(it) }
      }
    }

    test("several in one body") {
      forEachDamaged(RcStreamMessage.encodeFrames(messages)) { RcStreamMessage.decodeFrames(it) }
    }
  }

  testSuite("a changeset") {
    test("damaged") {
      forEachDamaged(changeset) {
        RcChangeset.apply(previous, it)
      }
    }

    // Whole operations with operands that make no sense: damage to a real changeset seldom gets
    // this far, because most of it is literal bytes.
    for ((operation, name) in OPERATIONS.withIndex()) {
      test("with a senseless $name") {
        acceptsAll((0 until ATTEMPTS).asSequence()) { attempt ->
          val random = Random(operation * ATTEMPTS + attempt)
          val out = RcByteBuffer(64)
          out.u8(RcChangeset.CHANGESET)
          out.varint(RcWireIndex.of(previous).operationCount)
          out.int32(0)
          out.varint(previous.size)
          out.varint(0)
          repeat(random.nextInt(4)) { out.varint((1 shl 3) or random.nextInt(2)) }
          out.varint((random.operand() shl 3) or operation)
          repeat(random.nextInt(4)) { out.varint(random.operand()) }
          RcChangeset.apply(previous, out.toByteArray())
        }
      }
    }

    test("damaged, described for a log") {
      forEachDamaged(changeset) { RcChangeset.describe(it) }
    }

    test("damaged, summarized for a log") {
      forEachDamaged(changeset) { RcChangeset.summarize(it) }
    }
  }

  test("a damaged recording") {
    val file = ArrayList<Byte>()
    val recorder = RcStreamRecorder(sink = { file.addAll(it.toList()) })
    val track = recorder.track(0, mapOf(RcStreamRecordingFormat.META_TITLE to "Screen"))
    track.version(0, previous)
    track.version(1_000, next)
    track.input(1_500, RcRecordedInput.Text("typed"))
    recorder.asset(1_600, "https://example.test/a.png", "image/png", byteArrayOf(1, 2, 3))
    recorder.marker(1_700, "here")
    recorder.finish(2_000)
    forEachDamaged(file.toByteArray()) { RcStreamRecording.read(it) }
  }

  test("a receiver given a damaged changeset keeps its version and recovers") {
    val first = RcWireIndex.of(previous)
    val second = RcWireIndex.of(next)
    forEachDamaged(changeset) { damaged ->
      if (damaged.contentEquals(changeset)) return@forEachDamaged
      val receiver = RcStreamReceiver()
      receiver.receive(Start(stream = 1L))
      receiver.receive(Document(1, first.contentHash64, previous))
      val update =
        receiver.receive(Changeset(2, first.contentHash64, second.contentHash64, damaged))
      if (update.version == null) {
        assertContentEquals(previous, receiver.current?.bytes)
        assertEquals(
          listOf(Resync(first.contentHash64, RcStreamMessage.RESYNC_REPLAY_FAILED)),
          update.upstream,
        )
        receiver.receive(Document(3, second.contentHash64, next))
      }
      assertContentEquals(next, receiver.current?.bytes)
    }
  }
}

private const val ATTEMPTS = 500

private val OPERATIONS = listOf("SKIP", "DOWN", "UP", "REMOVE", "MOVE", "INSERT", "UPDATE", "PATCH")

/** Small as a rule, as real counts are, but sometimes as large or as negative as a varint holds. */
private fun Random.operand(): Int =
  when (nextInt(6)) {
    0 -> nextInt()
    1 -> Int.MAX_VALUE - nextInt(4)
    else -> nextInt(12)
  }

/** [read] given every prefix of [bytes], and copies with one to four bytes changed. */
private fun forEachDamaged(bytes: ByteArray, read: (ByteArray) -> Unit) {
  val cuts = bytes.indices.asSequence().map { "cut to $it bytes" to bytes.copyOf(it) }
  val copies =
    (0 until ATTEMPTS).asSequence().map { attempt ->
      val random = Random(attempt)
      val copy = bytes.copyOf()
      repeat(1 + random.nextInt(4)) {
        // The start, where the counts and lengths are, as often as the rest.
        val at = random.nextInt(if (random.nextBoolean()) minOf(16, copy.size) else copy.size)
        copy[at] = if (random.nextInt(3) == 0) -1 else random.nextInt(256).toByte()
      }
      "copy $attempt" to copy
    }
  acceptsAll(cuts + copies) { (_, damaged) -> read(damaged) }
}

/**
 * [read] on every attempt, failing at the end with all of those that ended in anything but a
 * refusal: thousands of generated inputs are no use as tests of their own, but none hides another.
 */
private fun <T> acceptsAll(attempts: Sequence<T>, read: (T) -> Unit) {
  val failures = ArrayList<Pair<String, Throwable>>()
  for (attempt in attempts) {
    try {
      read(attempt)
    } catch (_: IllegalArgumentException) {
      // Refused, as a caller expects.
    } catch (_: RcWireException) {
      // Refused by the document's own decoder.
    } catch (failure: Throwable) {
      failures += "${if (attempt is Pair<*, *>) attempt.first else attempt}" to failure
    }
  }
  if (failures.isEmpty()) return
  val list = failures.joinToString("\n") { (attempt, failure) -> "attempt $attempt: $failure" }
  throw AssertionError("${failures.size} attempts failed:\n$list", failures.first().second)
}

private fun screen(rows: List<Int>, label: String = "Row"): ByteArray {
  val operations = ArrayList<RcOperation>()
  for (row in rows) operations += RcTextData(1000 + row, "$label $row")
  operations += RcRootLayout(1)
  operations += RcLayoutContent(2)
  for (row in rows) {
    operations += RcColumnLayout(100 + row, -1, 1, 1, RcFloatWord.literal(row.toFloat()))
    operations += RcNoArg(RcOpcodes.CONTAINER_END)
  }
  repeat(2) { operations += RcNoArg(RcOpcodes.CONTAINER_END) }
  return RcDocumentCodec.encode(RcDocument(RcHeader(RcVersion(1, 1, 0)), operations))
}
