package ee.schimke.composeai.rctimeseries

import de.infix.testBalloon.framework.core.testSuite
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcOperationCodec
import ee.schimke.composeai.rcplayer.protocol.RcWireReader
import ee.schimke.composeai.rcplayer.protocol.RcWireWriter
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNull

/** Each operation and message is read back as it was written, and nonsense is refused. */
val RcTimeSeriesOperationsTest by testSuite {
  val points = RcTimePoints.of(1_000L to 1f, 1_000L to 2f, 61_000L to Float.NaN, 9_000_000L to -4f)
  val reference = RcFloatWord(0x7fc00000 or 77)
  for (operation in
    listOf(
      RcTimeSeries(50, "a", 60_000, holds = true, initial = points),
      RcTimeSeries(50, "a", 0, holds = false, initial = RcTimePoints.Empty),
      RcTimeBuckets(51, 50, 3_600_000, RcTimeAggregate.Max),
      RcTimeScale(52, listOf(50, 51), 1000, RcTimeEnd.Now, reference, null, true),
      RcTimeScale(52, emptyList(), 0, RcTimeEnd.Latest, null, RcFloatWord.literal(4f), false),
      RcDrawTimeSeries(52, 50, RcTimeDrawing.Bars, RcFloatWord.literal(2f)),
      RcDrawTimeBand(52, 50, 51),
      RcTimeValue(53, 52, RcTimeValue.NoSeries, reference, RcTimeRead.Low),
      RcTimeText(54, 52, 50, reference, RcTimeFormat.DateTime),
    )) {
    test("$operation is read back") { assertEquals(operation, operation.copied()) }
  }

  test("a minute's reading takes seven bytes") {
    assertEquals(7 * 100, bytesOfMinutes(101) - bytesOfMinutes(1))
  }

  test("a time that is out of range is refused") {
    val output = RcWireWriter()
    output.writeInt(1)
    output.writeLong(Long.MAX_VALUE)
    output.writeU8(0)
    output.writeInt(0)
    assertFailsWith<IllegalArgumentException> {
      RcTimePoints.decode(RcWireReader(output.toByteArray()))
    }
  }

  test("readings out of order are refused") {
    assertFailsWith<IllegalArgumentException> { RcTimePoints.of(2L to 1f, 1L to 1f) }
    assertFailsWith<IllegalArgumentException> { points + RcTimePoints.of(5L to 1f) }
  }

  test("the numbers of the operations are 0x30 to 0x36") {
    assertEquals(
      (0x59530030..0x59530036).toList(),
      RcTimeSeriesExtension.codecs.map { it.spec.opcode },
    )
  }

  for (message in
    listOf(
      RcTimeSeriesMessage.Held(mapOf("a" to RcTimeRevision(7, 3), "b" to RcTimeRevision(8, 0))),
      RcTimeSeriesMessage.Readings("a", null, RcTimeRevision(7, 4), points),
      RcTimeSeriesMessage.Readings("a", 3, RcTimeRevision(7, 4), RcTimePoints.of(5L to 1f)),
    )) {
    test("$message is read back") {
      assertEquals(message, RcTimeSeriesMessage.decode(message.encode()))
      assertNull(RcTimeSeriesMessage.decode(message.encode() + 0))
      assertNull(RcTimeSeriesMessage.decode(message.encode().dropLast(1).toByteArray()))
    }
  }
}

private fun bytesOfMinutes(count: Int): Int {
  val output = RcWireWriter()
  val times = LongArray(count) { 1_700_000_000_000 + it * 60_000L }
  RcTimePoints.encode(output, RcTimePoints.of(times, FloatArray(count)))
  return output.toByteArray().size
}

private fun RcTimeSeriesOperation.copied(): RcTimeSeriesOperation {
  val output = RcWireWriter()
  @Suppress("UNCHECKED_CAST")
  (codec as RcOperationCodec<RcTimeSeriesOperation>).encode(output, this)
  val input = RcWireReader(output.toByteArray())
  return codec.decode(input).also { input.ensureExhausted() }
}
