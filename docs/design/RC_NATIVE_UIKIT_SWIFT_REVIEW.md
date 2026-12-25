# Native Swift review notes

The [original review](https://github.com/yschimke/rc-players/blob/874f1afde5f7f45c6ee601cf28af7eb9cc11fc53/docs/design/RC_NATIVE_UIKIT_SWIFT_REVIEW.md)
examined an early version of the UIKit player. Its file sizes, CI gaps and proposed sequencing
describe that snapshot. Before filing a defect, check the current
[architecture](RC_NATIVE_UIKIT_PLAYER.md) and [verification plan](RC_NATIVE_UIKIT_PLAYER_PLAN.md).

## Questions for changes to the native player

| Boundary | What to check |
| --- | --- |
| Decoder | Convert wire integers to typed values once. Reject inconsistent payloads with an actionable error. Test malformed input and work limits. |
| Rendering | Keep graphics state ordered. Measure without mutating the view hierarchy. Verify the cost of nested layout and image decoding. |
| Concurrency | Keep mutable session state isolated and UI work on the main actor. Replace a document while an old frame is pending and check which frame reaches the view. |
| Resources | Validate declared and decoded sizes, cancellation and cache identity. Check that a font or bitmap from an old document cannot leak into its replacement. |
| Accessibility | Test focus order, merged labels and actions independently of the drawing hierarchy. Verify behavior with assistive technology. |
| Packaging | Build the actual product and its consumer. Confirm that host-visible diagnostics survive the public error boundary. |
