# Reactive data sample

A list of sessions people vote on, kept in a
[Room](https://developer.android.com/kotlin/multiplatform/room) database with the SQLite it bundles.
There is nothing to install or start. The design is
[`RC_REACTIVE_DATA.md`](../../docs/design/RC_REACTIVE_DATA.md).

- `Session.kt`: the table's row, and the document that shows the rows.
- `RoomSessions.kt`: the queries, and what follows them for the document. Each vote is also a row of
  the `Vote` table, whose number says when the list has it, and which keeps one that is sent again from
  counting twice. An app would delete old ones, but not the last.

```sh
./gradlew :rc-reactive-data-sample:test
```

`RoomTest` is the whole path, from a tap to the database and back to every player. `ReactiveTest` has
a simulated database, which can also be slow, or go away and come back.

```sh
# The numbers in the design note. It writes them to measure.txt in the temporary directory.
./gradlew :rc-reactive-data-sample:test --tests '*MeasureTest*' -Prc.reactive.measure=1
```

Room tells of changes made through the same `SessionDatabase`; those another process makes don't show
by themselves.
