# Extensions in players that don't have them

**Status: experimental**, not published.

A document with one of rc-players' extensions needs a player that has it. Lowering is an edit that
writes the extension's operations with built-in ones, so that any player shows the document: a widget
on Android 16, or AndroidX's own player.

![Cards with a graph each: with the extension, lowered in this player, and lowered in AndroidX's](../../renders/extension-lowering/graphs.png)

*The time series sample's cards. Left: the extension. Middle: lowered, in the same player. Right:
lowered, in AndroidX's Android player.*

```kotlin
val lowered =
  document.lowerExtensions(
    listOf(
      RcLocalisedTextLowering(icuLanguage("de")),
      RcTimeSeriesLowering(mapOf("temperature" to readings)),
      RcLiveMediaLowering,
      RcPartVisibilityLowering,
    )
  )
lowered.document
lowered.notes // What the player will show differently.
```

```sh
rcedit -r temperature=day.csv lower card.rc > plain.rc
rcedit appwidget36 card.rc > widget.rc # Lowers first, then does the rest for a widget.
```

Lower a document as the last step, for the players that need it, and keep the original: what is lost
can't be read back.

## What becomes of each extension

| Extension | Lowered to | What is different |
| --- | --- | --- |
| Localised text | Time fields, integer expressions and lists of words | The language is chosen when it is lowered |
| Time series | Paths, a loop of bars, lists of values | The graph is of the readings there were |
| Live media | A named image, named values and named actions | The app sets the pictures and does what a control asks |
| Part visibility | Nothing | The app isn't told what was seen |

### Localised text

**Dates and times still work.** Each field, such as the hour or the day of the week, is a built-in
`TimeAttribute` that the player works out in the reader's time zone. Words come from lists that it
picks from. "5 minutes ago", a duration, a phase or a clock goes on with the player's clock, with
nothing sent. The extension looks once a minute at a time that is hours away. A lowered document can't
change how often it looks, so what can change on any second is worked out every second.

What is fixed is the language, with its order, words, plurals and digits. On the JVM and on Android
`icuLanguage(tag)` has any that ICU has; `RcEnglish` is on every platform. For readers of several
languages, make a document for each.

- A time that can change, in a zone that the document names, keeps the offset the zone has when it is
  lowered.
- Dates are in the Gregorian calendar, where the extension has the language's own, such as the Persian
  one. That is a note.
- A time in ISO 8601 stays what the document has it as, even if the app may set another: no built-in
  operation reads a date from text. A time in seconds or milliseconds can change.
- How long it is to or from a time before 1970 is counted from 1970. Its date is right.
- A number that can change has the decimals that a float of its size has, about seven digits in all,
  and stops at 2,147,483,647.

### Time series

A graph is a picture of the readings, at the size its component turns out to have. The value and the
time under a finger are read from lists, in 200 steps along the graph unless `columns` says otherwise,
so scrubbing works. A player stops drawing after 20,000 operations in all, so a graph of more than 500
bars, or one after 1,000 bars in other graphs, has square ones, drawn as one shape.
Lower the document again for later readings.

### Live media

No built-in operation plays anything, so this leaves the work to the app. The document has a named
image where the video was, a named value for each thing it reads of the player, and a named action for
each control. `RcLoweredMediaNames("camera.door")` has the names. Until the app sets them the still
shows and controls look disabled.

- An app has to check that a command is available before it does it, and send new pictures itself.
- An app's own command arrives after one action for each of its arguments.

## Writing one for another extension

Implement `RcExtensionLowering` from `:rc-extension-lowering`. `lower` is called for each operation
of the extension, with an `RcLoweringScope` to write to:

- **Declare the ids that the operation declared.** Everything that reads them then needs no change.
- **`emit` writes where the operation was; `text`, `numbers` and `declare` ahead of the document**,
  where a constant is there for everything.
- **`RcInt` writes integer expressions** with ordinary operators, and splits one that is too long.
- **A macro's body is lowered where it is**, once for all its calls, so a value it is called with is
  never a constant there.
- **Call `note` for everything that will look or behave differently.** An operation that writes
  nothing is removed.

AndroidX's player ignores a value whose id is 10,000 or more, without a word, and a list has to have an
id from `0x200000` to `0x2FFFFF`; `newId` and `newArrayId` give such ids.

It also refuses a whole document in which an expression comes to NaN, or reads a value that is NaN.
Lowered text is empty while its number is infinite, and isn't calculated from it. A number that is
itself NaN can't be guarded against there: an app that shows a document in AndroidX's player should
set another value.

## Not done

- **Streams.** A lowered document is made once: `RcTimeSeriesFeeds` and the like still leave the graph
  out for a player without the extension. A server can lower each version it sends to one.
- **Structured data and reactive data** have flatteners of their own: see
  [`RC_STRUCTURED_DATA.md`](RC_STRUCTURED_DATA.md).
