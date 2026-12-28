# Reactive data

An experiment: a Remote Compose document over a database's live queries, such as Room's or
Convex's. A server follows the queries, players are sent only the rows that changed, and a tap is a
mutation that shows at once, is answered, and goes back if it is refused.

Nothing here is published, and nothing is on by default. All of the code is in `rc-reactive-data/`,
stacked on [structured data](RC_STRUCTURED_DATA.md) and the stream ([`RC_STREAM.md`](RC_STREAM.md)).
No module here knows a database: `rc-reactive-data/sample` has the one for a
[Room](https://developer.android.com/kotlin/multiplatform/room) database, `RoomSessions`.

## Who does what

| | Structured data | Reactive data |
| --- | --- | --- |
| Rows to players | Updates by path and key, each with the revision it goes from and to; one that was missed is caught up | Finds the fewest changes between two results of a query (`RcLiveList`) |
| Taps to the server | Tells it what was tapped or written, once, with no answer | A numbered mutation: answered, refused with a reason, and sent again after a lost connection |
| What shows meanwhile | A write stays until the server changes the same part | It stays until the outcome is here, whatever else comes (`RcDataSources.hold`) |
| The connection | | `RcReactiveStatus`: connected, how many are pending, why the last was refused |
| Players without extensions | Get a plain document, with the rows written into it | Their taps are mutations too, with no answer |

## The two sides

```kotlin
val feeds = RcReactiveFeeds(listOf(sessionFeed()), scope, live = database.connected) { mutation ->
  // Returns once the rows it changed have been shown, or throws RcMutationRefused.
  database.vote(mutation.event)
}
val sessions = feeds.list("sessions", listOf(RcDataStep.Field("rows")), by = RcDataStep.Field("id"))
database.onRows { rows -> sessions.show(rows.map { it.row() }) }

rcDocumentHost(display, extensions = feeds.extensions, …) { SessionList() }
```

```kotlin
val player = remember { RcReactivePlayer(expect = ::expectVote) }
val extensions = remember { RcPlayerExtensions(*player.extensions.toTypedArray()) }
RcStreamPlayer(downstream, onUpstream, extensions)
if (!player.status.connected) Text("Offline")
```

A write in the document is shown at once by itself. An action is only a name to the player, so
`expect` says what it should look like meanwhile.

A mutation returns once the rows it changed have been shown. A query that returns a `Flow` doesn't say
which of its results is the first to have a write, so `RoomSessions` takes only the news that the
table changed from Room, and reads it in one place, after each vote too. A database that isn't in the
same process can go away: `live` is how players hear of it, which `ReactiveTest` tries with a
simulated one.

## On the wire

`RcReactiveData` is a wire extension with no operations, so a document never needs it. Its messages
travel in the stream's extension messages, once both sides have said they have it.

| | Message | |
| --- | --- | --- |
| Up | `Hello(client)` | The same number for as long as the player keeps what it asked |
| Up | `Mutate(number, waiting, message)` | `waiting` is the oldest it has no answer for: older answers can be forgotten |
| Down | `Status(live, lists)` | Whether the database is reached, and which lists have their rows by key: a player asks for a row by its key even where the document has it by its place, as another may be there when it is sent |
| Down | `Answer(number, refused, revision)` | The revision that has the outcome, which may come after the answer |

A player goes from what it showed to the outcome in one step: it lets go of its own value when the
data is at the answer's revision, not when the answer is here.

## How close to the least it is

`MeasureTest` prints these. They are from a four-core Linux machine, on the desktop JVM, with server
and players in one process. Compressed is one deflate window for the connection, as a WebSocket has.

One vote, in bytes, plain / compressed after the first few:

| | To the player | |
| --- | --- | --- |
| The least there is, a place and a number | 4 / 5 | |
| Reactive data | 145 / 13 to 19 | The same at 20 and 1,000 rows |
| A plain document, for a player without extensions | 45 to 49 / 26 to 34 | |

Moving a row is 130 / 28 and a new one 195 / 58, at any size. As a plain document they grow with the
list: 2,554 / 520 and 5,291 / 262 at 1,000 rows. The first load of 1,000 rows is 78 / 11 kB, and
244 / 77 kB as a plain document. The tap itself is 116 / 10 up, and its answer 61 / 10 down.

So a connection wants compression: without it an update is mostly the names of its source and fields.

| Time | |
| --- | --- |
| Find what changed in 1,000 rows | 0.2 ms, once for all players |
| Send it to 1,000 players | 6 to 8 ms, 0.02 to 0.03 ms of processor time each |
| Tap to outcome, on a Room database in memory of 100 rows | 1.7 ms, of which the database and `RoomSessions` are 1.6 |
| Player, from the change to its frame, at 20, 100 and 1,000 rows | 6, 10 and 28 to 33 ms |

The last is the one far from the least. At 1,000 rows about 60% of it is the player drawing every row,
those outside the window too, as it does for any document; making the copies again for the changed
data is about 12%. A long list wants a query with a limit until the player skips what can't be seen.

## Limits

- A feed is the same for all players of a host. A query for one user needs a host for that user.
- What a player shows meanwhile is a value, not a function: two people voting at once see their own
  count until the answer, then the right one.
- A mutation is made once, unless the server starts again, or forgets the player after more than
  1,024 others, between making it and answering. `RcMutation.client` and `number` are then the same,
  for a database that keeps them.
- A player without the extensions that changes size gets a document made for that size. When rows
  also move in that same version, what a row held for itself, such as being selected, stays at its
  place. With the extensions it always goes with the row.
- Only the Kotlin player has it. Players over long polling get the plain document.
