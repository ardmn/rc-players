# A vendor's own operations, from creation to the player

**Status: experimental** (`@ExperimentalRcWireExtension`, `@ExperimentalRcPlayerApi`).

AndroidX reserves opcode `0xFF` for operations a vendor (an OEM) defines: the byte, then a 32-bit
opcode that holds the vendor's id and its own number for the operation, and a profile bit,
`PROFILE_OEM`, for the documents that use them. `RcExtendedOpcode` is that format. This is how such
an operation is written by content, edited, streamed and played, with no module here knowing what
any vendor's operations are.

[`rc-creation/extension-sample`](../../rc-creation/extension-sample) is a whole one: an invented
vendor's value, drawing, action and container.

To start with less, [`VendorDrawing.kt`](../../samples/features/src/main/kotlin/ee/schimke/composeai/rcsamples/VendorDrawing.kt)
is one drawing in one file, and
[`HostList.kt`](../../samples/features/src/main/kotlin/ee/schimke/composeai/rcsamples/HostList.kt) a
container repeated over a list the app holds.

![The sample's card; after a tap; in a player without the extension](../../renders/oem-extension/rating-card.png)

*The sample's card as it opens, after one tap on the star, and in a player without the extension.*

## The three halves

| | A vendor writes | Where it is used |
| --- | --- | --- |
| The wire | An `RcExtensionOperation` and its `RcOperationCodec` for each operation, listed by an `RcWireExtension` | Everywhere below: creation, `rc-player-edit`, both ends of a stream, players |
| Creation | Functions over the document's values, on the hooks below | Content, on every target creation has, Linux native included |
| The player | An `RcPlayerExtension`, whose `RcExtensionSession` draws, evaluates and performs the operations | The `extensions` of `RcComposePlayer` and the other Compose players |

An operation carries its own codec, so a document that holds one can be encoded, rewritten and
optimised with no list of extensions. Only decoding needs the list: `RcDocumentCodec.decode(bytes,
extensions)`, `RcWireIndex.of(bytes, extensions)`.

## Five kinds of operation

| | In creation | In the operation | In the player's session |
| --- | --- | --- | --- |
| A drawing | `RemoteDrawScope.drawExtension(paint) { … }` | | `draw(operation, scope)` |
| A value | `remoteExtensionFloat`, `Int`, `Boolean`, `String`, `Color` | `declaredIds` | `evaluate(operation, values)` |
| An action | `remoteExtensionAction { … }`, wherever a `RemoteAction` goes | | `perform(operation, values)` |
| A modifier | `RemoteModifier.extension { … }` | | `placed(placement)`, `removed(placement)` |
| A container | `RemoteExtensionContainer({ … }) { content }`; `RemoteDrawScope.extensionContainer` in a canvas | `opensContainer`, `expand(body)` | nothing more: it is expanded as the document is linked |

The lambdas build the operation from the document's values as it is written: `id(value)` for a field
that is an id, `float(value)` for a float field, which can be a number or an id.

```kotlin
fun rememberInitials(text: RemoteString): RemoteString = remember(text) {
  remoteExtensionString { id -> RcInitials(id, id(text)) }
}
```

- **A value** is declared once, by what first reads it, and placed as any other declaration is: in
  a block when it reads something of the block's, ahead of it otherwise. The player asks for it to
  be evaluated before the drawing that follows it, and again when something it read changes. What
  the host sets by name wins over what is evaluated.
- **An action** runs where the player's own do, in order with them, and what it sets stays. A tap on
  an action nobody handles is an error, reported as any other failed action.
- **A modifier** says something of a component to the extension, and does nothing by itself. It
  declares no values and has no content.
- **A container** says what becomes of its content: `body.play()` once, `body.repeat(ids)` for a copy
  that reads other ids in place of the container's own, or neither. Each copy gets ids of its own for
  what it declares, as `MacroForEach`'s copies do; it is the same code.
- **A value that follows the clock** has to ask for it. Resolving the float `TIME_IN_SEC` has the
  document drawn each second, and `TIME_IN_MIN` each minute; reading the integer `EPOCH_SECOND` alone
  does not.

What a container's content declares is each copy's own when it reads something of the copy's, directly
or through other values. Anything else is written ahead of the container, and is one for all the
copies. A state is the exception, since nothing about it says what it is for: one that the content
makes, `remember { MutableRemoteBoolean(false) }`, is each copy's own, and one made outside the
content is one that all of them share, as in a loop of Compose's.

## Where a component is

A session with `tracksPlacement` is told where each component is that holds an operation of its
extension, as a modifier or in what it draws: `placed` when it is first laid out and whenever it
moves, changes size, is clipped otherwise or becomes invisible, and `removed` when it is gone or a
collapsible layout drops it. The `RcExtensionPlacement` has the component's `bounds` in the window,
the `visible` part of them, and which `operations` it holds. This is not about drawing: a player
draws rows that are outside the window, and a scroll can move one with nothing drawn again.

It costs a layout callback for each such component while a session asks, and nothing otherwise.

- `bounds` are outside the component's padding, and before an offset or a graphics layer of its own.
- What covers a component isn't known, nor whether the app is in the background.
- When a new version of the document plays, its session is a new one: the last one's components are
  removed, and the new one's placed in the same frame.

[Part visibility](RC_PART_VISIBILITY.md) is an extension that uses it.

## Documents that follow the host

An operation's `expand` sees its own fields, once, as the document is linked. Where what is played
depends on something of the host's, such as a list it changes, the player's half makes another
document instead: `RcPlayerExtension.createRewriter()` returns an `RcDocumentRewriter`.

```kotlin
override fun createRewriter(extensions: RcWireExtensions) = RcDocumentRewriter { document, moved ->
  RcRewrittenDocument(document.withRows(rows), moved = emptyMap())
}
```

An operation must not change once a rewriter has returned it: return another in its place. The same
instance in the next document tells the player that nothing about it changed.

A rewriter is asked only about a document that has an operation of its extension's. `played(document)`
is called for every version that plays, once it is composed, with those that have none too, so that
an extension can let go of what the last one declared.

It runs in composition, so when Compose state it read changes, the player asks it again and plays the
result as its next version. The player knows nothing of what was rewritten or why. All it needs is
`moved`: what each id of the last version is in this one. What keeps its ids keeps its state and its
place in the composition. `RcComposePlayer`, `RcStreamPlayer` and `RcEmbeddedPlayer` all do this, also
when a streamed document changes in the same frame. With several extensions, each rewrites what the
one before it made.

### Copies that keep their state

`:rc-extension-expansion` (`rc-extensions/expansion`, experimental) is a rewriter for the common case:
containers that repeat over something the host holds. It is built on the hook above and nothing else,
so an extension that wants another form of loop can have its own.

```kotlin
override fun createRewriter(extensions: RcWireExtensions) = RcExpansionRewriter(wire.id, extensions) {
  object : RcExtensionExpansion {
    override fun expand(operation: RcExtensionOperation, body: RcExpansionBody) {
      for (row in rows) body.repeat(mapOf(operation.itemId to row.textId), key = row.id)
    }
  }
}
```

A copy with the same `key` keeps its ids wherever it moves to, also when the document changes too. One
that goes and comes back starts again. `declarations` are operations written ahead of a copy, for what
it reads of the container's own that no id holds yet. A container in a macro's definition is left to
its own `expand`.

## Players without the extension

A vendor's operation is only written for a profile that says it may be:
`RcPlatformProfiles.ANDROIDX.withVendorExtensions()`. Writing one for any other fails, naming the
operation.

From document API 7, each operation is written after a `Skip` that a player without `PROFILE_OEM`
follows past it, so the rest of the document plays. A container that declares something for its
content is skipped with its content, which would read ids nobody declared. One that declares nothing
is skipped alone, and its content plays as if it weren't there.

A text can have another for such a player to show: `remoteExtensionString(fallback) { … }`. The
fallback is behind the opposite `Skip`, so a player reads either the operation or the fallback, and a
document that is read and written again has only the half that was read. `RemoteWriter`'s
`extensionOperation(operation, reads, fallback)` takes any operations as the fallback, but there are no
functions yet to give one to a drawing or a container.

A player that does set `PROFILE_OEM` and doesn't know this vendor's operations refuses the document,
as AndroidX's format gives no length to pass over an unknown one.

An extension can also have an edit that writes its operations with built-in ones, for a document that
is to play anywhere: see [`RC_EXTENSION_LOWERING.md`](RC_EXTENSION_LOWERING.md).

## Streams

Both ends need the wire half: `RcStreamOptions(extensions = …)` where the document is made, and
`RcStreamReceiver(extensions)` where it is played. `RcStreamPlayer` makes its receiver from the
`extensions` it is given, and `RcEmbeddedPlayer` uses its own for content composed in place.
A changeset treats the operations as any others: a value keeps its state while its operation stays.

A live document can also have the creator's half of an extension, an `RcStreamExtension` given to
`rcDocumentHost(extensions = …)`. It does two things, each optional:

- **Flatten.** `createFlattener(extensions)` makes the document without the operations, for a player
  that doesn't read them; `extensions` are the host's, for other vendors' operations in it. `RcStreamPlayer` tells the creator which extensions are installed and the
  `RcWireExtension.version` of each. With `extensionForm = RcExtensionForm.Negotiated` (the default) a
  player that reads the version the creator has, or a later one, gets the operations and any other the
  flattened document. With `Flattened`, every player gets the flattened one.
- **Talk.** `RcStreamExtension.connect` and `RcPlayerExtension.connect` are the two ends of a channel
  for the extension's own messages, beside the document. The stream carries the bytes and doesn't
  read them.

A flattener keeps the ids of what it wrote by what they are of, as a rewriter does, so a player's state
stays with a row that moves. That memory isn't saved with `RcDocumentHost.save()`: after a creator
restarts, its players get the flattened document whole, and a row may lose or swap what it held.

## What it doesn't do

- **Other players.** The Swift, Rust and TypeScript players have no support for a vendor's
  operations; they pass over the ones a `Skip` guards.
- **A first rewrite in a stream.** A streamed document that an extension starts to rewrite, or stops
  rewriting, starts its state afresh.
- **Part of a document.** A rewriter is given the whole document and makes a whole one.
- **Rewriting an embedded document.** One embedded in another gets the player's extensions, and
  their operations are drawn and run in it, but `createRewriter` isn't asked about it.
- **AndroidX's writer and player** have the format (`remote-generator`) and nothing on top of it yet
  (December 2026). The names here are ours and may move to theirs.
