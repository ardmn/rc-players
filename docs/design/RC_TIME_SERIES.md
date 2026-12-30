# Time series

An experiment: a document names a series of readings and says how to draw it. The host adds one
reading at a time, and the player works out the rest: the scale, the gaps, how many points the width
has room for, and which reading is under a finger. The document is not made again.

It is off by default (`@ExperimentalRcTimeSeries`), its API can change in any release, and only the
Compose player has it. All of the code is in
`rc-extensions/time-series/`, and it uses only what any vendor's extension can
([`RC_OEM_EXTENSIONS.md`](RC_OEM_EXTENSIONS.md)). Start with
[`TimeSeries.kt`](../../samples/features/src/main/kotlin/ee/schimke/composeai/rcsamples/TimeSeries.kt),
which is all of it in one file.

| A day, with the sensor off for three hours | After one reading of 35 °C | A finger dragged to 08:00 |
| --- | --- | --- |
| ![A line with a gap, and a stepped target](../../renders/time-series/room.png) | ![The same graph over a larger scale](../../renders/time-series/rescaled.png) | ![The value and time under the finger](../../renders/time-series/dragged.png) |

| The sum of each day | The least, most and mean of each hour | A player without the extension |
| --- | --- | --- |
| ![Seven bars](../../renders/time-series/week.png) | ![A band around a line](../../renders/time-series/range.png) | ![The card's texts, and no graph](../../renders/time-series/none.png) |

## Adding it

Published from 5.0.0, and in `rc-players-bom`. A document's creator needs the first and the app that
plays it the second; both bring `rc-time-series`, the operations alone:

```kotlin
implementation("ee.schimke.composeai:rc-time-series-creation:<version>")
implementation("ee.schimke.composeai:rc-time-series-compose:<version>")
```

## What an author writes

```kotlin
val temperature = rememberTimeSeries("temperature", gapAfter = 30.minutes)
val scale = rememberTimeScale(temperature, length = 24.hours, end = RcTimeEnd.Now)
val scrub = rememberTimeScrub()
val reading = rememberReading(scale, temperature, scrub.position)

RemoteText(reading.value.toRemoteString() + " °C at " + reading.time())
RemoteCanvas(RemoteModifier.fillMaxWidth().height(120.rdp)) {
  followTouch(scrub)
  drawTimeLine(scale, temperature, 2.rdp.toPx(), blue)
  drawCircle(blue, 4.rdp.toPx(), RemoteOffset(reading.x * width, reading.y * height))
}
```

- **A series** is a name the host knows. `gapAfter` is how far apart two readings may be and still be
  joined. A series that `holds`, such as a thermostat's target, keeps each value until the next.
- **Buckets** are the mean, least, most, sum or last of each hour, day or other length of a series,
  from local midnight. They are a series too.
- **A scale** is the time a graph covers, and the values from its bottom to its top. It ends at the
  latest reading, or now. The player fits the values to the readings shown, unless the document gives
  `low` or `high`. Drawings that share a scale line up.
- **Drawings** are a line, an area, bars and the band between two series.
- **A reading** is what a series has at a place across the graph. Its value, time and position are
  ordinary remote values, so the marker and the labels are drawn as anything else is.
- **A scrub** is where a finger was last. It follows a drag, not a tap, and stays where it was let go.

## What a host does

```kotlin
val store = RcTimeSeriesStore()
RcComposePlayer(document, RcPlayerExtensions(RcTimeSeriesPlayerExtension(store)))

store.append("temperature", System.currentTimeMillis(), 20.4f)
```

Readings are in order of time, and one of NaN says there is no value from then on. The store keeps the
last 10,000 of each series unless it is told otherwise. The document may bring its first readings
itself (`rememberTimeSeries(initial = …)`); the host's come after them.

A line is thinned to what its width can show: of the readings in one column of pixels, the first, the
least, the most and the last. A peak is never lost, and the same document has more detail on a wall
than on a watch.

## Over a stream

`RcTimeSeriesFeeds` is the creator's side, given to `rcDocumentHost` among its extensions. The document
goes out once. After that each reading goes out alone, in a message of less than 60 bytes. A player
that comes back says how many readings it has, and is sent those it missed, or all of them when the
creator no longer has those.

## On the wire

The vendor id is `0x5953`, which structured data has too, and the operations are `0x30` to `0x36`.
[`RcTimeSeriesOperations.kt`](../../rc-extensions/time-series/core/src/commonMain/kotlin/ee/schimke/composeai/rctimeseries/RcTimeSeriesOperations.kt)
has their fields.

| Operation | What it does |
| --- | --- |
| `0x30` `RcTimeSeries` | Declares a series, with any first readings |
| `0x31` `RcTimeBuckets` | Declares a series of another's buckets |
| `0x32` `RcTimeScale` | Declares the time and values of a graph |
| `0x33` `RcDrawTimeSeries` | Draws a line, an area or bars over the canvas |
| `0x34` `RcDrawTimeBand` | Fills what is between two series |
| `0x35` `RcTimeValue` | Gives a value the reading at a place, or an end of the scale |
| `0x36` `RcTimeText` | Gives a text the time at a place, or of the reading there |

Times are written as the difference from the one before, so a reading each minute takes seven bytes.

## What it doesn't do

- **A player without the extension draws no graph**, and its texts of readings are empty, as the last
  picture shows. An edit makes a document of the readings there are now for such a player: see
  [`RC_EXTENSION_LOWERING.md`](RC_EXTENSION_LOWERING.md).
- **Texts are in one form**: `14:05`, `2026-12-28`, or both, in the player's time zone. A reading's
  `epochSecond` is there for an extension that writes them in the reader's language.
- **Buckets have one length.** Where the clocks change within a graph, those of the other side of the
  change start an hour off local midnight.
- **A mean is of the readings**, however unevenly they are spread, and not weighted by time.
- **No labels or grid lines at round values.** A document can place a text at each end with
  `rememberTimeAt`, and give `low` and `high` itself.
- **A player with a time source of its own** (`LocalRcTimeSource`) needs the same one given to
  `RcTimeSeriesPlayerExtension`, which works out time zones with it.
