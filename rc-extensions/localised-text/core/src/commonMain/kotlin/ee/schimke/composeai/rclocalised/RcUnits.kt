package ee.schimke.composeai.rclocalised

/** A unit of time, and how many seconds it is; a month and a year are the average ones. */
@ExperimentalRcLocalisedText
public enum class RcTimeUnit(public val seconds: Long) {
  Second(1),
  Minute(60),
  Hour(3_600),
  Day(86_400),
  Week(604_800),
  Month(2_629_746),
  Year(31_556_952);

  public companion object {
    /**
     * The units of an [RcDuration] and an [RcTimeBetween], the largest first. A day is 24 hours.
     */
    public val OfDurations: List<RcTimeUnit> = listOf(Day, Hour, Minute, Second)
  }
}

/** The units an [RcNumber] can be in, by CLDR's identifiers. */
@ExperimentalRcLocalisedText
public object RcUnits {
  public const val PERCENT: String = "percent"

  /**
   * Every unit, with its symbol for a platform whose formatter doesn't know the unit. A browser's
   * knows none of the electrical ones, for example.
   */
  public val SYMBOLS: Map<String, String> =
    mapOf(
      PERCENT to "%",
      "celsius" to "°C",
      "fahrenheit" to "°F",
      "kelvin" to "K",
      "degree" to "°",
      "millimeter" to "mm",
      "centimeter" to "cm",
      "meter" to "m",
      "kilometer" to "km",
      "inch" to "in",
      "foot" to "ft",
      "mile" to "mi",
      "gram" to "g",
      "kilogram" to "kg",
      "ounce" to "oz",
      "pound" to "lb",
      "milliliter" to "mL",
      "liter" to "L",
      "meter-per-second" to "m/s",
      "kilometer-per-hour" to "km/h",
      "mile-per-hour" to "mph",
      "hectopascal" to "hPa",
      "lux" to "lx",
      "volt" to "V",
      "ampere" to "A",
      "watt" to "W",
      "kilowatt" to "kW",
      "kilowatt-hour" to "kWh",
      "byte" to "B",
      "kilobyte" to "kB",
      "megabyte" to "MB",
      "gigabyte" to "GB",
    )

  public val ALL: Set<String> = SYMBOLS.keys
}
