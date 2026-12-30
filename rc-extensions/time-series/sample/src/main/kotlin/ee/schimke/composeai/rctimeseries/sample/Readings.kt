package ee.schimke.composeai.rctimeseries.sample

import ee.schimke.composeai.rctimeseries.RcTimePoints
import kotlin.math.PI
import kotlin.math.sin

const val MINUTE = 60_000L
const val HOUR = 60 * MINUTE
const val DAY = 24 * HOUR

/** A made up temperature every five minutes of the day from [start]; the sensor was off for 3 h. */
fun day(start: Long): RcTimePoints {
  val times = (0..DAY step 5 * MINUTE).filter { it !in 9 * HOUR + 1..<12 * HOUR }
  return RcTimePoints.of(
    times.map { start + it }.toLongArray(),
    times.map { temperature(it) }.toFloatArray(),
  )
}

private fun temperature(sinceStart: Long): Float {
  val hours = sinceStart.toDouble() / HOUR
  val ripple = 0.25 * sin(hours * 5) + 0.15 * sin(hours * 11.3)
  return (19.5 + 2 * sin((hours - 7) / 12 * PI) + ripple).toFloat()
}

/** What the thermostat was set to: it says so only when someone changes it. */
fun targets(start: Long): RcTimePoints =
  RcTimePoints.of(start - DAY to 18f, start + 6 * HOUR to 21f, start + 22 * HOUR to 18f)

/** What was used in each hour of the [days] from [start], in kWh. */
fun energy(start: Long, days: Int): RcTimePoints {
  val hours = List(days * 24) { it }
  return RcTimePoints.of(
    hours.map { start + it * HOUR }.toLongArray(),
    hours
      .map { (0.3 + 0.2 * sin(it / 24.0 * 2.1) + if (it % 24 in 17..21) 0.8 else 0.0).toFloat() }
      .toFloatArray(),
  )
}
