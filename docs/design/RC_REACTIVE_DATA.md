# Reactive data

An experiment: a Remote Compose document over a database's live queries, such as Room's or
Convex's. A server follows the queries, players are sent only the rows that changed, and a tap is a
mutation that shows at once, is answered, and goes back if it is refused.

It is off by default (`@ExperimentalRcReactiveData`), its API can change in any release, and only the
Compose player has it. All of the code is in `rc-reactive-data/`,
stacked on [structured data](RC_STRUCTURED_DATA.md) and the stream ([`RC_STREAM.md`](RC_STREAM.md)).
No module here knows a database: `rc-reactive-data/sample` has the one for a
[Room](https://developer.android.com/kotlin/multiplatform/room) database, `RoomSessions`.

Start with [`LiveQuery.kt`](../../samples/features/src/main/kotlin/ee/schimke/composeai/rcsamples/LiveQuery.kt),
the whole of it in one file over a list in memory.

## Adding it

Published from the release after 5.0.0, and in `rc-players-bom`. The server needs the first and the app
that plays its documents the second; both bring `rc-reactive-data` and structured data:

```kotlin
implementation("ee.schimke.composeai:rc-reactive-data-creation:<version>")
implementation("ee.schimke.composeai:rc-reactive-data-compose:<version>")
```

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

A write in the document is shown at once by itself. An action is only a name to the player: either
the document says what it should look like meanwhile (below), or the app does, with `expect`.

A mutation returns once the rows it changed have been shown. A query's rows alone don't say which
writes they have, and results can be skipped. So `RoomSessions` numbers each vote, in a table of votes
it writes in the vote's own transaction, and its `Flow` query reads the last number together with the
rows. A vote is answered once a result with its number, or a later one, has been shown.

The table also has each vote's `client` and `number`, so one that is sent again to a server that has
started again since is answered and not counted twice.

A database that isn't in the same process can go away: `live` is how players hear of it, which
`ReactiveTest` tries with a simulated one.

### Whole values instead of rows

A host that is only given whole values, such as a client's cache or a REST answer, finds what changed
with `rcJsonChanges`:

```kotlin
val keys = mapOf(rcDataPath(".talks") to RcDataStep.Field("id"))
feed = feed.changed(rcJsonChanges(before, after, keys))
```

Each field that differs changes alone. So does each row of a list that has its key in `keys`: one
scalar of it, or the whole row for anything else. A list without one is put whole.

## Optimistic updates

`optimisticUpdate` is an action for a click or any other handler. It changes the data, calls the
host's action, and undoes the changes if the host refuses it or fails:

```kotlin
var RemoteData<Talk>.votes by Talk::votes
var RemoteData<Talk>.voted by Talk::voted

RemoteModifier.clickable(
  optimisticUpdate("vote", talk) {
    talk.votes = talk.votes + 1.ri
    talk.voted = true.rb
  }
)
```

It goes as deep as the data does: a field of an object in the row, or an element of a list in it with
the row around it.

```kotlin
val RemoteData<Talk>.poll by Talk::poll
val RemoteData<Talk>.options by Talk::options
var RemoteData<Poll>.votes by Poll::votes
var RemoteData<Option>.count by Option::count

RemoteForEach(talk.options, key = Option::id) { option ->
  RemoteText(
    option.count.toRemoteString(),
    RemoteModifier.clickable(
      optimisticUpdate("choose", option) {
        option.count = option.count + 1.ri
        talk.poll.votes = talk.poll.votes + 1.ri
      }
    ),
  )
}
```

The host is asked for `choose` at `.talks[id=b].options[id=n]`.

- Kotlin can't let only a property's setter ask for a scope, so an assignment anywhere else compiles,
  and fails when the document is recorded.
- In the block a part that was assigned reads as what it was assigned, as a variable does.

An object or a list is assigned from another part of the data. It is all that is in that part when the
update runs, known to the document or not:

```kotlin
var RemoteData<Talk>.poll by Talk::poll

optimisticUpdate("copy", talk) {
  talk.poll = other.poll
  talk.poll.mine = true.rb
}
```

- What is assigned in the object afterwards goes over it, and what was assigned in it before is gone.
- The other part can be in another source of the same format, such as one the document brings with its
  first value. There is no way to put a new object together from its fields: assign the fields.
- In JSON it can be any object or list, in protobuf a message but not a repeated field, and in XML an
  element of the same name. Where a place can't hold it, or the other part has nothing, that change is
  passed over and the host is still asked.

An optional `unwind` says what a refusal or a failure leaves behind, once the changes are undone:

```kotlin
optimisticUpdate(
  "vote",
  talk,
  unwind = {
    talk.failed = true.rb
    talk.problem = reason
  },
) {
  talk.votes = talk.votes + 1.ri
  talk.failed = false.rb
  talk.problem = "".rs
}
```

- `reason` is what the host refused with (`RcMutationRefused`), and blank for any other failure. It can
  only be assigned as it is, so words around it go where the part is shown. Other values are worked
  out when the action runs.
- A conflict is a refusal: the player can't tell one, so the host does, and says so as its reason.
- What it assigns stays with its row until the host changes the same part, or the next update that
  assigns it, as here, is made. It is on this player only.
- A field that only the player writes, such as `problem`, need not be in what the host sends.

The app then needs no `expect`, and a design can change what shows meanwhile without a new app. The
host gets the same mutation as from `hostAction("vote", talk)`, and is not told what was shown.

- What it sets is a part of the data, in the same source as the part it is about. A state of the
  document's own, such as `remember { MutableRemoteBoolean(false) }`, is not undone, so it can't be
  set here.
- All the values are worked out when it runs, before the first is shown. They are worked out again
  when others change the data it is over, as below.
- When it succeeds, the changes give way to the data's own values in one step. The host decides what
  those are: a change that it does not make itself is gone then.
- A refusal undoes this update's changes only. Another that is still waiting goes on showing its own.

### Made again on top of what others do

Somebody else's vote can come while yours is on its way. `talk.votes + 1.ri` is then worked out again
from the new count, so both show. The update keeps how its values follow from the data, and goes with
its row; an update made after it for the same part is worked out from what it gives.

That must stop when the data may have your vote in it, or it would count twice. So the host says when it
takes a mutation (`Taken`), and only then starts it:

| | What shows for your vote |
| --- | --- |
| Not asked for yet, as with no connection | Worked out again over each change |
| Asked for, and not taken as far as the player knows | The same: nothing that came has it |
| Taken, and not answered | Stays as it last was: what comes may have it |
| Asked for, and the connection was lost | Stays, until the next connection says if it was taken |
| Answered | The data, once it is at the answer's revision |

So others' votes are hidden only while the host is at work on yours, not for the whole way there and back.
[Meteor](https://github.com/meteor/meteor/blob/devel/packages/ddp/DDP.md) has a message for the
other end of this (`updated`), and [Replicache](https://doc.replicache.dev/concepts/how-it-works)
makes pending mutations again in the same way.

- What is worked out again is numbers, booleans and texts that are put together from the data of the
  same source, and whole parts copied from it. Anything else in a value, such as a state of the
  document's own, is as it was at the tap. A value the player can't work out alone, such as an
  animated one, stays whole.
- What an app shows with `expect`, and what a document writes itself, stays as it is too.
- An update of the data that comes another way than the stream (`RcDataSources.apply`) can get here
  before `Taken`. With the mutation's outcome in it, that counts twice until `Taken` is here.

It is one operation of `RcReactiveData`, `OptimisticUpdate(name, ref, changes, unwind)` with the local id 16
of structured data's vendor
([`reactive-data.json`](../../rc-reactive-data/core/reactive-data.json)). Name the extension in the
host's `RcStreamOptions` too. For a player without it, `RcReactiveFeeds` makes the operation a
`DataHostAction`, or the plain host action that becomes: such a player shows the outcome only, and never unwinds.

## On the wire

`RcReactiveData` is a wire extension whose one operation is the optimistic update. Its messages
travel in the stream's extension messages, once both sides have said they have it.

| | Message | |
| --- | --- | --- |
| Up | `Hello(client)` | The same number for as long as the player keeps what it asked |
| Up | `Mutate(number, waiting, message)` | `waiting` is the oldest it has no answer for: older answers can be forgotten |
| Down | `Status(live, lists)` | Whether the database is reached, and which lists have their rows by key: a player asks for a row by its key even where the document has it by its place, as another may be there when it is sent |
| Down | `Taken(number, revision)` | The mutation is about to be made: nothing sent before this has it, nor has the source at that revision |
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
| Tap to outcome, on a Room database in memory of 100 rows | 2.4 ms, of which the database and `RoomSessions` are 1.7 |
| Player, from the change to its frame, at 20, 100 and 1,000 rows | 6, 10 and 28 to 33 ms |

The last is the one far from the least. At 1,000 rows about 60% of it is the player drawing every row,
those outside the window too, as it does for any document; making the copies again for the changed
data is about 12%. A long list wants a query with a limit until the player skips what can't be seen.

## Limits

- A feed is the same for all players of a host. A query for one user needs a host for that user.
- While the host is at work on a mutation, a change others make to the same part shows only with the
  answer.
- A mutation is made once, unless the server starts again, or forgets the player after more than
  1,024 others, between making it and answering. `RcMutation.client` and `number` are then the same,
  for a database that keeps them, as the sample's does.
- A player without the extensions that changes size gets a document made for that size. When rows
  also move in that same version, what a row held for itself, such as being selected, stays at its
  place. With the extensions it always goes with the row.
- Only the Kotlin player has it. Players over long polling get the plain document.
