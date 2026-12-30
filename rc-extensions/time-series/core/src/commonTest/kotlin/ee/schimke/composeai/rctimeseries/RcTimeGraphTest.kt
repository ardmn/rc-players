package ee.schimke.composeai.rctimeseries

import de.infix.testBalloon.framework.core.testSuite
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlin.time.Duration.Companion.seconds
import kotlin.time.measureTimedValue

/** The scale, gaps, buckets and thinning of a graph. */
val RcTimeGraphTest by testSuite {
  test("a scale covers the readings in its time alone, with room") {
    val readings = readings(0L to 100f, 10L to 1f, 20L to 3f, 30L to 2f, 40L to -50f, 50L to -50f)
    val frame = RcTimeFrame.fit(listOf(readings), 10, 30)
    assertEquals(0.84f, frame.low, 1e-4f)
    assertEquals(3.16f, frame.high, 1e-4f)
  }

  test("a scale covers a line where the graph cuts it off") {
    val frame = RcTimeFrame.fit(listOf(readings(0L to 0f, 100L to 100f)), 40, 60)
    assertTrue(frame.low < 40f && frame.low > 35f, "$frame")
    assertTrue(frame.high > 60f && frame.high < 65f, "$frame")
  }

  test("a scale for bars starts at 0, with no room under it") {
    val frame = RcTimeFrame.fit(listOf(readings(0L to 5f, 10L to 10f)), 0, 10, includesZero = true)
    assertEquals(0f, frame.low)
    assertEquals(10.8f, frame.high, 1e-4f)
  }

  test("a flat line is in the middle") {
    val frame = RcTimeFrame.fit(listOf(readings(0L to 20f, 10L to 20f)), 0, 10)
    assertEquals(0.5f, frame.y(20f), 1e-4f)
  }

  for ((low, high) in listOf(5f to null, null to -5f, 5f to 5f, null to null)) {
    test("a scale from $low to $high with nothing in it is still one") {
      val frame = RcTimeFrame.fit(emptyList(), 10, 10, low, high)
      assertTrue(frame.high > frame.low, "$frame")
      assertTrue(frame.end > frame.start, "$frame")
      if (low != null && high == null) assertEquals(low, frame.low)
      if (high != null) assertEquals(high, frame.high)
    }
  }

  test("a line has a break where readings are too far apart, and at one of NaN") {
    val readings =
      readings(0L to 1f, 10L to 2f, 50L to 3f, 60L to 4f, 65L to Float.NaN, 70L to 5f, gap = 10)
    val runs = readings.runs(RcTimeFrame(0, 100, 0f, 10f), 1000)
    assertEquals(listOf(listOf(1f, 2f), listOf(3f, 4f), listOf(5f)), runs.map { it.values() })
  }

  test("a line goes on to the readings on each side of the graph") {
    val readings = readings(0L to 1f, 10L to 2f, 20L to 3f, 30L to 4f, 40L to 5f)
    val runs = readings.runs(RcTimeFrame(15, 25, 0f, 10f), 100)
    assertEquals(listOf(listOf(2f, 3f, 4f)), runs.map { it.values() })
  }

  test("a series that holds is drawn in steps, to the end of the graph") {
    val readings = readings(0L to 1f, 10L to 2f, holds = true)
    val run = readings.runs(RcTimeFrame(0, 20, 0f, 10f), 100).single()
    assertEquals(listOf(0f, 0.5f, 0.5f, 1f), List(run.size, run::x))
    assertEquals(listOf(1f, 1f, 2f, 2f), run.values())
  }

  test("a value that holds from before the graph is drawn all the way across it") {
    val readings = readings(0L to 7f, holds = true)
    val run = readings.runs(RcTimeFrame(100, 200, 0f, 10f), 100).single()
    assertTrue(run.x(0) <= 0f)
    assertEquals(1f, run.x(run.size - 1))
  }

  test("thinning keeps each column's first, least, most and last") {
    val values = FloatArray(100_000) { (it % 97).toFloat() }
    values[54_321] = 1000f
    values[54_322] = -1000f
    val points = RcTimePoints.of(LongArray(values.size) { it.toLong() }, values)
    val run = RcTimeReadings(points).runs(RcTimeFrame(0, 99_999, -1000f, 1000f), 200).single()
    assertTrue(run.size <= 4 * 201, "${run.size}")
    assertTrue(1000f in run.values() && -1000f in run.values())
    assertEquals(0f, run.x(0))
    assertEquals(1f, run.x(run.size - 1))
    assertTrue(List(run.size, run::x).zipWithNext().all { (a, b) -> a <= b })
  }

  test("buckets start at local midnight, and one with no readings is left out") {
    val hour = 3_600_000L
    val offset = 2 * hour
    // 23:00 and 01:00 local, then one two days later.
    val readings = readings(21 * hour to 1f, 23 * hour to 2f, 70 * hour to 4f)
    val days = readings.bucketed(24 * hour, RcTimeAggregate.Sum, offset)
    assertEquals(
      RcTimePoints.of(-2 * hour to 1f, 22 * hour to 2f, 70 * hour to 4f),
      days.points,
    )
  }

  for ((aggregate, expected) in
    listOf(
      RcTimeAggregate.Mean to 3f,
      RcTimeAggregate.Min to 1f,
      RcTimeAggregate.Max to 6f,
      RcTimeAggregate.Sum to 9f,
      RcTimeAggregate.Last to 2f,
    )) {
    test("the $aggregate of a bucket passes over a NaN") {
      val readings = readings(0L to 1f, 1L to 6f, 2L to Float.NaN, 3L to 2f)
      assertEquals(RcTimePoints.of(0L to expected), readings.bucketed(10, aggregate, 0).points)
    }
  }

  for ((time, expected) in listOf(0L to 0, 4L to 0, 6L to 1, 18L to -1, 28L to 2, 34L to 2)) {
    test("the reading nearest to $time is number $expected") {
      val readings = readings(0L to 1f, 10L to 2f, 30L to 3f, gap = 10)
      assertEquals(expected, readings.nearest(time, 0, 40))
    }
  }

  for ((time, expected) in listOf(4L to 0, 9L to 0, 10L to -1, 11L to -1, 19L to -1, 20L to 2)) {
    test("the reading nearest to $time, with none from 10 to 20, is number $expected") {
      val readings = readings(0L to 1f, 10L to Float.NaN, 20L to 2f)
      assertEquals(expected, readings.nearest(time, 0, 20))
    }
  }

  test("a reading outside the graph is not the nearest") {
    val readings = readings(0L to 1f, 10L to 2f, 20L to 3f)
    assertEquals(1, readings.nearest(6, 6, 14))
    assertEquals(-1, readings.nearest(12, 11, 19))
  }

  test("a band is where both of its series have values") {
    val low = readings(0L to 1f, 10L to 1f, 20L to 1f)
    val high = readings(5L to 2f, 15L to 4f)
    val (a, b) = bandRuns(low, high, RcTimeFrame(0, 20, 0f, 10f), 100).single()
    assertEquals(listOf(0.25f, 0.5f, 0.75f), List(a.size, a::x))
    assertEquals(listOf(2f, 4f), b.values())
  }

  test("a band has a part for each overlap of the two series' parts") {
    // One goes on through the other's gap, and then the other way around.
    val low = readings(0L to 1f, 20L to 1f, 30L to Float.NaN, 40L to 1f, 50L to 1f, 60L to 1f)
    val high = readings(0L to 2f, 5L to 2f, 6L to Float.NaN, 10L to 3f, 45L to 3f)
    val bands = bandRuns(low, high, RcTimeFrame(0, 100, 0f, 10f), 100)
    val parts = bands.map { (a, b) -> listOf(a.x(0), a.x(a.size - 1)) to b.value(0) }
    assertEquals(
      listOf(listOf(0f, 0.05f) to 2f, listOf(0.1f, 0.2f) to 3f, listOf(0.4f, 0.45f) to 3f),
      parts,
    )
  }

  test("a band of 100,000 readings with a gap after each is drawn in one pass") {
    val times = LongArray(100_000) { it.toLong() }
    val values = FloatArray(times.size) { if (it % 2 == 0) 1f else Float.NaN }
    val readings = RcTimeReadings(RcTimePoints.of(times, values))
    val frame = RcTimeFrame(0, 99_999, 0f, 10f)
    val (bands, took) = measureTimedValue { bandRuns(readings, readings, frame, 1000) }
    assertEquals(50_000, bands.size)
    assertTrue(took < 5.seconds, "$took")
  }

  test("a band that starts at a step has the value after it") {
    val low = readings(0L to 0f, 10L to 10f, holds = true)
    val high = readings(10L to 20f, 20L to 20f)
    val (a, _) = bandRuns(low, high, RcTimeFrame(0, 20, 0f, 20f), 100).single()
    assertEquals(listOf(10f, 10f), a.values())
  }
}

private fun readings(
  vararg points: Pair<Long, Float>,
  gap: Long = 0,
  holds: Boolean = false,
) = RcTimeReadings(RcTimePoints.of(*points), gap, holds)

private fun RcTimeRun.values() = List(size, ::value)
