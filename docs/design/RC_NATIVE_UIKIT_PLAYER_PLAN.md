# Native UIKit verification

The [architecture](RC_NATIVE_UIKIT_PLAYER.md) describes the Swift core and UIKit host.
The [distribution guide](RC_NATIVE_UIKIT_DISTRIBUTION.md) defines what consumers can rely on.
The product remains experimental. The [original work packages](https://github.com/yschimke/rc-players/blob/874f1afde5f7f45c6ee601cf28af7eb9cc11fc53/docs/design/RC_NATIVE_UIKIT_PLAYER_PLAN.md)
record the sequence of the migration away from Kotlin.

## Implementation milestones

This table records the migration milestones. Use the shipped profile for exact operation support.

| Package | Status | Result |
|---|---|---|
| 1 — Static compatibility profile | Implemented | Structured issues, strict/compatible policy, malformed failures, and StateLayout reachability tests |
| 2 — Static layout geometry | Implemented | Pure Swift geometry, constraints, proportional weights, visibility, offsets, z-order, RTL, and root scaling |
| 3 — Core Graphics static drawing | Implemented | Validated paths/clipping, gradients, graphics-state order, stroke caps/joins, and representable blend modes |
| 4 — Static text | Core implemented | Native labels, Core Text canvas glyphs, inherited paragraph styles, bidi alignment, overflow, decoration, and deterministic fallback |
| 5 — Bounded resources | Implemented | Inline/referenced images, `UIImageView` promotion, ordered canvas images, embedded fonts, limits, cache, resolver cancellation, and typed failures |
| 6 — Retained session | Core implemented | Off-main decode, retained codec/link/state, immutable frames, stable component reconciliation, generation cancellation, and atomic replacement |
| 7 — Named values, actions, and input | Core implemented | Typed float/string/color updates, ordered host events, single-click dispatch, semantic controls, and UIKit visual-order hit testing |
| 8 — Semantic UIKit components and accessibility | Core implemented | Native role identity, label/text/value mapping, merge/clear behavior, deterministic VoiceOver order, enabled state, and policy tests |
| 9 — Deterministic time and animation | Core implemented | Runtime frame/wake contract, injectable monotonic timeline, demand-driven display link, lifecycle/Reduce Motion policy, and animated progress fixture |
| 10 — Performance and untrusted input | Core implemented | Decode-time operation ceiling plus configurable typed byte, node, depth, draw, path, text, geometry, and per-frame work limits |
| 11 — Distribution and API evidence | Core implemented | Versioned machine-readable profile, explicit experimental compatibility/migration decision, checksummed consumer archive, and GitHub provenance attestations |
| 12 — Native custom components | Implemented | Explicit Swift registry, typed properties/returns, stable UIKit lifecycle, SwiftUI hosting, strict-policy diagnostics, and CMP/UIKit evidence |
| 13 — Pure Swift core | In progress | Kotlin runtime dependency removed from UIKit and the native AppKit path; one shared target handles legacy/modern headers, editable custom state, Morning Run structure/text/click events, progress/arc expressions, and embedded bitmap textures with integer click state; broader operation coverage remains |

## Delivery rules

- Keep `RcNativePlayerUIKit` beside the CMP products; never route an existing API to it implicitly.
- Land vertical slices: bridge model, Swift implementation, tests, diagnostics, docs, and rendered
  evidence belong in the same change.
- Promote a native UIKit element only when protocol semantics establish its identity. Painted
  content remains drawing; text layout may use `UILabel`; clickable/button semantics may use
  `UIControl`.
- Preserve operation order and graphics state before optimizing view count.
- Treat malformed documents and unbounded work as correctness issues, not later polish.
- Add public API only when a real host needs it. Keep experimental machinery internal where
  possible and record intentional public API changes.

## Corpus and verification ladder

Every work package advances through the same ladder:

1. protocol/CMP oracle tests for decode, linking, and evaluation behavior;
2. pure Swift tests for value mapping, measurement, placement, and diagnostics;
3. focused UIKit/Core Graphics tests for hierarchy, semantics, and pixels;
4. simulator A/B rendering against CMP for the selected fixture shard;
5. packaged-artifact consumer build, not only a checkout build;
6. device measurements when timing, memory, Metal/Core Animation, or accessibility is involved.

The initial corpus should grow outward from the Morning Run Title Card: static typography cards,
nested layout cards, shape/paint cards, images, then one fixture per interaction and animation
family. A fixture enters a declared profile only when it has an expected diagnostic set and an
owned reason for every tolerated visual difference.

## Release evidence

Run the same versioned report and accessibility automation on a fixed physical device. Check
VoiceOver speech and Switch Control navigation manually. Verify a published standalone archive
in an external consumer. Review each profile change alongside a fixture and expected diagnostics.
