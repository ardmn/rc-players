# RC streams: live documents between a creator and its players

**Status:** implemented in Kotlin: the session protocol and both ends (`rc-player-edit-stream`),
the CMP player on Android, the JVM and Wasm (`RcStreamPlayer`), CMP creation (`rcDocumentStream`)
and the browser's Wasm receiver (`rc-player-edit-stream-js`). Swift is next. A version after the
first travels as a changeset, Compose's change list for a document:
[RC_CHANGESETS.md](RC_CHANGESETS.md) has the encoding, how changesets are made and measured, and
how the Android simulator's display lists fit.

This document covers:

- the **session protocol** around the changesets, with resync and an upstream channel;
- the **creation API** that returns a stream of these messages;
- **player support** that applies an update inside a live composition, touching only what changed.

The order is the Compose Multiplatform (CMP) player and CMP creation first, then the browser's
TypeScript player and the Swift player.

It replaces the Android simulator's `docs/design/SIMULATOR_RC_STREAMING.md`. That design proposed a
grouped envelope, because it judged diffing whole documents unworkable when RC renumbers ids. A
remap solved the renumbering, so the simulator is one creator among others (see
[The simulator](#the-simulator)).

## Why

A creator that redraws a UI as Remote Compose today sends a whole document per change. Two examples
are a server-driven screen and the simulator mirroring a device. The player then decodes it, throws
away everything it built for the last one, and composes again. Between two versions little usually
changes: a clock's text, a switch, a scroll step, a row.

A changeset makes the bytes on the wire about the size of the change. Around it, a stream needs:

1. **A session.** A receiver that misses a changeset is out of step. It has to be able to say so,
   and each changeset has to name the version it starts from.
2. **A creation API**, so a creator does not wire derivation to its own capture loop.
3. **Players that update in place**, rather than rebuilding their state and recomposing everything
   for each version.

## Goals and non-goals

Goals:

- **The document stays a document.** Every version a player holds is an ordinary `.rc` document,
  byte for byte the one the creator wrote. The format does not change.
- **Small changes cost little.** A change costs about its size on the wire and in the player. A
  player recomposes, lays out and draws only what changed, and switches atomically from one
  version to the next.
- **Recovery is always possible.** A player that loses its document, reconnects, restarts or
  receives something it cannot apply gets back in step in one exchange.
- **The transport is not ours.** The protocol works over any ordered, reliable message channel: a
  WebSocket, a gRPC stream, an in-process `Flow`. It also works, with keyframes, over one-way
  channels: server-sent events, broadcast, files.
- **The same bytes everywhere.** Kotlin, Swift and the browser share one encoding. Each port is
  held to fixtures written by the Kotlin implementation.

Non-goals:

- Changing the `.rc` format or AndroidX's writer.
- Synchronising the player's own runtime state back into the document (see
  [What a version is](#what-a-version-is)).
- Several creators feeding one player, and merging concurrent edits. A stream has one creator; a
  creator may have many players.
- Security. The transport authenticates. The protocol only bounds what it allocates, as replay
  already does (`RcWireLimits`).

## What a version is

A **version** is a document's bytes. Its identity is a 64-bit content hash of those bytes
(`RcWireIndex.contentHash64`, the FNV-1a/Murmur hash a changeset names its result by, without the
fold to 32 bits).

- **Same bytes:** replay is byte-exact and decoding is deterministic. Two players holding the same
  hash hold the same structure and the same initial values, on any platform.
- **What a version does not cover:** the player's runtime state. That is animation clocks, scroll
  positions, text typed into a field, host-set named values, and variables changed by actions. Two
  players on the same version may show different state, which is correct.

So ownership is split:

| Owned by | What | How it changes |
|---|---|---|
| The creator | The document: structure and initial values | A new version |
| The player | Runtime state | Input, time, host writes |

When a new version arrives, the player keeps its runtime state for everything that still exists.
It applies a new initial value only where the creator changed it. A creator that needs a player's
state, for example a field's text, gets it as an upstream event and renders a version that
includes it.

**How a match is confirmed:**

1. **Before applying.** A changeset message names the version it starts from (`from`). The player
   compares it with what it holds, and refuses before doing any work.
2. **After applying.** The player checks the bytes it produced against `to`.
3. **Across implementations.** Each port replays the Kotlin implementation's fixtures and must
   produce identical bytes and the same decoded document.

No hash of runtime state is part of the protocol. A test build may send one in its acks to check
that state was carried.

## The session protocol

### Messages

Every message is one binary frame: a `u8` type, then its fields. Integers are unsigned LEB128
varints unless marked otherwise; `u64` is big-endian; `bytes` is a varint length and then that many
bytes. Unknown types are ignored, so either side can add messages; `version` changes only for a
change a peer cannot ignore.

Creator to player (**downstream**):

| Type | Message | Fields | Meaning |
|---|---|---|---|
| `0x01` | `Start` | `version`, `u64 stream`, `flags` | A new stream. `stream` is random per creator stream, so a restarted creator is a new stream. `flags & 1`: one-way (no upstream will be read). |
| `0x02` | `Document` | `seq`, `u64 to`, `bytes document` | A whole version. Always valid whatever the player holds. |
| `0x03` | `Changeset` | `seq`, `u64 from`, `u64 to`, `bytes changeset` | The version `to`, as a changeset ([RC_CHANGESETS.md](RC_CHANGESETS.md)) against `from`. |
| `0x04` | `End` | `reason` | The stream is over for good and cannot be resumed. 0: done (the last version is the document's final state), 1: error, 2: replaced, 3: gone (the document no longer exists). |
| `0x05` | `ToExtension` | `id`, `bytes payload` | For the player's half of a vendor's extension ([Extensions](#extensions)). |

Player to creator (**upstream**):

| Type | Message | Fields | Meaning |
|---|---|---|---|
| `0x41` | `Hello` | `version`, `features`, `u64 stream`, `u64 held` | Sent first. `held` is the version the player still has from `stream`, or 0. `features` is below. |
| `0x42` | `Display` | `width`, `height` (px), `f32 density`, `f32 fontScale`, `flags`, `locale` | What the creator should render for. Sent after `Hello` and whenever it changes. `flags & 1`: dark. |
| `0x43` | `Ack` | `seq`, `u64 version` | The player now shows `version`. |
| `0x44` | `Resync` | `u64 held`, `reason` | The player cannot continue from what it was sent. `held` is what it has now, or 0. Reasons: 1 unknown `from`, 2 changeset failed, 3 gap in `seq`, 4 document rejected, 5 lost state. |
| `0x45` | `Event` | `kind`, fields | A player event for the creator: `HostAction(id)`, `HostActionMetadata(id, text)`, `HostNamedAction(name, value)` (the CMP runtime's `RcPlayerEvent`s). |
| `0x46` | `Extensions` | count, then `id`, `version` each | The vendors' extensions the player reads. Sent ahead of `Hello`; a player that has none need not send it. |
| `0x47` | `FromExtension` | `id`, `bytes payload` | From the player's half of an extension to the creator's. |

`features` is a bit set of what the player can apply:

- bit 0, `REMAP`: changesets that move ids by a remap. A player without it receives renumbered
  operations rewritten instead. This is how the Swift player starts, before its id table exists
  (see [Swift](#swift)).

Apart from that and the list of extensions, there is no negotiation. The creator never offers a choice of starting version and the player
never keeps a history: a player holds one version, so there is one candidate.

### Extensions

A document may use a vendor's operations ([RC_OEM_EXTENSIONS.md](RC_OEM_EXTENSIONS.md)), which a
player without the extension can't read. The player lists what it reads, ahead of its `Hello`, so the
creator knows before it sends a version. Each entry has the extension's `version`. A version reads all
that an earlier one wrote, so the creator sends the operations when the player's version is its own or
a later one. A change that breaks that rule needs another id. A creator that hears no list takes the
player to read none.

What a player is sent instead is the creator's choice. `rcDocumentHost(extensions = …)` flattens the
document: each version of the content is made into one without the operations, and those are
versions of the same stream, with changesets between them as usual. With
`RcExtensionForm.Flattened` every player gets that, whatever it reads. A request that can't be
answered with a list, a long-poll or a one-way player, says what it reads in the call, or is flattened.
A player that connects to a finished document gets it flattened too, whatever it reads: `End` follows
at once, so an extension could send it nothing. Finishing doesn't wait for what an extension has yet
to send the players that are connected.

`ToExtension` and `FromExtension` carry what an extension's two halves say to each other, such as new
data for its operations. The stream doesn't read the payloads, and gives them no `seq` and no
version: they are in order with everything else, and an extension that has to recover from a lost one
numbers them itself. That also lets the same payload reach the player outside the stream. A peer
without the extension ignores them.

### The creator's end

The creator keeps the versions it made, the newest whole and the rest as the changesets between
them, up to `ringSize` versions (default 64) and `historyBytes` (default 1 MiB), whether or not a
player is connected ([Gaps and closing](#gaps-and-closing)). For each player it keeps:

- `sent`: the last version it sent;
- `acked`: the last version the player acknowledged;
- the count of messages in flight.

Its rules:

- **A new version.** Send `Changeset(from = sent)`, or `Document` when the changeset would be
  larger.
- **Back-pressure.** With more than `maxInFlight` unacknowledged messages (default 2), stop sending
  and keep only the newest version. When an ack arrives, send a changeset from `sent` to the newest
  version. A changeset can be derived between any two versions, so a slow player skips the versions in
  between at no extra cost.
- **`Hello` or `Resync`.** If `held` is still kept, send `Changeset(from = held)`; otherwise send
  `Document`. A new connection is a `Hello`, so reconnects, page reloads and evicted players all
  take this path.
  A `Document` that answers a `Resync` is not counted as in flight, because a player that refuses
  it too says nothing.
- **`Ack` of the last message.** The player holds the version it names, whatever a `Resync` or `Hello`
  sent before it said.
- **`Display`.** The version depends on the display, so render again for the new one and send it
  like any other new version. Every field counts: size, density and font scale change the layout
  (the content composes with the player's `LocalDensity`), and theme and locale reach the content
  as `LocalRcStreamDisplay`, for strings and colours. A change of the locale alone renders again.
  A creator with many players composes once per distinct display (`rcDocumentHost`, up to
  `maxDisplays` besides its own), all one stream: a player whose display changes moves to that
  display's composition, keeps its numbering (`RcStreamSource.adopt`), and gets a changeset from
  the version it holds, made for the old display, to the new display's newest. A composition no
  player is on any more stops; its versions are kept (`maxDisplays` displays' worth). Each
  display's source looks for a version it does not keep in the others
  (`RcStreamSource.elsewhere`), so a player that reconnects, and says `Hello` before its
  `Display`, still gets a changeset from what it holds, whichever display it was made for.
- **Fan-out.** Players on the same version need the same changeset. Cache derived changesets by
  `(from, to, remap)`: a player that did not advertise `FEATURE_REMAP` gets one that moves no ids,
  never one derived for a player that did.
- **One-way.** With no upstream, send a `Document` keyframe every `keyframeEvery` versions
  (default 30). Also send one once the changeset bytes since the last keyframe exceed the
  document's size. A late or broken player waits for the next keyframe.

### The player's end

The player keeps `stream`, `held` (the version it shows) and the last `seq` it applied. Its rules:

- **`Start`.** A different `stream` means the old version is from another creator: `held` becomes
  0, and the player sends `Hello(stream, held = 0)`.
- **`End`.** The stream is over: keep showing the version held, apply nothing more of it, and name
  it in no later `Hello`. Do not reconnect.
- **`Document`.** Always apply it.
- **`Changeset`.** Apply only if `seq` is above the last applied and `from == held`. A gap in
  `seq` is not a miss: `from` names the base, so the creator's recovery answer
  (`Changeset(from = held)`, with a later `seq`) applies as any other. Otherwise drop it and send
  `Resync`, once per miss: the changesets already in flight behind the miss are dropped without
  asking again. Applying throws on a bad changeset or a hash mismatch; then keep the version held,
  drop the slot table (it may be part applied) and send `Resync(held, 2)`.
- **A version that does not decode.** A `Document`, or the result of a `Changeset`, that is not a whole
  document (no header, an operation that does not decode) is refused like a bad hash: keep the
  version held and send `Resync(held, 4)` or `Resync(held, 2)`. It is decoded before it is
  accepted, and the player keeps what was decoded, so this costs nothing extra.
  A player that refuses a whole document while its `Resync` is outstanding asks no more, since the
  creator would only send it again. It asks once the creator moves on: at the first changeset `from`
  the refused version.
- **Duplicates.** Ignore anything with a `seq` at or below the last applied, so a retransmission
  after a reconnect is harmless.
- **`Ack`.** Send one after each version is on screen, not merely decoded. Acks are then the
  back-pressure the creator needs.

Every conflict has one answer: the player says what it has, and the creator sends a changeset from that
or a whole document.

| What happened | What the player sees | Recovery |
|---|---|---|
| The player lost its document (evicted, restarted) | — | `Hello(held = 0)` → `Document` |
| The connection dropped and came back | `Start` again, same `stream` | `Hello(held)` → `Changeset` from `held` if the creator still has it, else `Document` |
| The creator restarted | `Start` with a new `stream` | `Hello(held = 0)` → `Document` |
| A message was lost or reordered | A `seq` gap, or `from ≠ held` | `Resync(held)` → `Changeset` or `Document` |
| A changeset failed to apply | Applying throws | `Resync(held, 2)` → `Document` (the creator sends a whole document for reason 2) |
| A slow player | — | The creator coalesces: one changeset from `acked` to the newest |
| A one-way channel with a broken player | — | The next keyframe |

### Gaps and closing

A document can change while no player follows it: a server keeps a screen live for whoever opens it
next, or a player's connection drops for a minute. The creator decides, per player that comes back,
between catching it up with an edit and sending the document again.

- **What is kept.** Every version, with or without players, as the changeset from the one before:
  many small edits cost what they changed, where a few whole documents would cost the document each
  time. The oldest kept version is whole. Past `ringSize` versions or `historyBytes`, the oldest
  are dropped (the next oldest is made whole by applying its changeset). Not by time: a long quiet
  gap costs nothing, and a server that wants a time limit calls `forgetHistory()`.
- **Coming back.** A player's `Hello(held)` names one version. If it is kept, the creator makes it
  whole again and sends **one** changeset from it to the newest, derived from those two documents,
  never the changesets between chained: what changed and changed back is not sent, and a value
  edited fifty times is sent once. If the changeset would be larger than the newest document, or
  `held` is no longer kept, it sends the document instead. So the choice between buffering edits
  and sending a whole document is made when the player returns, on the bytes it would cost.
- **What the creator saw change** over the versions between is merged (`RcCapturedChanges.then`: a
  component is unchanged only if it was in every one), so the merged edit skips the same
  components a single one would. It is a hint, checked before it is sent
  (`RcChangeset.deriveChecked`): if it does not make the newest version, ids may have moved, and
  then every component is compared.
- **A slow player** is the same case without a disconnect: the creator does not queue a message
  per version, it sends one changeset from what the player acknowledged when it is ready
  (`RcStreamSender.pending`).
- **Closing.** `End` means the stream is over for good. The player keeps what it shows, but it
  names it in no later `Hello` (a `Start` of the same stream after `End` is a new stream), and
  does not reconnect. A connection that closes **without** `End` is a drop, and may be resumed. A
  creator that closes a document sends `End` to every player, and a player that connects afterwards
  gets `Start` and `End` at once. `End(0)` (done) also says the player holds the final version:
  each is sent it first, if it does not hold it, and so is a later one (a chat reply that finished:
  [RC_STREAM_CHAT.md](RC_STREAM_CHAT.md)). When the last sent version is unconfirmed, including
  on a one-way stream, the sender includes a whole final document before `End(0)`. This recovers
  an earlier dropped update. The transport must deliver the closing messages in order.
  Any other end drops every version kept. `End(3)` (gone)
  is also what a server answers for a document it no longer has.

- **The creator restarts.** A restart is a new stream unless the creator carries the old one over:
  `RcStreamSource.save()` (or `RcDocumentHost.save()`, every display's) is the stream's id and the
  versions it kept, and `RcStreamSource.restore` (or `rcDocumentHost(resume = …)`) continues it. Its players'
  connections drop without `End`; each reconnects, sees `Start` with the same `stream`, and sends
  `Hello(held)`: the restored creator sends a changeset from that version, or nothing when the
  content renders what it showed (versions are their bytes, and the same state renders the same
  bytes). The saved versions are checked as they are restored, so a damaged file is refused, not
  sent. What the content shows is the creator's own state, which it restores itself.

`RcStreamInteractionTest` drives all of this at once: two players tap the document's actions
(through the player runtime), change display, drop off and come back, while the creator edits its
own state in bursts and restarts, 240 seeded steps, once directly and once through a Ktor WebSocket
server and client. After every step each player holds the creator's newest version for its display,
showing what the app's state says; each is sent one whole document, when it first connects, and
`End` when the document closes.

In Kotlin, `CoroutineScope.rcDocumentHost(display) { content }` is a document that outlives its
players: it composes in the scope whether or not anyone is connected, `connect(upstream)` is one
player's stream of messages, and `close(reason)` ends it for every player. `rcDocumentStream` is
still the one-player form that lives as long as its collection. Without Compose, `RcStreamSource`
does the same: `update` a version, `pending()` per sender when its transport can take more, and
`close`.

### Should it be bidirectional?

**Yes, with a small upstream channel. Any transport that can carry one should.** Upstream does
three jobs, and two of them can't be done without it:

1. **Recovery.** Without `Hello` and `Resync`, recovery waits for a keyframe, and every player pays
   for keyframes it does not need.
2. **Display.** What the creator renders depends on the player's size, density, font scale and
   theme. Without `Display`, the creator has to guess.
3. **Events.** Forwarding a player's host actions lets the creator own the UI's state and render a
   new version in response. This makes a remote UI interactive, not just live.

It must also work one way, because some channels are one way. That is what `Start`'s one-way flag
and keyframes are for. Upstream stays deliberately small: it never carries document content, and
the creator never waits on it for correctness. Only back-pressure waits on acks.

## Over a WebSocket

The protocol needs an ordered, reliable channel that keeps message boundaries, and a WebSocket is
one. This is the binding: a client subscribes to one document by opening a socket for it, receives
it as a document and then edits, and sends back what the user does.

### Subscribing

```
GET /rc/{document}?width=412&height=915&density=2.625 HTTP/1.1
Upgrade: websocket
Sec-WebSocket-Protocol: rc-stream.1
```

- **One socket, one stream.** The path names the document; what it means is the server's (a screen,
  a device, a widget instance). To follow several documents, open several sockets.
- **Subprotocol.** The client offers `rc-stream.1` and the server must select it, or the client
  closes the socket. `1` is the protocol's `version`; a later incompatible version is a new name,
  so a server can offer both.
- **Display in the URL.** `width` and `height` in pixels, `density`, and optionally `fontScale`,
  `dark=1` and `locale`. The server renders the first version for them without waiting for
  `Display`, which saves a round trip.
- **Authentication is the transport's.** A cookie, an `Authorization` header or a token in the
  query, checked at the upgrade, as for any other socket. The protocol carries no credentials.

### Messages

Each protocol message is one **binary** WebSocket message, exactly the bytes of
[Messages](#messages): no length prefix and no envelope, because the WebSocket already keeps
message boundaries. Text messages are not used; either side ignores them, so a debugging tool can
send them without breaking a session.

A session runs like this:

| Step | Server (creator) | Client (player) |
|---|---|---|
| Open | `Start(stream)` | |
| | | `Hello(features, stream, held)`, then `Display` |
| First version | `Document(seq, to, document)` (or `Changeset` from `held` on a reconnect) | `Ack(seq, to)` once on screen |
| Each change | `Changeset(seq, from, to, changeset)` | `Ack` once on screen |
| A user action | a new version, if the action changed the UI | `Event` |
| Close | `End(reason)`, then a close frame | |

After the first `Document`, each version is usually a `Changeset`. The creator sends a whole
`Document` instead when the changeset would be larger than the document (a screen change), and after
a resync or a one-way keyframe ([The creator's end](#the-creators-end),
[The player's end](#the-players-end)). A player must accept a `Document` at any point in the
session.

### Events: clicks and state changes

What a user does in the player goes up as `Event` (`0x45`), in the order it happened, never
waiting for an `Ack`:

| In the document | `Event` kind | Fields |
|---|---|---|
| A click on a component with a host action | `1` `HostAction` | `id` |
| A host action with text (a submitted field) | `2` `HostActionMetadata` | `id`, `text` |
| A named host action with a value: a slider, a switch, a picker | `3` `HostNamedAction` | `name`, then a value: `0` none, `1` `f32`, `2` `i32`, `3` text, `4` a list of `f32` |

The creator applies an event to its own state, as `rcDocumentStream` hands each to `onPlayerEvent`,
and if that changes the UI, the next version reaches the player as a changeset like any other.
State the document changes for itself (an animation, a value a click sets inside the document)
stays in the player, and survives later versions ([Player](#player-applying-updates-inside-a-live-composition)).
A document that wants the creator to know of such a change says so with a named host action.

### Reconnecting and closing

- **Reconnecting.** A dropped socket is reopened with the same URL. The server sends `Start`. If
  `stream` is the one the client had, it sends `Hello(held)` and gets a changeset from what it
  holds, or a whole document if the server no longer has that version. A different `stream` means
  the server restarted, and the client starts again from `Hello(held = 0)`.
- **Close codes.** `1000` after `End(0)` (done); `1001` when either side goes away; `1008` for a
  subscription the server refuses (unknown document, not allowed); `1011` after `End(1)` (error);
  `4000` after `End(2)`, when another subscription replaced this one.
- **Back-pressure** is the protocol's, through `Ack`, not the socket's: a server that has two
  unacknowledged versions in flight stops sending and sends one changeset to the newest when an
  ack arrives, so a slow client never queues stale versions in the socket's buffer.
- **Keep-alive** is WebSocket ping and pong, which the protocol does not see.

### One-way

A client that reads only (a recording, a broadcast to many screens) opens the socket with
`?oneWay=1`. The server's `Start` has the one-way flag, sends a `Document` keyframe every
`keyframeEvery` versions, and reads nothing the client sends. A client that missed a changeset
waits for the next keyframe.

### Multiplexed sockets

A host that already has a socket of its own, as the Android simulator's session socket does,
carries the same messages inside its own framing instead of opening one per document: there, each
binary message is a `u16` meta length, a JSON meta `{"type":"rc","device":…}`, and then the
protocol message ([The simulator](#the-simulator)). The protocol is the same either way.

In Kotlin, a server bridges a socket to a stream with `rcDocumentStream(display, upstream)`: each
downstream message's `encode()` becomes a binary WebSocket message, and each binary message
received becomes upstream with `RcStreamMessage.decodeUpstream`. Nothing here is tied to a WebSocket library. A CMP client does the reverse with
`RcStreamPlayer`, and a browser with `rc-player-edit-stream-js` ([The browser](#the-browser)).

## Over gRPC and Android's binder

`:rc-player-edit-stream-grpc` carries the session as a gRPC service, `rc.stream.v1.RcStream`
([`rc_stream.proto`](../../rc-player/edit-stream-grpc/rc_stream.proto)), so any gRPC transport
carries it: HTTP/2 between machines, in-process, and on Android the binder between apps
(`grpc-binder`).

- **One call, one stream.** `Follow` is a bidirectional call per player; each message is a `Frame`
  whose only field is one protocol message, exactly the bytes a WebSocket binary message carries.
  The `rc-document` request header names the document, as a WebSocket's path does.
- **Status codes are the close codes:**
  - OK after `End`;
  - UNAVAILABLE when the creator went away without one (a drop: the player reconnects and resumes
    with `Hello(held)`);
  - NOT_FOUND for a document the server does not have;
  - INVALID_ARGUMENT for no header, or a frame that does not decode.
- **No generated code.** The methods are described by hand, and the `Frame` codec is the `.proto`'s
  wire format, so a client in another language generates its stubs from the file.
- **Kotlin.**
  - `RcStreamGrpcService { name, upstream -> hosts[name]?.connect(upstream) }` serves an
    `RcDocumentHost`.
  - `Channel.followRcStream(name, upstream)` is one call.
  - `Channel.playRcStream(name, receiver)` is a player that reconnects after a drop and acknowledges
    each version its collector takes.
- **The binder.**
  - A creator's `Service` returns `RcStreamBinderServer(service, grpcService).onBind()` from
    `onBind`.
  - A player in another app makes `context.rcStreamBinderChannel(component, policy)` and follows as
    over any channel.
  - Both ends' security policies decide who may talk to whom: only the same app by default; name
    the other app by its signature to allow it.

`RcStreamGrpcTest` follows a creator in-process and over HTTP/2, resumes after a dropped call with
no whole document, and gets NOT_FOUND for an unknown document. `RcStreamBinderTest` binds a player
to a creator `Service` under Robolectric and follows it over the binder. `RcStreamInteractionTest`
runs its 240 steps over gRPC as well: through 11 creator restarts, each player is sent one whole
document, when it first connects. `RcDocumentHostGrpcTest` serves a real `rcDocumentHost`: a player
that cancels its call frees it on the server at once, and subscribing again with the version it
holds gets one changeset; content that fails ends the call with `End(error)`, which the player
does not retry; and a creator restarted from `save()` is followed again by changeset.
`CreatorServiceTest` (`rc-player/stream-sample`) binds to the sample's `CreatorService` under
Robolectric: taps change its state, a player that unbinds and binds again is sent no whole
document, and destroying the service drops the call with UNAVAILABLE.

## Kotlin

### Modules

| Module | Holds |
|---|---|
| `rc-player-edit-stream` | Changesets (`RcChangeset`: derivation, `RcSlotTable`: applying them, `RcIdRemap`), the wire index (`RcWireIndex`), `RcStreamMessage` and its codec, `RcStreamSource` and `RcStreamSender` (the creator's end: the ring, the changeset cache, one sender per player) and `RcStreamReceiver` (the player's end). Common Kotlin, no Compose and no coroutines: plain state machines returning the messages to send, so they port line for line. |
| `rc-player-edit-stream-js` | The receiver as a browser Wasm module, for a page that plays with the TypeScript player. |
| `rc-player-compose` | `RcLiveDocument` (a version held as a slot table, each changeset applied in place) and `RcStreamPlayer`, with the in-place updates below. |
| `rc-creation-bridge` | `rcDocumentStream` and `rcDocumentHost`: the creation API. |

### Creation: a stream of messages

```kotlin
@ExperimentalRcCreationApi
public fun rcDocumentStream(
  display: RemoteCreationDisplayInfo,
  upstream: Flow<RcStreamMessage.Upstream> = emptyFlow(),
  options: RcStreamOptions = RcStreamOptions(),
  content: @Composable @RemoteComposable () -> Unit,
): Flow<RcStreamMessage.Downstream>
```

- **Cold.** Collecting it starts a `RemoteDocumentSession` on its own recomposer and
  single-threaded dispatcher, following `RcEmbeddedPlayer`'s run rules (RC_CREATION_BRIDGE.md). It
  emits `Start` and the first `Document`. After that, each applied change renders a version, and
  the sender turns it into a `Changeset` or `Document`. Capturing the changeset
  from the recomposition instead of deriving it is next (RC_CHANGESETS.md).
- **Upstream is a parameter.** `Hello` and `Resync` go to the sender. A `Display` change re-renders
  for the new display. `Event`s reach the content through `LocalRcStreamEvents`, a `Flow` the
  content collects, or `onPlayerEvent` in `RcStreamOptions`. Upstream is how a click in the player
  changes state in the creator's composition.
- **Conflated.** Versions are rendered on demand. While the sender is blocked on back-pressure,
  changes only mark the session dirty, and the next render covers all of them.
- **Actions run the creator's lambdas.** In a stream, `LocalRcHostBridge` keeps each
  `action(name) { … }` handler, and a player's `Event` naming that action calls it on the
  composition's thread; the state it changes renders a new version like any other change. Events no
  handler claims go to `onPlayerEvent`.
- **One player per collection.** A server with many players shares one `RcStreamSource` (the session, the ring and the changeset cache) and opens one `RcStreamSender` per player:
  `rcDocumentHost(display) { content }.connect(upstream): Flow<Downstream>`, which also keeps the
  document live with no player connected ([Gaps and closing](#gaps-and-closing)).
  `rcDocumentStream` is a single player's.

A creator without Compose (the simulator's transcoder, a server writing with `RemoteComposeWriter`)
uses `RcStreamSource` directly: it publishes each document it writes, and each sender says what to
send its player.

### Documents over a reactive source

A server whose documents show a database's live queries keeps the rows as snapshot state, which its
content reads, and one `RcDocumentHost` per document. `rc-creation/live-sample` is such a server
over SpacetimeDB, on the JVM or native Linux, with a plain request and a WebSocket for each document.
Its `LiveRows` and `LiveDocuments` (a document opened when first asked for, stopped a while after
nobody follows it) are the sample's own, to copy from: they are not proven as an API yet.

### Keyed component ids

A producer has to structure its documents so that a change stays local. Two things matter:

- **Data ids.** The changeset's remap handles a renumbering. A keyed creator also takes a
  component's data ids from its composition key (`dataIdScope`), so they do not move at all.
- **Component ids.** The creation fork numbers components from a counter. So without help,
  removing a list's third item gives every later component a new id. Every one of their operations
  is then rewritten, and no player can tell which component is which.

`rcDocumentStream` turns on `LocalKeyedComponentIds` (a local patch in the fork, off by default).
With it, a component's id comes from its composition key (`currentCompositeKeyHashCode`), hashed
into its own range between the counter's ids and explicit ones. Siblings that share a key, such as
a loop without `key`, take the next free ids in order.

So a list keyed by item, `key(item.id)`, gives each item the same id in every version: its
composition key. Removing the third of five is a `REMOVE` of its group, with every other component
kept. In `RcDocumentStreamTest` it writes no literal bytes, against rewrites for positional ids. A
player can also key its own per-component state on the id.

No new document operations are needed. The ids are ordinary component ids, so every player reads
the document as before.

### Effects, flows and owners

The content is ordinary Compose on the host's own recomposer, thread and frame clock, and
`RcDocumentHostEffectsTest` and `RcDocumentHostActionsTest` check it behaves as in an app (every
version after a player's first an edit-stream changeset):

- **Effects.** A `LaunchedEffect` starts once and keeps running while players come and go: a
  player back after missing four versions gets one changeset. A keyed one restarts when its key
  changes; closing the document cancels every effect and disposes every `DisposableEffect`.
  `withFrameNanos` runs on the host's clock, with no UI frame.
- **Content that throws** ends every player's stream with `End(error)`, whether it threw while
  composing or in an effect, and leaves the scope the host was started in running. An effect's
  error used to cancel the host instead, so players saw the creator go away and reconnected to a
  document that was gone.
- **Action lambdas.** A tap runs the handler the content declares now: one that captures a
  recomposed value sees the newest. Where two call sites declare one name, the newest runs, and the
  other again once it leaves. A tap on an action the content no longer declares (it raced the
  removal) goes to `onPlayerEvent`. Each display's composition has its own handlers, so a player's
  tap runs in the composition it is on. A handler may launch work in a `rememberCoroutineScope`,
  which ends with the call site. Handlers keep working for a player that resumes, and after a
  restart from `save()`. A handler that throws fails the content as an effect does.
- **Flows.** `collectAsState` follows its flow with or without a player connected.
  `collectAsStateWithLifecycle` needs a `LocalLifecycleOwner`, which the host does not provide
  (without one the content fails as above): provide the creator's own, a `Service`'s say. Stopped,
  it stops collecting and the document keeps the value it showed; resumed, a connected player gets
  one changeset. It observes the lifecycle on `Dispatchers.Main`, which Android has and a JVM
  server must install.
- **A `ViewModel` owner.** `viewModelScope.rcDocumentHost { … }` outlives the activity: a player
  recreated after a configuration change that kept its `RcStreamReceiver` in the `ViewModel` gets
  one changeset, the content is not composed again, and clearing the `ViewModel` stops the
  document, its players' streams completing without `End` as for a creator that went away.
  `RcStreamPlayer` takes the receiver as `receiver`: one kept in the `ViewModel` is drawn from at
  once by the player recreated with the activity, which resumes from it (`rc-player/stream-sample`
  keeps its binder channel and receiver in a `ViewModel` so). Left to its default, the receiver
  lives with the call, and a recreated player is sent the whole document again.

### Player: applying updates inside a live composition

```kotlin
@Composable
@ExperimentalRcPlayerApi
public fun RcStreamPlayer(
  downstream: Flow<RcStreamMessage.Downstream>,
  onUpstream: (RcStreamMessage.Upstream) -> Unit,
  modifier: Modifier = Modifier,
  /* the RcComposePlayer parameters */
)
```

It sends `Hello` and `Display` (from its constraints and density), replays off the main thread,
commits each version atomically, acks it once it is drawn, and forwards `onEvent`'s host actions as
`Event`s.

**What the CMP player does today.** `RcComposePlayer.kt` keys almost everything on the document:
about 30 `remember(document)` / `remember(state)` calls, and children keyed by
`child.componentId`, which is an RC id. Each version builds a new `RcPlayerState` and recomposes
the whole player. Ids move whenever something earlier in the document changes, so a renumbered
child also gets a new key, and Compose recreates it. Runtime state (scroll, animation, typed text)
is lost on every version.

**What it does instead**, in four steps, each landing with a test that counts recompositions:

1. **One state per stream, rebased per version.** `RcPlayerState` lives as long as the stream.
   `state.rebase(next, remap, changed)` does three things:
   - re-keys runtime values through the changeset's id remap;
   - writes initial values only for the operations the version changed;
   - keeps everything else.

   The other `remember(document)` holders (sound dispatcher, value versions, frame clock) move to
   the stream's lifetime. The commit is one `Snapshot.withMutableSnapshot { … }` covering the new
   prepared document, the rebase and the value writes. A frame therefore sees the old version or
   the new one, never a mix. This step alone stops runtime state being lost.

   **Landed, first half.** The state is still built per version, but it takes over what the
   previous one's actions changed: `RcPlayerState.carryFrom(previous, remap::map)`. A value an
   action set (`ValueIntegerChange`, `ValueFloatChange`, `ValueStringChange` and their expression
   forms) carries to its remapped id while its declaration is unchanged: the same constant, or
   still an expression. A version that changed the declaration means the new value. Only document
   ids carry, the range a remap renumbers (42 up to the NaN-boxed operators at `0x300000`,
   less the system variables); a system variable or operator word is never the document's to keep.
   The receiver says how each version continues the last (`Update.remap`): the changeset's remap,
   identity for a resent document, and null for a stream's first version or one after `forget()`,
   which start afresh. `RcLiveDocument.replace` starts afresh too.

   **Landed, second half, without one state.** Rather than one state that lives for the stream,
   each version's state takes over the rest of what moves at runtime:
   - the clock (load time, frame time, last animation time), so `ANIMATION_TIME` and its kin run on through a new version instead of restarting at 0;
   - an animated float expression's tween or spring, when the expression is the previous one with
     its id remapped: it continues from where it was, not from its initial value;
   - a touch expression's position, when the expression is unchanged.

   The Compose-side clock holders are keyed on `RcPreparedDocument.lineage`, which a version that
   continues the last inherits, so the frame loop is not restarted either. Not checked yet:
   scroll positions and typed text, which live in the Compose holders below the root; with the
   stable keys of step 2 their nodes survive, but no test covers them.
2. **Keys that survive renumbering.** Each component gets a stable key:
   - a component id copied through the remap keeps the previous version's key;
   - a new id gets a new key.

   `key(child.componentId)` becomes `key(child.stableKey)`. An inserted row then moves the rows
   below it instead of recreating them.

   **Landed.** `RcPreparedDocument.inheritKeys(previous, remap)` takes the previous version's key
   for each component the remap moved here. A new component keeps its id as its key unless a moved
   one already holds that key, and then takes a fresh one above 2³² from the stream's lineage. Rows,
   columns, boxes, flows, state layouts and fit boxes compose each child under
   `key(stableKey(componentId))` (`LocalRcStableKeys`); before, rows and columns were positional.
3. **Values apart from structure.** A version whose changes are all rewrites of data operations
   (a text, a float, a colour) does not rebuild the layout tree. It writes the new values into the
   per-id snapshot state (`RcValueVersions` already holds some), so only the readers are
   invalidated. A value read only in drawing redraws, with no recomposition or layout.

   **Landed.** A version qualifies when it has the same operation count, the identity remap, and
   every operation that differs is a value declaration (float, integer, colour, text, boolean,
   long) with the same id and kind, in the document range, not a system variable and not a named
   variable (a host may have set those). `RcLiveDocument` then keeps the prepared document it shows
   and adds the declarations to `values`. The player hands the changed ones to
   `RcPlayerState.redeclare` in composition, before the frame publishes its value versions, so only
   their readers are invalidated (a canvas document redraws). A value an action had overridden takes
   the new declaration. Measured: a version that changes one text of five recomposes no layout
   node, where a reload composes all eight.

   The creator has to write values as declarations for this to apply. A text is one already. A
   colour or number is written as a literal into the operation that reads it (a `background`'s
   colour, a `width`'s value), so a change of it is a change of structure. `DeclaredRemoteColor`,
   `DeclaredRemoteFloat` and `DeclaredRemoteInt` (the creation fork) declare it under an id of its
   own instead, read by reference. Measured end to end, `rcDocumentStream` into `RcStreamPlayer`
   (`RcStreamRecompositionTest`): a state change of a swatch's colour and width above five labels
   recomposes no layout node when they are declared. Written as literals, they recomposed nine
   before step 4, and recompose three with it: the swatch and what encloses it, never a label.
4. **Shared subtrees.** The tree for the next version reuses a node instance from the previous one
   when every operation under it was reused and none of its ids moved. Nodes are `@Immutable`, so
   Compose skips them. Only the path to a change recomposes, and a parent only when its own list
   of children changed.

   **Landed.** Two parts:

   - **One state across versions.** A version with the identity remap that changed only layout
     and plain value declarations (constants, colours, texts added, changed or removed) gets the
     state base of the version before it: `RcPlayerStateSeed.continuesInPlace` holds when the
     header, the system ids claimed and every operation the state indexes (expressions, touch
     expressions, component values, images, paths, lists, named variables, sound, particles,
     computed texts, themes) are unchanged, and the plain values differ only at the document's own
     ids. The player keeps its `RcPlayerState`, and what it built over it (images, offscreen
     targets, visibility functions), across a run of versions with one base, and takes each in
     place with `RcPlayerState.absorb`, which applies the value differences as `redeclare` does
     and forgets values no longer declared. What a component reads of the version through a
     composition local (its stable key, whether it is plain) goes through one `RcVersionView`, so
     a new version does not provide new values.
   - **Reused nodes.** `RcPreparedDocument` builds the next tree from the previous one
     (`rcReuseLayout`): bottom up, each node rebuilt with its reused children, then replaced by the
     previous version's node of the same component id when the two are equal. Comparing a parent
     then compares its children by identity, so the walk costs one comparison per node.

   Measured end to end (`RcStreamRecompositionTest.aStructuralChangeRecomposesOnlyWhatItChanged`,
   eight keyed rows): inserting a row recomposes 4 layout nodes and widening one recomposes 3, the
   row and what encloses it, never another row; both were 20 before. Reuse compares nodes, so it
   does not need the changeset's list of changed groups: the numbers were the same with the byte
   edits this replaced.

The tests are:

- **Recomposition:** a clock tick recomposes only its text node; an inserted row composes only that
  row, and the rows after it move without recomposing.
- **Pixels:** a live player draws the same pixels as a fresh player given the same version.
- **Runtime state:** scroll, a running animation and typed text survive a version that does not
  touch them.

Pure canvas documents (the simulator's) are one draw lambda, so steps 1–4 mostly help layout
documents. For canvas, the later step is a `graphicsLayer` per top-level group, so unchanged groups
replay their recorded drawing. Rasterising dominates a canvas frame (about 70% by stack sampling), so
the gain is limited.

## The browser

The TypeScript player has no Kotlin, so the browser receives with the same Kotlin built to Wasm:
`rc-player-edit-stream-js` (`rcEdits.mjs`, about 240 KB) exports `rcStreamReceive(stream, frame)`,
which applies each downstream frame and returns the version it made for the TypeScript player to
load, `rcStreamShown(stream)` once it is drawn (queuing the `Ack`), and `rcStreamUpstream(stream)`
for each frame to send back (`Hello`, `Resync`, `Ack`). It keeps each version as a slot table and
does not decode it (the TypeScript player does). `scripts/rc-edit-stream/replay.test.mjs` receives
every scenario's stream with it in Node and checks each document byte for byte.

Next: a stream player beside the TypeScript player that wires a WebSocket (or any message channel)
to the module and the player, so a page plays a stream as the CMP `RcStreamPlayer` does.

## Swift

The Swift side has no wire index, slot table or id table today.

- **What exists.** The native core finds each operation's byte span through its validating decode
  (`NativeSwiftDocumentSession.operationSpans`, `@_spi(Conformance)`).
- **What does not.** Nothing knows which fields are ids. Kotlin finds them through hand-written
  reader hooks (`RcWireScan.kt`).
- **What the schema offers.** `operations.json` marks most id fields (`idDef`/`idRef` with an
  `idKind`, `float_or_id`, `int_id`). It does not mark ids packed beside other bits, such as a
  path's winding bits or a paint word.

So Swift comes in two phases, and `features` lets each phase interoperate. Swift creation waits.

**Phase 1: changesets without remapping.**

- A new `RcStream` target, pure Swift, built and tested on Linux like `RcNativePlayerCore`. It
  holds:
  - the message codec;
  - the content hash (`hash64`, and its 32-bit fold);
  - a wire index of spans, from the native core's decoder (made a supported entry point rather
    than SPI), with each operation's opcode for the group tree;
  - the slot table and its cursor operations (`SKIP`, `DOWN`, `UP`, `REMOVE`, `MOVE`, `INSERT`,
    `UPDATE`, `PATCH`), applied to the version held;
  - the receiver.
- The player sends `features = 0`, so the creator sends changesets with the identity remap. Keys
  only report which groups changed, which the Swift receiver can leave out at first.
- **Native player.** `RemoteComposeNativePlayerView.apply(_ message:)` and a SwiftUI
  `RemoteComposeStreamPlayer`. A new version first reopens the session with the next bytes,
  carrying named values (today a new document drops them). Then it gets the CMP player's in-place
  steps: one session per stream, values apart from structure, reused nodes.
- **Kotlin-backed player.** The XCFramework player (`RcComposePlayer` through
  `RcComposePlayerSwiftUI`) gets the Kotlin receiver and `REMAP` for free.

**Phase 2: the id table.**

- A new rc-codegen Swift output generates per-opcode id-field locations from the schema. Packed ids
  are added by hand where the schema has no annotation.
- Kotlin writes fixtures from the corpus: for each document, every operation's span and id fields,
  from `RcDocumentCodec.scan`. The Swift table must reproduce them exactly. Only then does the
  Swift player send `REMAP`.
- A table that disagrees with Kotlin would make a remapped changeset produce the wrong bytes. That
  fails the `to` check and costs a resync, so a wrong table is slow but never wrong on screen.

## Conformance

`rc-player-edit:jvmTest` writes fixtures to a shared directory (`RcEditStreamBrowserFixturesTest`):

- each scenario as a one-way stream: every downstream frame, and the document each frame that
  makes a version must make;
- next: session transcripts, downstream and upstream messages for each row of the conflict table,
  with each version the player must end up holding;
- next: per document of the corpus, spans and id fields (Swift phase 2).

The Kotlin, Wasm and Swift implementations each receive all of them. The Swift copy will be
committed under `Tests/RcNativePlayerTestDocuments/stream/`, so the Linux Swift job needs no
Gradle, and a Kotlin test will fail when it is stale, as `:rc-codegen:checkSwiftSources` does for
generated code.

## The simulator

The Android simulator was the first creator and is the first user. Its frames are canvas documents
written by `DisplayListRc` from each device frame's display list. How they stream, and how the
simulator gives them the keys a changeset needs (its view tree), is in
[RC_CHANGESETS.md](RC_CHANGESETS.md#the-simulators-display-lists). In short:

- **Service.** One `RcStreamSource` per device screen and one `RcStreamSender` per viewer socket.
  Messages travel as the session socket's binary frames (`u16` meta length, JSON meta
  `{"type":"rc","device":…}`, then the message). The socket's existing `frameAck` becomes `Ack`.
- **Page.** It receives with `rc-player-edit-stream-js` and loads each version into the TypeScript
  player.
- **Keys.** The recorder brackets each view's draws, and the transcoder writes each view as a group
  keyed by the view, so a changeset matches views as Compose matches composables. Later the
  simulator captures changesets from what Android redrew, instead of diffing.
- **Fallback.** A page without the socket keeps fetching `GET …/displayList.rc`.
- **Captures.** `displayList.rc?whole=true` stays a single, self-contained document.

## Order of work

1. **Done.** This document; the simulator's copy is removed.
2. **Done.** Kotlin, in `rc-player-edit-stream`: `contentHash64`, the message codec, sender,
   source and receiver.
3. **Done.** The CMP player: `RcStreamPlayer` on `RcLiveDocument`, then the four in-place steps,
   each with its recomposition test.
4. **Done.** CMP creation: `rcDocumentStream` and `RcStreamSource` in `rc-creation-bridge`.
5. **Done.** Changesets as the one encoding, replacing the byte edits; the browser's Wasm module
   is the receiver.
6. Changesets captured from the recomposition in the creation fork.
7. The browser: a stream player beside the TypeScript player; the simulator switches to the
   stream, with keyed view groups.
8. Swift phase 1: the `RcStream` target and the native player's stream view.
9. Swift phase 2: the generated id table and `REMAP`.

## Risks

- **A 64-bit hash.** An accidental collision is not a practical concern. A malicious creator can
  send any document anyway, so collisions add nothing for an attacker.
- **The creator's ring.** It costs a few documents of memory per stream, not per player. Players
  whose version fell out of the ring get a whole document.
- **Rebasing state is the hard part of the CMP work.** Every holder keyed on the document has to
  take a position: carried, re-keyed or reset. The recomposition and runtime-state tests are what
  keep that honest.
- **Swift phase 1 without remapping** sends more bytes after an insertion, about the size of the
  renumbered operations' rewrites. A keyed creator's ids do not move, so its documents cost the
  same; a positional one pays, still far less than a whole document, and exactly.
- **Unkeyed documents match by position.** That is Compose's rule, and it is correct, but a canvas
  with nothing keyed pays for every move. Keys are the creator's to give (RC_CHANGESETS.md).
