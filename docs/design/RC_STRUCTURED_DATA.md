# Structured data operations

An experiment: operations that read JSON, protobuf or XML inside a document. A document names paths
into data it treats as opaque. The host replaces the data, and every value read from it changes. The
document can also write back into the data, repeat a layout for each element of a list, and hand the
host a part of the data.

It is off by default (`@ExperimentalRcStructuredData`), its API can change in any release, and only the
Compose player has it. All of the code is in `rc-structured-data/`
and `rc-extensions/expansion`: nothing in the players or the creation library knows of it, and it uses
only what any vendor's extension can ([`RC_OEM_EXTENSIONS.md`](RC_OEM_EXTENSIONS.md)).
`rc-structured-data/sample` plays one card over all three formats.

Start with [`StructuredData.kt`](../../samples/features/src/main/kotlin/ee/schimke/composeai/rcsamples/StructuredData.kt),
a shopping list in one file, and
[`StreamedData.kt`](../../samples/features/src/main/kotlin/ee/schimke/composeai/rcsamples/StreamedData.kt)
for data that a server changes.

| A new order from the host | The host adds, renames and keeps items | Three taps in the document |
| --- | --- | --- |
| ![Two items](../../renders/structured-data/json-1-order.png) | ![Three items](../../renders/structured-data/json-2-update.png) | ![Quantity 4, and bread packed](../../renders/structured-data/json-3-write-back.png) |

`./gradlew :rc-structured-data-sample:run` opens the card in a desktop window beside its data. The data
can be edited as JSON, as XML, or as protobuf in its JSON form with the bytes shown below it. An edit
shows in the card at once, a tap on the card shows in the data, and the other formats take the order
over.

![The card beside protobuf's JSON form and its bytes](../../renders/structured-data/editor-protobuf.png)

## Adding it

Published from the release after 5.0.0, and in `rc-players-bom`. A document's creator needs the first and
the app that plays it the second; both bring `rc-structured-data`, the operations alone:

```kotlin
implementation("ee.schimke.composeai:rc-structured-data-creation:<version>")
implementation("ee.schimke.composeai:rc-structured-data-compose:<version>")
```

## What an author writes

```kotlin
val order = rememberDataSource<Order>("order", RcJson, MoshiNames)

RemoteText(order[Order::customer][Customer::name].value)

RemoteForEach(order[Order::items], key = Item::sku) { item ->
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

A part can have a name of its own, so that content reads as it would over the class itself:

```kotlin
val RemoteData<Item>.title by Item::title
val RemoteData<Item>.quantity by Item::quantity

RemoteText(item.title) // item[Item::title].value
```

A string, a number or a boolean is then its value, and an object or a list is still a part, whose own
fields can be named too: `order.customer.name`. Two classes that have a property of one name need
their names in two files, or a `@get:JvmName`, as both are `getName(RemoteData)` on the JVM. A `var`
can be assigned in an action that makes changes ([optimistic updates](RC_REACTIVE_DATA.md)).

A state the loop's content makes, `remember { MutableRemoteBoolean(false) }`, is one for each row,
such as whether it is open. One made outside the loop is shared by all of them, such as which is
selected.

`RcDataNames` says where a serializer keeps a property. The sample has one for Moshi's `@Json`, one
for kotlinx.serialization's `@ProtoNumber` and `@ProtoType`, and one for XML. The card itself is the
same function for all three. `order.at<String>(".customer.name")` is the untyped form.

A row is known by its key, so it keeps its state when others are added, removed or moved. A type's key
can be given once, with the names, and every `RemoteForEach` over it that has no `key` of its own uses
it:

```kotlin
val order = rememberDataSource<Order>("order", RcJson, MoshiNames.keyedBy(Item::sku))

RemoteForEach(order[Order::items]) { item -> … }
```

An app whose serializer or annotations already say what a key is can override `RcDataNames.key`
instead. The key is worked out while recording, so the document has the same `DataForEach` either way.
Without one a row is known by its position, and its state stays there when the list changes. A property
called `id` is not taken as a key by itself: common Kotlin can't look for one, and it may not be what
the list is unique by.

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

`RcDataPlayer` is `RcComposePlayer` with an `RcDataExtension` in its `extensions`. A host that plays
documents another way, or uses several extensions, passes that to the player itself, over an
`RcDataSources` that holds the data by name. That is how a stream shows data: its versions may add a
source or change one's initial value. A value the host gave wins over an initial one, and what the
document wrote to an initial value lasts until a version changes that value.
`card.update` also takes an `RcDataNode`, so a host whose data is not bytes can supply its own.

### What a document reads

`document.rcDataUse()` lists what a document may do with the data, whatever it is given: the parts it
reads and as what types, the lists it repeats, what it writes, and the actions it calls and with what. A
row is any row, so a part is `agenda.talks[].title`. A build checks a document against a schema with it.

## Data that changes over a stream

`RcDataFeeds` is the creator's half, for `rcDocumentHost`:

```kotlin
val feeds = RcDataFeeds(listOf(RcDataFeed("talks", RcJson, RcJson.parse(json)))) { event ->
  if (event is RcDataEvent.Write && mayWrite(event)) {
    feeds.change(event.source, RcDataChange.Set(event.path, event.value))
  }
}
val host = rcDocumentHost(display, options, profile, extensions = listOf(feeds)) { Talks() }

val update = feeds.change("talks", RcDataChange.Put(rcDataPath(".rows[id=c]"), row, before = "a"))
```

A change names what it changes by path, and a list's element by its key: `Set` a scalar, `Put` a part
or an element, `Move` or `Remove` an element. A player that reads the extension gets the document once
and then each change alone. Any other gets the document flattened, by `RcDataFlattener`: the rows
written out, and each value a constant. A text over 16,384 characters, the most a player puts together,
is cut there.

A source that only gives whole results finds the changes with `rcJsonChanges`, in `:rc-reactive-data`
([RC_REACTIVE_DATA.md](RC_REACTIVE_DATA.md)).

**The same update can come another way**, such as a push message: `change` returns it,
`RcDataUpdate.encode()` is its bytes, and the app hands it to `RcDataSources.apply`. An update says
which revision it makes and which it is made from, in a feed whose id is random. A player that has that
revision already passes over it, so what comes both ways is applied once. One that is missing the
updates before it changes nothing and says so. Over the stream the player then tells the creator what
it holds, and gets the changes since, or the whole value when the creator no longer keeps them. An app
that applies one itself asks its own source (`RcDataFeed.since`), or waits for the stream to bring it.
The document's own version and the data's revision are independent.

**What a player's document did** reaches `onEvent` from either form. In a flattened document a
`DataHostAction` is the named host action `do ` and its name, whose value is the place,
`talks.rows[id=c]`, and a `DataWrite` is the action `set talks.rows[id=c].n` with the value, or `setb …`
with 1 or 0 for a boolean. The feeds read them back, and leave any other host action to the app. A
player with the extension shows its own write at once; one with the flattened document shows it when
the creator has made the change. A path from a player is a request, not a permission: check it.

The document may be drawn a frame or more before the first data arrives, with the source's initial
value or none.

## The operations

They are an extension of vendor `0x5953` in AndroidX's OEM format (`RcExtendedOpcode`): the byte
`0xFF`, a 32-bit opcode, then the payload. The vendor id ("YS") is provisional. The schema is
[`structured-data.json`](../../rc-structured-data/core/structured-data.json), in the form AndroidX's
`remote-generator` takes.

| Id | Operation | What it does |
| --- | --- | --- |
| 1 | `DataSource(id, name, format, initial)` | Declares a value the host supplies whole. |
| 2 | `DataRef(id, parent, steps)` | Names a part of a source, of another part, or of a loop's item. |
| 3 | `DataValue(id, ref, type, fallback)` | Reads a part into an ordinary text, float or integer. |
| 4 | `DataForEach(item, index, list, key)` | A container: repeats the operations up to its `ContainerEnd` for each element. |
| 6 | `DataWrite(ref, type, value)` | In a handler: writes a value into a part. |
| 7 | `DataHostAction(name, ref)` | In a handler: hands a part to the host. |

Id 5 is not used. A document that uses them sets AndroidX's `PROFILE_OEM` bit in its header.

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

`RcDataExtension` is an ordinary player extension, and each operation does what the hooks have a
place for:

- a `DataValue` is a value the extension evaluates: it follows its part's path in the host's data;
- a `DataWrite` or a `DataHostAction` is an action it performs;
- a `DataForEach` is a container it expands, by `RcPlayerExtension.createRewriter`.

The rows are the work of `:rc-extension-expansion`, a module that any extension with such a container
can use, and that is itself made of the player's hooks alone. The player only sees one document after
another.

`DataForEach` follows Loom's `MacroForEach`, not `Loop`. A `Loop` runs the same operations again while
painting, with one set of ids, so it can't hold layouts or a state for each row. `MacroForEach` expands
its body once for each entry of an id list, and gives each expansion its own copy of every id the body
declares. `DataForEach` does the same, with two differences: the list is a part of the data, which
changes while the document plays, and an element is known by its key, so it gets the same ids again.
In a copy the item is a `DataRef` to that element, so no other operation has to know of loops. An id
the body doesn't declare is shared by all the rows.

The extension reads the data from Compose state, and the player follows from there. New values
change what is evaluated and leave the document as it was. An added, moved or removed element makes
the next version of the document, which the player continues from the last: a row keeps its place in
the composition and its state, as does everything outside the list.

Each change walks the lists it has rows for, and one that changes the rows expands the whole document
again. A list of thousands should be paged by its host.

## How it is recorded

With `captureCommonRemoteDocument`, as any content is. `RemoteData` makes the operations with the
creation library's hooks for a vendor's values, actions and containers, and the library places them:
what is computed from an item is written in its loop, and what isn't, ahead of it. A loop adds no
component of its own, and its content can have several.

## Off by default, at each layer

- **Recording:** a capture refuses the operations unless its profile is one
  `withVendorExtensions()`.
- **Decoding and playing:** `RcComposePlayer` leaves out what no installed extension reads, and plays
  the rest. The data's values are then their types' defaults, and a loop has no rows.
- **Modules:** only an app that depends on `rc-structured-data` has any of it.
- **API:** everything is `@ExperimentalRcStructuredData`, an opt-in error.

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

- The Swift, TypeScript and Rust players, which have no hooks for a vendor's operations yet. The
  generator makes the codecs.
- Native Linux targets for the creator's half.
- Adding, removing and moving list elements from the document. A host action does it today.
- Filtering and sorting a list. The host sends the list it wants shown.
- A vendor id of our own, if AndroidX starts assigning them.
