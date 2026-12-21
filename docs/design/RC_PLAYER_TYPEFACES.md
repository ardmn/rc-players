# Typeface support across the Remote Compose player lanes

Use this guide to diagnose a missing face or a difference between players.
For baseline and line measurements, see [text metrics](RC_TEXT_METRICS.md).
The [original comparison](https://github.com/yschimke/rc-players/blob/874f1afde5f7f45c6ee601cf28af7eb9cc11fc53/docs/design/RC_PLAYER_TYPEFACES.md)
records preview-server experiments, Android reference behavior and variable-font measurements
from before the repository split.

A Remote Compose document names its typeface in one of three ways, and each is a separate support
question:

- **a built-in family id** — `0 = default`, `1 = sans-serif`, `2 = serif`, `3 = monospace`;
- **a named family** — `RemoteFontFamily.Named("Orbitron")`, optionally namespaced `google:` (fetch
  it from the downloadable-font provider) or `device:` (whatever the host calls it);
- **an embedded face** — a `FontData` operation carrying the font file's bytes inside the document.

## Support matrix

| | built-in ids | named (local) | `google:` downloadable | embedded `FontData` |
| --- | --- | --- | --- | --- |
| **JS** (vendored TS player, in-browser) | ✅ concrete stacks | ⚠️ passed to CSS; host must have the face | ✅ fetched from the Google Fonts CSS API | ✅ registered as a `FontFace` keyed by document font id |
| **JS** — font-variation axes | ✅ `wght` exactly, `wdth` quantised to the nine `font-stretch` keywords | — | ✅ requested as axis *ranges*, which is what makes the face variable | ⚠️ the same canvas `wght`/`wdth` support; other axes have no canvas expression |
| **CMP Wasm** (this repo's player, in-browser) | ✅ from the host manifest | ✅ if the manifest carries it | manifest or host-configured `?googleFonts=<base>` | ✅ `decodeInlineFonts` |
| **CMP Wasm** — font-variation axes | layout and canvas when the host supplies face bytes | — | — | ✅ layout and canvas ops, instanced from the document's bytes (`RcDocumentFonts`) |
| **`rc-player-compose` on Android** (this repo's player, `android.graphics`) | ✅ from the host loader | ⚠️ host loader | ✅ `RcGoogleFontsTypefaceLoader`: the shared `composeai.fonts.cacheDir` cache, else the GMS provider | ✅ `decodeInlineFonts`, via a temp file per payload |
| **`rc-player-compose` on Android** — font-variation axes | ✅ layout ops | — | ✅ on the cache's variable file; ❌ on the GMS path | ✅ layout and canvas ops on API 26+; below it Compose ignores file-font variation settings |
| **CMP Apple Swift API** | ✅ Compose families | ⚠️ host loader | ✅ opt-in `RemoteComposeGoogleFontsResolver` | ✅ `decodeInlineFonts` |
| **Native UIKit** | ✅ native system designs | ⚠️ deterministic system fallback | ✅ opt-in `RemoteComposeGoogleFontsResolver` + CoreText registration | ✅ bounded CoreText registration |
| **Native UIKit** — font-variation axes and OpenType features | layout text on faces that declare the axis | ✅ the same | ✅ the same, on the variable face | ❌ canvas ops |

## Host setup

For [Wasm](RC_PLAYER_EMBED.md), register every family the document requests, including a
default face that is also referenced by name. The [browser host](../../rc-player/wasm/src/wasmJsMain/kotlin/ee/schimke/composeai/rcplayer/wasm/Main.kt)
can fetch missing `google:` families from the configured base. Check the network response
and the actual weight and slant before comparing pixels.

For a browser canvas, load the face before capturing a frame. A CSS declaration alone can leave
the first frame using a fallback. For variable fonts, check that the response is a variable file.
A static instance can have the right family name and still ignore every requested axis.

### Apple Swift players

Both public Apple players accept the same `RemoteComposeDownloadableFontResolving` dependency. The
provided `RemoteComposeGoogleFontsResolver` uses `URLSession` to request the CSS2 endpoint only for
families explicitly marked `google:` by a document, accepts font URLs only from
`https://fonts.gstatic.com`, bounds stylesheet and font response sizes, validates the result with
Core Graphics, and caches validated bytes in memory. Supplying the resolver is the host's explicit
network opt-in; neither player contacts a font service by default. If the dependency is absent,
both players render the text with their normal platform-default face instead of rejecting the
document. A configured resolver's validation or network failure remains visible through the
player's error callback.

The CMP wrapper asks the protocol decoder for referenced Google families, finishes the asynchronous
downloads, and then constructs its synchronous byte-backed `RcTypefaceLoader` before Compose's
first paint. The native UIKit player performs the same preflight and registers those bytes with
CoreText for the owning player lifetime. Document replacement cancels either path, so a late font
cannot install into a newer document.

### Compose font instances

**Font-variation axes are applied for layout text.** A `CoreText` style carries its axes as tag/value
pairs (properties 20/21), and the player resolves them into a Compose `FontVariation.Settings`,
instancing the host's face at those axes. That needs the face's *bytes*, not a built `FontFamily` —
Compose carries variations on a `Font`, and a family's faces can no longer be re-instanced — so the
host hands the player [`RcFontFaces`](../../rc-player/compose/src/commonMain/kotlin/ee/schimke/composeai/rcplayer/compose/RcHostFonts.kt)
(bytes + weight/slant) and instances are cached per axis set. Note the instance's *identity* has to
carry the axes too: Compose's font cache keys on it, so two instances of one file sharing an identity
are the same cached typeface and a `wght` ramp would draw every line at the first weight it saw.
Canvas text ops (`DrawText…`) instance the same faces at a paint's `FONT_AXIS` axes.

#### Embedded `FontData` in the CMP player

The same holds for a document's own font. `RcDocumentFonts` keeps each `FontData` payload as bytes
and instances it at the text's axes, weight and slant, in `CoreText`, `TextLayout` and canvas text
alike, through the same `rcFontFromBytes` call a host face goes through:

- **Naming.** `CoreText` property 8 may be the `FontData` id itself with no text under it (what
  AndroidX's creation API writes) or a family-name text sharing that id; a generic name always means
  the generic. A paint `TYPEFACE` names the font with the font-data style bit
  (`RcPaint.setTypeface(fontDataId)`), or by an id with no family text, as AndroidX's embedded player
  falls through to `documentFontTypeface`. The support report accepts exactly those shapes.
- **Caching.** Per font, weight, slant and axis set, least recently used out first (64 entries), as
  upstream's `DocumentFontCache` keys them — an animated axis or weight asks for a new key per frame.
  The face is registered at the text's own weight and slant: on Android, Compose synthesises bold or
  italic only against the registered style, so this draws the file as AndroidX does; Skia decides from
  the file's own `OS/2` weight and still emboldens a static regular face asked for bold. The cache
  identity carries the payload's size and a 64-bit FNV-1a hash, because Compose's typeface cache is
  process-wide and two documents may embed different fonts under one id.
- **Platforms.** JVM, Wasm and Apple instance the in-memory font through Skia (Compose builds the
  typeface from the bytes and `makeClone`s it at the settings); Android writes the payload once to a
  temp file and builds a file `Font` with the settings, which Compose applies from API 26 and ignores
  below.
- **No trust gate.** AndroidX gates embedded fonts (and AGSL shaders) on `trustedContent`, off by
  default. This player has never gated either — `CoreText` loaded `FontData` unconditionally — and
  has no per-player trust model, so canvas text follows `CoreText` rather than introducing a gate
  that would make the two text paths of one document disagree. Whether to play an untrusted document
  at all is the host's decision, and it covers shaders as well as fonts.

For a comparison, render two weights from the same bytes and then replace the document with a
different face under the same font ID. This separates variation handling from cache reuse.

### Apple-only system families

An Apple-targeted document can explicitly name `apple:system`. The default iOS and macOS CMP hosts
advertise that family and resolve it to the system face already installed by the OS; the native
UIKit player resolves the same name through `UIFont.systemFont`. The aliases `apple:SF Pro`,
`apple:SF Pro Text`, and `apple:SF Pro Display` have the same system meaning. `apple:serif` /
`apple:New York` and `apple:monospaced` / `apple:SF Mono` select the corresponding Apple system
design.

`apple:` is intentionally not a download source. Apple has no public, cross-platform font registry
equivalent to Google Fonts, and the licenses for Apple's font downloads do not permit this project
to redistribute them to Linux or Android. A non-Apple host therefore does not advertise these
families: its strict support check rejects the document instead of substituting another face.

The prefix can also name any family installed on the Apple host, for example
`apple:Helvetica Neue`. At startup the iOS and macOS CMP loader enumerates the local CoreText-backed
Skia font manager, advertises each discovered family, and resolves matching names case-insensitively.
The UIKit lane performs the equivalent lookup through `UIFont`. Apple hosts advertise the
`apple:*` capability: when a requested local name is absent, both players use the Apple system
default. Non-Apple hosts do not advertise that capability and continue to reject `apple:` names.

The same Apple loader supplies the protocol's built-in family ids: `0` (default) and `1`
(sans-serif) use the Apple system sans design, `2` (serif) uses the system serif design, and `3`
(monospace) uses the system monospaced design. A host-provided loader is consulted first, so an
embedder can override any generic role without disabling the remaining Apple defaults.
