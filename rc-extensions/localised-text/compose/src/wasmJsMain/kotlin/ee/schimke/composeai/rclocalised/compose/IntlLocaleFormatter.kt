@file:OptIn(ExperimentalWasmJsInterop::class)

package ee.schimke.composeai.rclocalised.compose

import androidx.compose.runtime.Composable
import androidx.compose.ui.text.intl.Locale
import ee.schimke.composeai.rclocalised.RcNumberFormat
import ee.schimke.composeai.rclocalised.RcTextWidth
import ee.schimke.composeai.rclocalised.RcTimeFields
import ee.schimke.composeai.rclocalised.RcTimeFormat
import ee.schimke.composeai.rclocalised.RcTimePattern
import ee.schimke.composeai.rclocalised.RcTimeUnit
import ee.schimke.composeai.rclocalised.RcUnits

internal actual fun zoneOffsetSeconds(zone: String?, epochMillis: Long): Int? =
  if (zone == null || intlHasZone(zone)) intlOffset(epochMillis.toDouble(), zone.orEmpty())
  else null

internal actual fun deviceTimeZone(): String =
  js("new Intl.DateTimeFormat().resolvedOptions().timeZone || ''")

public actual fun platformLocaleFormatter(settings: RcLocaleSettings): RcLocaleFormatter =
  IntlLocaleFormatter(settings)

@Composable
public actual fun currentLocaleSettings(): RcLocaleSettings =
  RcLocaleSettings(Locale.current.toLanguageTag())

/** The browser's formatter, ECMAScript's `Intl`. */
private class IntlLocaleFormatter(private val settings: RcLocaleSettings) : RcLocaleFormatter {
  private val language = settings.language

  override val timeZone: String?
    get() = settings.timeZone

  override fun relativeTime(amount: Long, unit: RcTimeUnit, width: RcTextWidth): String =
    intlRelative(language, amount.toDouble(), unit.intl, width.intl)

  override fun dateTime(epochMillis: Long, format: RcTimeFormat, timeZone: String?): String =
    when (format) {
      is RcTimeFields -> format(epochMillis, epochMillis, format, timeZone)
      is RcTimePattern -> {
        val zone = zone(timeZone)
        format.parts.joinToString("") {
          when (it) {
            is RcTimePattern.Part.Literal -> it.text
            is RcTimePattern.Part.Field -> {
              val millis = epochMillis.toDouble()
              // Only these need it, and it is a date more to have formatted.
              val offset = if (it.symbol in "DxX") intlOffset(millis, zone) else 0
              intlField(language, millis, zone, offset, it.symbol.toString(), it.length)
            }
          }
        }
      }
    }

  /** The first of [timeZone] and the reader's that the browser knows, or empty for the device's. */
  private fun zone(timeZone: String?): String =
    listOfNotNull(timeZone, settings.timeZone).firstOrNull(::intlHasZone).orEmpty()

  override fun timeRange(
    startMillis: Long,
    endMillis: Long,
    fields: RcTimeFields,
    timeZone: String?,
  ): String = format(startMillis, endMillis, fields, timeZone)

  private fun format(start: Long, end: Long, fields: RcTimeFields, timeZone: String?): String {
    val hourCycle =
      when (settings.hour24) {
        true -> "h23"
        false -> "h12"
        null -> ""
      }
    val zone = zone(timeZone)
    return intlDateTime(
      language,
      start.toDouble(),
      end.toDouble(),
      fields.at(zone.ifEmpty { null }, start, end).skeleton,
      zone,
      hourCycle,
    )
  }

  override fun duration(parts: List<RcDurationPart>, width: RcTextWidth): String =
    intlList(
      language,
      parts.joinToString("\n") { (amount, unit) ->
        checkNotNull(intlNumber(language, amount.toDouble(), 1, 0, 0, true, unit.intl, width.intl))
      },
      width.intl,
    )

  override fun number(
    value: Double,
    format: RcNumberFormat,
    unit: String?,
    width: RcTextWidth,
  ): String {
    val grouping = format.grouping.appliesTo(value)
    fun write(value: Double, unit: String) =
      intlNumber(
        language,
        value,
        format.minimumInteger,
        format.minimumFraction,
        format.maximumFraction,
        grouping,
        unit,
        width.intl,
      )
    return when (unit) {
      null -> checkNotNull(write(value, ""))
      RcUnits.PERCENT -> checkNotNull(write(value / 100, unit))
      else -> write(value, unit) ?: withSymbol(checkNotNull(write(value, "")), unit)
    }
  }

  private val RcTimeUnit.intl
    get() = name.lowercase()

  private val RcTextWidth.intl
    get() = name.lowercase()
}

private fun intlRelative(language: String, amount: Double, unit: String, style: String): String =
  js(
    """new Intl.RelativeTimeFormat(language, { style: style, numeric: amount === 0 ? 'auto' : 'always' })
      .format(amount, amount === 0 ? 'second' : unit)""",
  )

private fun intlHasZone(zone: String): Boolean =
  js(
    """{
      try { new Intl.DateTimeFormat('en', { timeZone: zone }); return true; }
      catch (e) { return false; }
    }""",
  )

private fun intlDateTime(
  language: String,
  start: Double,
  end: Double,
  skeleton: String,
  zone: String,
  hourCycle: String,
): String =
  js(
    """{
      const has = (field) => skeleton.includes(field);
      const options = {};
      if (has('G')) options.era = 'short';
      if (has('y')) options.year = has('yy') ? '2-digit' : 'numeric';
      if (has('MMMM')) options.month = 'long';
      else if (has('MMM')) options.month = 'short';
      else if (has('M')) options.month = has('MM') ? '2-digit' : 'numeric';
      if (has('EEEE')) options.weekday = 'long';
      else if (has('EEE')) options.weekday = 'short';
      if (has('d')) options.day = has('dd') ? '2-digit' : 'numeric';
      if (has('j')) options.hour = has('jj') ? '2-digit' : 'numeric';
      if (has('m')) options.minute = '2-digit';
      if (has('s')) options.second = '2-digit';
      if (has('S')) options.fractionalSecondDigits = skeleton.split('S').length - 1;
      if (has('zzzz')) options.timeZoneName = 'long';
      else if (has('z')) options.timeZoneName = 'short';
      else if (has('OOOO')) options.timeZoneName = 'longOffset';
      else if (has('O')) options.timeZoneName = 'shortOffset';
      else if (has('vvvv')) options.timeZoneName = 'longGeneric';
      else if (has('v')) options.timeZoneName = 'shortGeneric';
      if (has('j') && hourCycle) options.hourCycle = hourCycle;
      if (zone) options.timeZone = zone;
      const format = new Intl.DateTimeFormat(language, options);
      // Asked for a zone alone, it adds a date.
      if (!/[yMEdj]/.test(skeleton)) {
        return format.formatToParts(start).find((it) => it.type === 'timeZoneName').value;
      }
      return start === end ? format.format(start) : format.formatRange(start, end);
    }""",
  )

/** How far [zone] is ahead of UTC at [millis], in seconds. */
private fun intlOffset(millis: Double, zone: String): Int =
  js(
    """{
      const options = { hourCycle: 'h23', era: 'short', year: 'numeric', month: 'numeric',
        day: 'numeric', hour: 'numeric', minute: 'numeric', second: 'numeric' };
      if (zone) options.timeZone = zone;
      const at = {};
      for (const part of new Intl.DateTimeFormat('en-u-ca-gregory-nu-latn', options).formatToParts(millis)) {
        at[part.type] = part.type === 'era' ? part.value : Number(part.value);
      }
      const local = new Date(0);
      // Not Date.UTC, for which the year 26 is 1926. The year 1 BC is 0.
      local.setUTCFullYear(at.era === 'BC' ? 1 - at.year : at.year, at.month - 1, at.day);
      local.setUTCHours(at.hour, at.minute, at.second);
      return Math.round(local.getTime() / 1000 - Math.floor(millis / 1000));
    }""",
  )

/**
 * The field [symbol], [length] letters long, of a Unicode pattern. `Intl` reads no patterns, and
 * lays a date out itself, so each field is asked for in a date and taken out of it.
 */
private fun intlField(
  language: String,
  millis: Double,
  zone: String,
  offset: Int,
  symbol: String,
  length: Int,
): String =
  js(
    """{
      const digits = (number, minimum) => new Intl.NumberFormat(language,
        { minimumIntegerDigits: minimum, useGrouping: false }).format(number);
      const part = (type, options, locale) => {
        if (zone) options.timeZone = zone;
        const parts = new Intl.DateTimeFormat(locale || language, options).formatToParts(millis);
        const found = parts.find((it) => it.type === type) ||
          parts.find((it) => type === 'year' && it.type === 'relatedYear');
        return found ? found.value : '';
      };
      const calendar = new Intl.DateTimeFormat(language).resolvedOptions().calendar;
      // In English, as some languages have a word for a number: in Japanese, for an era's first year.
      const number = (type) => {
        const options = { calendar: calendar, numberingSystem: 'latn' };
        options[type] = 'numeric';
        return Number(part(type, options, 'en'));
      };
      const clock = (type) => {
        const options = { hourCycle: 'h23', numberingSystem: 'latn' };
        options[type] = 'numeric';
        return parseInt(part(type, options, 'en'), 10);
      };
      const width = length === 4 ? 'long' : length === 5 ? 'narrow' : 'short';
      switch (symbol) {
        case 'G': return part('era', { era: width });
        case 'y': {
          let year = number('year');
          // China's and Korea's calendars count years in cycles of 60, and Intl tells the Gregorian.
          if (calendar === 'chinese' || calendar === 'dangi') year = (year + 56) % 60 + 1;
          return length === 2 ? digits(year % 100, 2) : digits(year, length);
        }
        case 'M':
        case 'L': {
          if (length < 3) {
            const month = number('month');
            if (!isNaN(month)) return digits(month, length);
            // China's leap months have a mark beside their number.
            return part('month', { month: 'numeric', numberingSystem: 'latn' })
              .replace(/[0-9]+/, (month) => digits(Number(month), length));
          }
          // All of it: in Japanese the month is a number, and what says so isn't in its part. The
          // narrow name is without that.
          const options = { month: width };
          if (zone) options.timeZone = zone;
          const alone = length === 5 ? part('month', options)
            : new Intl.DateTimeFormat(language, options).format(millis);
          if (symbol === 'L') return alone;
          // In a date, which some languages have another form of the name for, but others a number.
          const dated = part('month', { month: width, day: 'numeric' });
          return /^\p{N}+$/u.test(dated) ? alone : dated;
        }
        case 'd': return digits(number('day'), length);
        case 'D': {
          // Counted back to the year before, since the year is that of the language's calendar. In
          // UTC, where every day has 24 hours.
          const options = { year: 'numeric', numberingSystem: 'latn', timeZone: 'UTC' };
          // Japan's years are the Gregorian ones, but are numbered again as an era begins.
          if (calendar === 'japanese') options.calendar = 'gregory';
          const year = new Intl.DateTimeFormat(language, options);
          const local = millis + offset * 1000;
          const shown = year.format(local);
          let day = 1;
          while (day < 400 && year.format(local - day * 86400000) === shown) day++;
          return digits(day, length);
        }
        // In a date, which some languages have another form of the short name for, as German's.
        case 'E': return part('weekday', { weekday: width, day: 'numeric' });
        case 'c': return part('weekday', { weekday: width });
        case 'a': return part('dayPeriod', { hour: 'numeric', hourCycle: 'h12' });
        case 'h': return digits(clock('hour') % 12 || 12, length);
        case 'H': return digits(clock('hour'), length);
        case 'K': return digits(clock('hour') % 12, length);
        case 'm': return digits(clock('minute'), length);
        case 's': return digits(clock('second'), length);
        case 'S': {
          const thousandths = ((millis % 1000) + 1000) % 1000;
          return digits(Math.floor(thousandths / Math.pow(10, 3 - length)), length);
        }
        case 'z': return part('timeZoneName', { timeZoneName: length === 4 ? 'long' : 'short' });
        case 'O':
          return part('timeZoneName', { timeZoneName: length === 4 ? 'longOffset' : 'shortOffset' });
        case 'v':
          return part('timeZoneName', { timeZoneName: length === 4 ? 'longGeneric' : 'shortGeneric' });
        default: {
          if (symbol === 'X' && offset === 0) return 'Z';
          const two = (value) => String(Math.floor(value)).padStart(2, '0');
          const ahead = Math.abs(offset);
          const colon = length === 3 || length === 5 ? ':' : '';
          const minutes = (ahead / 60) % 60;
          return (offset < 0 ? '-' : '+') + two(ahead / 3600) +
            (length === 1 && Math.floor(minutes) === 0 ? '' : colon + two(minutes)) +
            // Which zones had until they were made whole, about a century ago.
            (length < 4 || ahead % 60 === 0 ? '' : colon + two(ahead % 60));
        }
      }
    }""",
  )

/** Null for a unit the browser doesn't have, which is any that isn't in ECMAScript's own list. */
private fun intlNumber(
  language: String,
  value: Double,
  integer: Int,
  minimum: Int,
  maximum: Int,
  grouping: Boolean,
  unit: String,
  width: String,
): String? =
  js(
    """{
      const options = {
        minimumIntegerDigits: integer,
        minimumFractionDigits: minimum,
        maximumFractionDigits: maximum,
        // As ICU and Foundation round.
        roundingMode: 'halfEven',
      };
      if (!grouping) options.useGrouping = false;
      if (unit === 'percent') options.style = 'percent';
      else if (unit) { options.style = 'unit'; options.unit = unit; options.unitDisplay = width; }
      try { return new Intl.NumberFormat(language, options).format(value); }
      catch (e) { return null; }
    }""",
  )

private fun intlList(language: String, lines: String, style: String): String =
  js(
    """new Intl.ListFormat(language, { type: 'unit', style: style }).format(lines.split('\n'))""",
  )
