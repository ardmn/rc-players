# Text in the reader's language

**Status: experimental** (`@ExperimentalRcLocalisedText`), so its API can change in any release. Only
the Compose player has it.

A document that says "5 minutes ago" has that in one language, and it is wrong a minute later. With
these operations a document holds the time or the number instead, and how it is to look. The player
writes the words in its reader's language, and writes them again as time passes. Nothing is sent.

![One document as readers of English, German, Japanese and Arabic see it](../../renders/localised-text/languages.png)

*One document, five minutes before a talk, for four readers. It is
[`LocalisedText.kt`](../../samples/features/src/main/kotlin/ee/schimke/composeai/rcsamples/LocalisedText.kt),
a sample in one file.*

```kotlin
RemoteText(rememberRelativeTime(RemoteInstant.ofIsoText(entity.lastChanged)))
```

```kotlin
RcComposePlayer(bytes, RcPlayerExtensions(rememberRcLocalisedText()))
```

## Adding it

Published from 5.0.0, and in `rc-players-bom`. A document's creator needs the first and the app that
plays it the second; both bring `rc-localised-text`, the operations alone:

```kotlin
implementation("ee.schimke.composeai:rc-localised-text-creation:<version>")
implementation("ee.schimke.composeai:rc-localised-text-compose:<version>")
```

On Android it needs API 24, for the platform's own formatters.

## What a document can hold

| In creation | What the player writes |
| --- | --- |
| `rememberRelativeTime(instant)` | `5 min ago`, `in 2 hours`, `now`; from a week away, the date |
| `rememberDateTime(instant, format)` | A date, a time or both, by fields or by a pattern |
| `rememberTimeRange(start, end)` | `2:05 – 2:50 PM`, with what the two share written once |
| `rememberDuration(seconds)` | `1 hr, 5 min` |
| `rememberDuration(start, end)` | The same for the time between two instants |
| `rememberTimeBetween(start, end, unit)` | Not text: that time as a float, to calculate with |
| `rememberLocalisedNumber(value, unit)` | `21,5 °C`; the units are CLDR's, in `RcUnits` |
| `rememberLocalisedNumber(value, pattern)` | `1.250,50` for `#,##0.00` |
| `rememberPlural(count, forms)` | The one of a document's own texts that goes with the number: `1 talk`, `3 talks` |
| `rememberTimePhase(start, end)` | Not text: an integer for before, during or after, to choose content by |

Each is an ordinary `RemoteString` (or `RemoteInt` or `RemoteFloat`), so it can be joined, compared and put anywhere
one goes. An instant is a constant, seconds, milliseconds or ISO 8601 text in the document's values,
or `RemoteInstant.Now`. One that isn't set yet makes an empty text. A time zone can be a value of the document's too;
otherwise it is the reader's.

The document's own sentences are not translated. A plural says which language its texts are in, since
their grammar goes by that, whoever reads them.

## The time between two instants

```kotlin
val left = rememberDuration(RemoteInstant.Now, end) // "1 hr, 5 min"
val progress = rememberTimeBetween(start, RemoteInstant.Now) / rememberTimeBetween(start, end)
```

`rememberDuration` writes how long it is between the two, whichever is first. `rememberTimeBetween` is
the number of seconds, minutes, hours or days from the first to the second, with a fraction: negative
when the second is earlier, and 0 while either isn't set. With `RemoteInstant.Now` as one of them, both
go on as time passes: each second for a number of seconds or minutes, and for a text that shows
seconds, and otherwise each minute.

A day is 24 hours here, also when the clocks change. Weeks, months and years are not units of a length,
since a month and a year aren't always as long. A float has whole seconds up to 194 days, so ask for
hours or days beyond that. The text is made from the instants themselves, and is exact for any length.

## Fields and patterns

These are ICU4X's two ways to say how a date looks, and both are formats of `rememberDateTime`.

**Fields** name what is shown and leave the order to the language. `RcTimeFields.of` takes the options
of ICU4X's field sets (its semantic skeletons):

```kotlin
RcTimeFields.of(RcDateFields.MonthDayWeekday, RcTimePrecision.Minute, length = RcDateLength.Long)
```

| ICU4X | Here |
| --- | --- |
| `dateFields`: `D`, `MD`, `YMD`, `DE`, `MDE`, `YMDE`, `E`, `M`, `YM`, `Y` | `RcDateFields` |
| `timePrecision`: hour, minute, optional minute, second, and a second's decimals | `RcTimePrecision`, to three decimals |
| `zoneStyle` | `RcZoneStyle`, without the location and the exemplar city, which browsers have no names for |
| `length`: long, medium, short | `RcDateLength` |
| `alignment: column` | `aligned = true` |
| `yearStyle`: auto, full, with era | `RcYearStyle`. In a short date, `Auto` always has two digits; ICU4X writes a year long past in full |

**Patterns** fix the order: `RcTimePattern("EEE d MMM, HH:mm")`, in the syntax of
[UTS 35](https://unicode.org/reports/tr35/tr35-dates.html#Date_Format_Patterns), as ICU4X's
`DateTimePattern` reads them. Names and digits are still the reader's, but the order and the clock are
the pattern's in every language, which is seldom right for more than one. Text goes in quotes. The
fields are `G y M L d D E c a h H K m s S z O v x X`. ICU4X also has `U r u F g e b A V`, which the
browser's `Intl` can't write, and which are refused as the document is made, as is the six-letter weekday.
A browser also has fewer names than ICU for a calendar that isn't usual in the reader's language, and
writes the month's number there.

**Numbers.** `RcNumberPattern` is a UTS 35 pattern: `#,##0.00`, `000`, `0.0%`, `~#,##0 'talks'`. ICU4X
has no such patterns, only the options they stand for, which are `RcNumberFormat`: how many digits,
and the grouping strategy (`Auto`, `Never` or `Min2`; `Always` isn't on every version of Android). A
`,` in a pattern says that digits are grouped, and the language where, as in ICU4X. Currencies,
exponents, significant digits and a separate negative form are refused.

ICU4X itself isn't used, only its vocabulary: it would be a second copy of the data that each platform
has already. So the words are those of the platform's own CLDR, and can differ between platforms and
their versions.

## The player's half

| Platform | Formatter |
| --- | --- |
| Desktop | ICU4J |
| Android, from API 24 | `android.icu`: the same source, compiled over Android's package |
| Apple | Foundation |
| Browser | `Intl`, with a pattern put together from its parts |

`RcLocaleFormatter` is the interface between. An app can give the player another, for wording of its
own, or for a screenshot test that has to read the same on every machine. `RcLocaleSettings` has the
reader's language, zone and 12- or 24-hour clock; `rememberRcLocalisedText()` follows the platform's
as they change. The language can carry a numbering system, `ar-u-nu-latn`.

A time that is minutes away is written again each second, and one that is hours away each minute, so a
device isn't kept awake for it.

## Players without it

Each function takes a `fallback`, which such a player shows: a text made with the document, or any
other `RemoteString`. Without one it shows nothing. The operation and its fallback are each behind a
`Skip`, and a player reads only one of them. See
[Players without the extension](RC_OEM_EXTENSIONS.md#players-without-the-extension).

An edit writes the same texts with built-in operations, in one language, where dates and times still
follow the clock: see [`RC_EXTENSION_LOWERING.md`](RC_EXTENSION_LOWERING.md).

## On the wire

Vendor id `0x5953`, which all of rc-players' extensions share, with the vendor's numbers `0x20` to
`0x2F`:

| | Operation | Fields after the id it declares |
| --- | --- | --- |
| `0x20` | `LocalisedRelativeTime` | instant, width, days until it is a date |
| `0x21` | `LocalisedDateTime` | instant, format (fields or a pattern), zone |
| `0x22` | `LocalisedTimeRange` | start, end, fields, zone |
| `0x23` | `LocalisedDuration` | seconds, width, how many units |
| `0x24` | `LocalisedNumber` | value, unit, width, digits, grouping, prefix, suffix |
| `0x25` | `LocalisedPlural` | value, language, a text for each form |
| `0x26` | `LocalisedTimePhase` | start, end |
| `0x27` | `LocalisedTimeBetween` | start, end, the unit's length in seconds |
| `0x28` | `LocalisedDurationBetween` | start, end, width, how many units |

## Modules

| | |
| --- | --- |
| `:rc-localised-text` | The operations and the plural rules, in `rc-extensions/localised-text/core` |
| `:rc-localised-text-creation` | The `remember…` functions |
| `:rc-localised-text-compose` | The player's extension and the formatters |

The tests of the patterns run on the desktop, on macOS and in a browser against the same expected
texts. Android's formatter is compiled in CI and not tested: its source is the desktop's.
