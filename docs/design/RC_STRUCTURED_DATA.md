# Structured data operations

An experiment: operations that read JSON, protobuf or XML inside a document. A document names paths
into data it treats as opaque. The host replaces the data, and every value read from it changes. The
document can also write back into the data, repeat a layout for each element of a list, and hand the
host a part of the data.

Nothing here is published, and nothing is on by default. The code is in `rc-structured-data/`, and
`rc-structured-data/sample` plays one card over all three formats.

| A new order from the host | The host adds, renames and keeps items | Three taps in the document |
| --- | --- | --- |
| ![Two items](../../renders/structured-data/json-1-order.png) | ![Three items](../../renders/structured-data/json-2-update.png) | ![Quantity 4, and bread packed](../../renders/structured-data/json-3-write-back.png) |

## What an author writes

```kotlin
val order = dataSource<Order>("order", RcJson, MoshiNames)

RemoteText(order[Order::customer][Customer::name].value)

RemoteForEach(order[Order::items], key = Item::sku) { item, _ ->
  val quantity = item[Item::quantity]
  RemoteText(
    quantity.value.toRemoteString(),
    RemoteModifier.clickable(valueChangeAction(quantity, quantity.value + 1.ri)),
  )
  RemoteText(
    item[Item::title].value,
    RemoteModifier.clickable(hostAction("open", item)),
  )
}
```

`Order` is the app's own Moshi class. No `Order` exists while this is recorded: `order[…]` is a path
that knows its type, and `.value` is an ordinary `RemoteString`, `RemoteInt`, `RemoteFloat` or
`RemoteBoolean` that every existing API and expression takes.

A loop's content is recorded once, so a state it makes with `remember` is one all the rows share, such
as which is selected. `rememberItemState(item) { MutableRemoteBoolean(false) }` makes one for each row.

`RcDataNames` says where a serializer keeps a property. The sample has one for Moshi's `@Json`, one
for kotlinx.serialization's `@ProtoNumber` and `@ProtoType`, and one for XML. The card itself is the
same function for all three. `order.at<String>(".customer.name")` is the untyped form.

## What a host writes

```kotlin
val card = RcDataDocument(bytes, mapOf("order" to json))

RcDataPlayer(card) { event ->
  when (event) {
    is RcDataEvent.Write -> save(event.data.encode())           // the whole order, changed
    is RcDataEvent.Action -> open(itemAdapter.fromJson(event.data!!.encode())) // one item
  }
}

card.update("order", newJson)
```

## The operations

They are an extension of vendor `0x5243` in AndroidX's OEM format (`RcExtendedOpcode`): the byte
`0xFF`, a 32-bit opcode, then the payload. The vendor id is provisional. The schema is
[`structured-data.json`](../../rc-structured-data/core/structured-data.json), in the form AndroidX's
`remote-generator` takes.

| Id | Operation | What it does |
| --- | --- | --- |
| 1 | `DataSource(id, name, format, initial)` | Declares a value the host supplies whole. |
| 2 | `DataRef(id, parent, steps)` | Names a part of a source, of another part, or of a loop's item. |
| 3 | `DataValue(id, ref, type, fallback)` | Reads a part into an ordinary text, float or integer. |
| 4 | `DataForEach(item, index, list, key)` | Repeats the operations up to its end for each element. |
| 5 | `DataForEachEnd` | Ends it. |
| 6 | `DataWrite(ref, type, value)` | In a handler: writes a value into a part. |
| 7 | `DataHostAction(name, ref)` | In a handler: hands a part to the host. |

A document that uses them sets AndroidX's `PROFILE_OEM` bit in its header.

### Paths

A step is a field name, a protobuf field number, an attribute, a position, or a key (the element
whose `id` is 42). The wire has compiled steps, not text, so a player needs no parser and a bad path
fails when it is recorded.

The text form is the part of jq that only navigates: `.items[0].title`, `.items[id=42]`. jq's filters
and CEL's operators are left out on purpose. Remote Compose already has expressions, which every
player evaluates and animates, and a second language inside them would have to be specified and
matched on every platform. The document computes a line's price as `price * quantity`, with two
`DataValue`s and a `FloatExpression`.

### Reading and writing are a lens

`get(path)` and `set(path, value)` obey a lens's laws, which `RcDataNodeTest` checks for each format:

- what was set is what is then read;
- setting what is already there changes nothing;
- nothing beside the path moves. Fields the document has never heard of are kept, unknown protobuf
  fields byte for byte.

A write to an element that has gone is dropped. A write through a missing field creates it.

### Formats

A format is an `RcDataFormat`: parse bytes to an `RcDataNode`, which can follow a step, read a scalar,
list its elements, replace a part and encode itself. A host can add its own.

- **JSON** keeps a number's text, so a 64-bit id read as text is exact.
- **Protobuf** has no descriptors on the player. A step carries the field's number and, where the
  bytes are ambiguous, how it is encoded (zigzag, fixed, double). Groups and packed repeated numbers
  are not read. A message that comes in parts reads as their merge, and a write inside it joins them.
  So a path into one element of a repeated field has to say which: `.#2[0].#1`, not `.#2.#1`. Such a
  message handed to a host whole looks like a repeated field, and arrives as one.
- **XML** reads elements, attributes and text. Names are matched as written, without namespaces. A
  document type declaration is refused, so no entity can expand and nothing external loads.
  Comments are dropped by a write.

## How it plays

`RcDataBinder` turns the document and its data into a plain document, and the existing player plays
that:

- a `DataValue` becomes the constant it reads;
- a loop's operations are written once for each element, with ids of their own;
- a write or a host action becomes a named host action the binder recognises.

`DataForEach` follows Loom's `MacroForEach`, not `Loop`. A `Loop` runs the same operations again while
painting, with one set of ids, so it can't hold layouts or a state for each row. `MacroForEach` expands
its body once for each entry of an id list, and gives each expansion its own copy of every id the body
declares. `DataForEach` does the same, with two differences: the list is a part of the data, which
changes while the document plays, and an element is known by its key, so it gets the same ids again.
An id is an element's own when the body declares it, or when nothing outside the body names it. Any
other id is shared by all the rows.

An id keeps its meaning from one bind to the next, and an element keeps its ids by key. So new values
change only constants, which `RcLiveDocument` takes without rebuilding anything, and an added element
adds only its own operations. State the document holds itself survives both.

Binding, rather than teaching the runtime new operations, was chosen because:

- the runtime, its Swift, TypeScript and Rust counterparts and AndroidX's own player are untouched, and any of them can play
  what the binder makes;
- nothing is spent by a document that does not use the operations;
- a loop needs no new layout, id or state rules inside the player.

It costs work in proportion to the bound document on each update, and an update is a turn behind a
native one: a write is bound when its event arrives. A list of thousands should be paged by its host.

## How it is recorded

The creation library is not changed. `RcDataRecorder` hands out names, `RemoteData` makes ordinary
named values and named host actions with them, and a loop's content is one box with a known component
id. After the capture, `finish` replaces those names with the operations and moves whatever was
computed from an item into its loop. AndroidX's own creation library has named values and named host
actions too; it would need a way to give a loop's box a known component id.

## Off by default, at each layer

- **Decoding:** `RcDocumentCodec` refuses the document unless a host passes `RcStructuredData`.
- **Playing:** `RcComposePlayer` never does. `RcDataPlayer` is a separate composable in a separate
  module.
- **Recording:** only `captureRemoteDataDocument` offers a data source.
- **API:** everything is `@ExperimentalRcStructuredData`, an opt-in error.

A vendor's operations have no length in AndroidX's format, so a player that does not know them cannot
skip them: it refuses the whole document. A sender can put them behind a `Skip` that tests
`PROFILE_OEM` and has their length, which such a player does pass over; the recorder does not write
one yet.

## Checked against AndroidX

As of December 2026 AndroidX's OEM support is in `remote-generator` alone
([ag/4521115](https://android-review.googlesource.com/c/platform/frameworks/support/+/4521115) to
4521119). Its Java player does not read `0xFF` yet.

- The generator accepts the schema and makes Kotlin, Swift, TypeScript and Rust from it.
- `RcDataOperationsTest` holds the bytes its Kotlin writer makes.
- Its Kotlin reader, built from the unmerged `remote-document`
  ([ag/4337994](https://android-review.googlesource.com/c/platform/frameworks/support/+/4337994)),
  read the sample's three documents whole. That was done by hand and is not in CI.

### Could the players use `remote-document`?

Not yet. It is unmerged, unpublished and JVM only, and no AndroidX player uses it. Its generated reader
is portable, though: with about ten lines of shims it compiled for the JVM and Linux native, and read
825 of the 826 `.rc` files in this repository (the other is a draft 3D document). Once it merges, it is
a good second reader to test `rc-player-protocol` against. Replacing `rc-player-protocol`'s model with
it would break a published API for no new ability: the OEM format needed one small change
(`RcExtendedOpcode`).

## Not done

- A native lowering in the Swift, TypeScript and Rust players. The generator makes the codecs; the
  binder would be ported.
- Adding, removing and moving list elements from the document. A host action does it today.
- Filtering and sorting a list. The host sends the list it wants shown.
- Several root components in one loop's body: each element is one box.
- A vendor id of our own, if AndroidX starts assigning them.
