# Edit streams: a document as edits from the one before it

**Status:** implemented in `rc-player-edit-stream` (encoding and replay), `rc-player-edit`
(derivation) and `rc-player-compose` (`RcLiveDocument`). The `.rc` format is unchanged: every
version a stream makes is an ordinary document, byte for byte the one the sender wrote.

## Why

A host that redraws a screen as Remote Compose sends a whole document for every frame. The Android
simulator does exactly this: each frame of a phone or watch screen is a 0.5–8 KiB document of plain
canvas operations (matrix, clip, paint, rect, path, text run, bitmap by URL), written by AndroidX's
`RemoteComposeWriter`, and from one frame to the next little changes: a clock's text, a switch, a
scroll step, a row. The player then decodes and prepares the whole document again, and throws away
what it had built for the last one.

An earlier design on the simulator side (`SIMULATOR_RC_STREAMING.md`, option C) rejected diffing
successive documents by operation, for one reason: RC allocates ids in write order, so one value
declared early renumbers every id after it and "the diff blows up". It proposed changing what the
writer emits (groups with stable ids) instead. This design keeps the format and the writer as they
are, and solves the renumbering in the diff.

## Layout

| Module | What | Depends on |
| --- | --- | --- |
| `rc-player-protocol` | `RcDocumentCodec.scan`: decodes a run of top-level operations and reports each one's byte span and the position and kind of every id field inside it (`RcWireScanSink`, `RcWireIdField`). | — |
| `rc-player-edit-stream` (new) | `RcWireIndex` (a document's bytes with its operations' spans, id fields, shapes and lazily decoded operations), the edit list's encoding (`RcEdits`, `RcEditListWriter`, `RcIdRemap`) and its replay (`RcWireIndex.applyEdits`). Common Kotlin, no Compose, ~35 KB. | protocol |
| `rc-player-edit` | Derivation: `RcWireIndex.editsTo(next)`, `rcEdits(previous, next)`, and `RcEditEncoder`, a sender's end that keeps the last document's index. | edit-stream |
| `rc-player-compose` | `RcLiveDocument` and `RcComposePlayer(RcLiveDocument)`. | edit-stream |

Replay is its own module because the players need it and must not pull in `rc-player-edit` (which
depends on the runtime and carries the decompilers). Derivation is server-side work and sits with
the other document rewrites.

### Finding ids without decoding twice

Everything rests on one hook. The protocol's reader already routes every id it reads through
`readId`, `readDeclaredId`, `readFloatWord` (NaN-boxed), `readRemappedLong` and `resolveId` (ids
packed beside other bits: a path's winding, a paint word, a colour expression's alpha, a
bitmap-font draw's spacing flag), because macro expansion has to move them. `scan` asks the same
calls to report where the word is and how the id sits in it (`FULL`, `LOW22`, `LOW24`, `HIGH16`,
`LOW31`, `LOW16`). One decode then yields, per operation, its span and its id fields as an offset
into the operation and a kind: an `RcWireIndex`. Nothing about the codecs is duplicated, and a codec
that reads an id the way macro expansion needs is automatically correct here.

From that index:

- **An operation's shape** is a 64-bit hash of its bytes with the document ids in its id fields
  zeroed. Two operations that differ only in which ids they name have the same shape. A renumbering
  never changes a shape, so a replayed index carries the previous one's shapes.
- **Moving ids is a byte patch.** Rewriting the id bits at the recorded offsets turns the
  operation's bytes into exactly what the writer would have written with the new ids, without a
  decode or an encode.

## Deriving the edits

`editsTo(next)` (sender, JVM):

1. Identical bytes: a one-instruction `COPY`.
2. **Align by shape.** Trim the common prefix and suffix, then run Myers' diff on the shapes in
   between (O((N+M)D), given up past 2,000 edits).
3. **Infer the id remap.** Each aligned pair names ids field by field; each document id the previous
   operation names maps to the id the next one names in the same field. Sorted, the mapping is a
   step function: one step `(start, delta)` wherever the delta changes. An inserted row is one step
   (`≥ 61: +5`); a removed one is one step back.
4. **Emit**, walking the alignment. An aligned pair whose previous bytes, ids moved, equal the next
   bytes is `COPY_REMAPPED`; equal without moving is `COPY`; otherwise a `PATCH` (the previous
   operation's common prefix and suffix kept, the middle sent) when smaller than the operation, else
   `SKIP` + `INSERT`. In an unaligned gap, each new operation is patched from a gone operation of the
   same opcode (looking up to 16 ahead) when that is smaller, else inserted. Runs of one kind merge.
5. If the result is larger than the next document, send the document instead: `WHOLE`, one byte
   more.

Every decision compares bytes, so a bad alignment or a wrong remap step costs bytes, never
correctness.

## The encoding

```
edits       := 0x00 document-bytes                       WHOLE
             | 0x01 varint(previous operation count)     EDITS
                    u32(next contentHash) varint(next length)
                    varint(steps) { varint(start - previous start) zigzag(delta) }
                    { instruction }
instruction := varint(n << 3 | op) operands
  0 COPY n            the previous document's next n operations, as they are
  1 COPY_REMAPPED n   the same, every id field moved by the steps
  2 SKIP n            drop the previous document's next n operations
  3 INSERT n          n literal bytes (whole operations)
  4 PATCH flags       one previous operation (ids moved first if flags & 1): keep varint(prefix)
                      bytes of its start and varint(suffix) of its end, with varint(length) bytes
                      between them
```

Only document ids move (`42 ≤ id < 0x300000`); system variables, path verbs and expression
operators never do. The content hash is a 64-bit FNV-1a step over big-endian words with a Murmur
finalizer, folded to 32 bits: it names the document the edits make, so edits replayed onto the
wrong previous document fail rather than produce a different one.

## Replay

`RcWireIndex.applyEdits(edits)` allocates the next document (its length is in the header) and
walks the instructions: a copy is one `copyInto` of the run's bytes plus a bulk copy of the run's
spans, id fields, shapes and decoded operations; a remapped copy then rewrites the id words that
move and forgets the decoded form of just those operations; an insert or a patch scans only the
bytes it wrote. The result is the next document's bytes, **byte-identical** to what the sender
wrote (checked against the content hash), and its index, ready for the next edits. Nothing that was
copied unchanged is decoded again, and `RcWireIndex.operation(i)` hands back the previous index's
instance for it, so a consumer can tell by identity what changed.

### In the browser

The TypeScript player has no replay of its own: porting it means porting the wire scanner the replay
stands on. Instead `rc-player/edit-stream-js` builds this replay to a Wasm module (`rcEdits.mjs` and
`rcEdits.wasm`, about 210 KB after Binaryen), published as the zip `rc-player-edit-stream-js-dist`.
A page keeps one stream per document it shows:

```js
import { rcEditsApply, rcEditsLastError, rcEditsClose } from "./rcEdits.mjs";
const next = rcEditsApply("screen", new Uint8Array(packet)); // whole or edits; null on failure
if (next) player.load(next); else requestWholeDocument(rcEditsLastError());
```

The stream keeps the index between calls, so each replay costs what it does on the JVM plus one copy
of the edit list in and the document out (Kotlin/Wasm's arrays are not in linear memory, so the
copies go a byte at a time). A failed replay drops the stream: only a whole document can follow it.
`scripts/rc-edit-stream/replay.test.mjs` replays every scenario `RcEditStreamTest` uses and checks
each document byte for byte; under Node 22 a frame takes 60-240 µs, warm-up included.

## The CMP player

How a document reached the screen before: `RcComposePlayer(bytes)` → `RcPreparedDocument`
(decode, link, layout tree, state seed, inline images and fonts decoded, a dozen scans), and
`RcComposePlayerResolved` keys its `RcPlayerState` and most of its `remember`s on the document. A
new document, even one byte different, threw all of it away; URL images were carried to the next
document by id, so a renumbering could draw one bitmap's pixels for another until reloads finished,
and every URL whose id moved was loaded again.

`RcLiveDocument(bytes)` keeps the current `RcWireIndex` and `RcPreparedDocument`;
`applyEdits(edits)` replays onto the index and prepares the next version with the previous one in
hand:

- **Operations**: every unchanged operation is the same decoded instance; only inserted, patched and
  re-numbered operations are decoded.
- **Inline images and fonts** are taken over wherever the bytes are the same, whatever id they now
  have (`RcPreparedDocument(document, previous)`), so a PNG or a font is decoded once per stream.
- **URL images** are carried by URL across any document swap, not only live ones: a bitmap whose
  URL the last document had loaded is drawn at once and not loaded again; a changed URL still keeps
  the old picture under its id until its own load lands, as before.
- **Layout-only analyses** (`changesLayoutOnItsOwn`, `settlesFirstLayout`, the scroll variables) are
  skipped for a canvas document, which has no layout tree to use them, and the linker no longer
  re-encodes every operation to reserve ids unless the document actually expands a macro or a loop.
  Both help every canvas document, streamed or not.

What it does not keep: `RcPlayerState` and the per-document `remember`s are still rebuilt for each
version, from the prepared seed. For the simulator's canvas documents the state holds only the
document's own values, and rebuilding it is about 30 µs. Composition still invalidates the whole
player, and a canvas document is one draw lambda, so the whole screen is redrawn: the frame's cost
is dominated by Skia rasterising the layer (`RenderNode.drawInto`, about 70% of a 540×1200 frame in
the sampling below), which no partial update in the player can avoid.

## Measurements

JVM 21, this sandbox, median of repeated runs after warm-up; 40-frame sequences of a 1080×2400
settings screen written by `RemoteComposeWriter` alpha24 the way the simulator's transcoder writes
frames (`RcEditStreamScreens`). `:rc-player-edit:jvmTest --tests '*RcEditStreamTest.measure'` and
`:rc-player-compose:jvmTest --tests '*RcLiveDocumentTest.measure'` print these tables.

| scenario | doc bytes (avg) | doc deflated | edit bytes (avg) | edits deflated | derive µs | replay µs | full decode µs |
|---|---:|---:|---:|---:|---:|---:|---:|
| clock | 6493 | 1381 | 18.1 | 18.1 | 74.9 | 6.2 | 41.5 |
| toggle | 6477 | 1380 | 38.0 | 37.3 | 75.6 | 7.0 | 39.5 |
| scroll | 6600 | 1386 | 192.9 | 111.7 | 88.3 | 11.7 | 39.5 |
| insert-row | 6435 | 1309 | 298.8 | 132.4 | 70.6 | 12.9 | 25.0 |
| typing | 6513 | 1398 | 59.2 | 56.8 | 41.8 | 5.2 | 21.2 |
| mixed | 6654 | 1408 | 100.7 | 70.1 | 44.1 | 5.8 | 40.7 |
| unrelated | 4405 | 974 | 4365.5 | 1036.0 | 284.1 | 18.8 | 13.5 |

Derive is the sender's whole per-frame cost: scanning the next document (one decode) plus aligning
and emitting against the previous index it kept. Replay is the receiver's: a copy of the document's
bytes, the remapped id words, a scan of the inserted and patched bytes, and the content-hash check.
"full decode" is `RcDocumentCodec.decode` of the same document, for scale.

- **corpus**: the 702 adjacent pairs of `scripts/rc-catalog-corpus` (variants of one component
  next to each other, mostly layout documents) plus the two `cadence-headphone` fixtures: every pair
  replays exactly, edits total 287,393 bytes for 1,773,947 (16%) bytes of next documents.
- **unrelated** alternates two different screens: the edits fall back to the whole document, one
  byte more.

CMP player, per frame:

| scenario | reload: decode+prepare µs | live: replay+prepare µs | ops reused | reload frame µs | live frame µs |
|---|---:|---:|---:|---:|---:|
| clock | 36 | 22 | 99% | 2581 | 3502 |
| toggle | 69 | 36 | 98% | 3585 | 2540 |
| scroll | 41 | 50 | 86% | 3652 | 3365 |
| insert-row | 66 | 46 | 89% | 2956 | 3890 |
| typing | 55 | 34 | 98% | 3307 | 2986 |
| mixed | 50 | 27 | 95% | 3223 | 3506 |
| unrelated | 47 | 55 | 18% | 11890 | 10067 |

"decode+prepare" is a reload's work before composition (`RcPreparedDocument(decode(bytes))`);
"replay+prepare" is `RcLiveDocument.applyEdits`'s. Before this change a reload's prepare was about
130 µs on these documents, more than half of it the linker re-encoding every operation to reserve
ids and the layout analyses a canvas document never reads; both are now skipped, for reloads and
live updates alike. "ops reused" is the share of each version's operations that are the previous
version's decoded instances. A frame (composition, draw and Skia rasterisation of a 540×1200 scene)
takes 2.5–4 ms either way and the difference between the two columns is within this sandbox's
run-to-run noise: rasterising the layer dominates, about 70% of a frame by stack sampling, with
text paragraph layout most of the rest.

## Limits

- The alignment is by operation. A change inside a container's body is a change to that operation
  only (containers are separate open and close operations), but a moved block of operations is sent
  again rather than referenced from its old place; deflating the edits recovers most of that.
- Ids inside nested blobs (macro bodies, `ReferencedOperations`) are not tracked; a renumbering
  there shows as a patch.
- The remap is one step function per frame; a frame whose ids move in many independent directions
  pays a few bytes a step.
- Replay must start from the exact previous bytes. A receiver that missed an edit list must be sent
  a whole document (`RcEditEncoder.reset()`); framing, sequence numbers and resync belong to the
  transport.
- The player still rebuilds `RcPlayerState` and redraws the whole canvas per version (above).
