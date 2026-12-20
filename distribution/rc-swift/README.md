# rc-swift

Source-only distribution of the Remote Compose native Apple player and Swift Creation APIs.

This repository is an automated Swift Package Manager mirror published from
[yschimke/rc-players](https://github.com/yschimke/rc-players) on every release. Issues and pull
requests belong in `yschimke/rc-players`.

Unlike `yschimke/rc-players`'s root package, `rc-swift` declares no Kotlin/Native XCFramework
binary target:

- Resolves directly in Xcode and `Package.swift` without downloading `RcComposePlayer.xcframework`.
- Builds the document core and authoring libraries on Linux and Apple platforms.

## Installation

With Swift 6.1 or Xcode 16.3 or later, add `rc-swift` in Xcode
(**File -> Add Package Dependencies...**) or in `Package.swift`:

```swift
dependencies: [
  .package(url: "https://github.com/yschimke/rc-swift.git", from: "4.1.0"),
]
```

### The RemoteState package trait

`@RemoteState` is enabled by default and needs only `import RcCreation`. The trait enables the
`RcSwiftRuntime` C dependency for reflection-based state installation. To use the authoring
libraries without that dependency, set `rcSwiftVersion` to a release that includes the trait and
disable it in `Package.swift`:

```swift
.package(url: "https://github.com/yschimke/rc-swift.git", from: rcSwiftVersion, traits: [])
```

All paths to the package in the dependency graph must omit the trait. With the trait disabled,
the compiler tells users of `@RemoteState` how to enable it. Named variables, bindings and
controls remain available. With the trait enabled, keep Swift reflection metadata in the
modules that declare view-owned state.

Use SwiftPM 6.2 or later for the opt-out. SwiftPM 6.1 can still link
[trait-conditional targets](https://github.com/swiftlang/swift-package-manager/issues/8626).

## Products

| Product | Platforms | Purpose |
| --- | --- | --- |
| `RcNativePlayerUIKit` | iOS 13+, macOS 12+, visionOS 1+ | Native UIKit / AppKit / SwiftUI `.rc` player (`RemoteComposeNativePlayerView`, `RemoteComposeNativePlayerRepresentable`) |
| `RcNativePlayerCore` | Apple, Linux | Pure-Swift `.rc` document decoder, runtime state and `NativeSwiftDocumentSession` |
| `RcPlayerAppleFonts` | Apple | Bounded Google Fonts resolver for `RcNativePlayerUIKit` |
| `RcCreation` | Apple, Linux | SwiftUI-style authoring API (`RemoteView`, `RemoteDocument`, `RemoteVariable`) that encodes `.rc` documents |
| `RcCreationFoundation` | Apple, Linux | System colours, symbols, icons and image helpers for `RcCreation` |
| `RcCreationAppleUI` | Apple, Linux | Apple HIG controls and widget components on `RcCreation` |
| `RcCreationHost` | Apple, Linux | Typed host variable writes (`set(variable, to: value)`) for hosts that author with `RcCreation` |

## Playing a document in SwiftUI

```swift
import RcNativePlayerUIKit
import SwiftUI

struct CardView: View {
  let documentData: Data

  var body: some View {
    RemoteComposeNativePlayerRepresentable(
      data: documentData,
      background: .transparent,
      compatibilityPolicy: .compatible,
      onEvent: { event in
        print(event)
      }
    )
  }
}
```

## Authoring a document in Swift

```swift
import RcCreation

let title = RemoteVariable("title", default: "Hello")

let document = RemoteDocument(width: 320, height: 120, displayScale: 2) {
  RemoteVStack(alignment: .leading, spacing: 8) {
    RemoteText("\(title)")
      .font(.headline)
  }
  .padding(16)
}

let bytes: Data = try document.encode()
```
