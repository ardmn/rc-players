# Samples of new features

One file for each feature, to read from top to bottom: what the app has, the document that is made,
and the player that shows it. Nothing is shared between them, so any one can be copied as it is.

| Sample | What it shows |
| --- | --- |
| [`VendorDrawing`](src/main/kotlin/ee/schimke/composeai/rcsamples/VendorDrawing.kt) | A drawing operation of your own, a sparkline: how it is written, used in a document, and drawn |
| [`HostList`](src/main/kotlin/ee/schimke/composeai/rcsamples/HostList.kt) | A document with one row in it, played once for each contact the app has, where each row keeps its own state |
| [`PartVisibility`](src/main/kotlin/ee/schimke/composeai/rcsamples/PartVisibility.kt) | A schedule in one document, which tells the app which of its talks were on the screen |
| [`StructuredData`](src/main/kotlin/ee/schimke/composeai/rcsamples/StructuredData.kt) | A document that reads the app's JSON and writes back into it |
| [`StreamedData`](src/main/kotlin/ee/schimke/composeai/rcsamples/StreamedData.kt) | A server that sends its players each change of the data, and an ordinary document to a player that can't read it |
| [`LiveQuery`](src/main/kotlin/ee/schimke/composeai/rcsamples/LiveQuery.kt) | A query's rows, kept up to date, and a tap that shows at once and is then taken or refused |
| [`LiveMedia`](src/main/kotlin/ee/schimke/composeai/rcsamples/LiveMedia.kt) | A camera that plays inside a card, under the card's own text and pause button |
| [`MediaControls`](src/main/kotlin/ee/schimke/composeai/rcsamples/MediaControls.kt) | A video with buttons and a seek bar the card draws itself, over the player's commands |
| [`LocalisedText`](src/main/kotlin/ee/schimke/composeai/rcsamples/LocalisedText.kt) | One document that is in each reader's language: times that count down, dates, numbers and patterns |
| [`Particles`](src/main/kotlin/ee/schimke/composeai/rcsamples/Particles.kt) | Compose Foundation's particle API in a document: snow that settles on a card, a fire, and fireworks at a tap |
| [`TimeSeries`](src/main/kotlin/ee/schimke/composeai/rcsamples/TimeSeries.kt) | A graph of a room's temperature that takes one new reading at a time, and shows the value under a finger |

![Five of the samples, after some taps](../../renders/feature-samples/samples.png)

![TimeSeries, after a new reading](../../renders/time-series/sample.png)

![Particles, after two taps](../../renders/cmp-particles-state/sample.png)

```sh
./gradlew :rc-feature-samples:run -Psample=LiveQuery
```

The features are experimental and only the Compose player has them, except `Particles`: any player
of the AndroidX or widgets operations plays its document. `HostList`,
`StructuredData`, `StreamedData` and `LiveQuery` need modules published from the release after 5.0.0.

`SamplesTest` taps through each one. `-Prc.samples.renders=<directory>` keeps its pictures.
