// swift-tools-version:6.0
//
// Swift Package Manager distribution for the Remote Compose player's Apple framework (#4068).
//
// TO USE THIS PACKAGE, resolve it by a BARE version tag:
//
//     .package(url: "https://github.com/yschimke/rc-players.git", from: "1.60.0")
//
// THE COPY ON `main` IS A PLACEHOLDER AND ALWAYS WILL BE. The two values below are deliberately
// unusable on `main`, and that is not a bug to fix: a manifest cannot state the SHA-256 of an asset
// that has not been built yet, and the asset's URL contains the very tag being released. The real
// values can only exist *after* the release, so they live on the bare `X.Y.Z` tag that
// `release.yml` creates once the XCFramework is uploaded. Resolving `main` fails the checksum
// check, loudly and on purpose, rather than fetching something unverified.
//
// Bare, not `v`-prefixed, and not both: SwiftPM only reads a tag as a semantic version when the
// whole ref is `X.Y.Z` or `vX.Y.Z`, so `swift/1.16.0` is invisible to the syntax above. The
// `v<version>` release tag IS visible to SwiftPM — and its copy of this file is the placeholder,
// because it was cut before the asset existed. That is exactly why the bare tag is published: it
// is the one ref whose manifest describes a real asset. Prefer it, and see
// docs/design/RC_PLAYER_SWIFT.md for how to check a version has one.
//
// `scripts/update-package-swift.sh`, run by `release.yml`, is the only thing that should write the
// two values — by hand is never right, because they have to describe an asset that already exists
// and SPM verifies the checksum at resolve time.
//
// Coverage: `iosArm64` (device), `iosSimulatorArm64` (Apple-silicon simulator), and `macosArm64`.
// Compose Multiplatform 1.11 publishes no Apple x86_64 variants, so Intel simulators and Intel Macs
// cannot build against this. Stated here rather than discovered at link time. See
// docs/design/RC_PLAYER_SWIFT.md.
import Foundation
import PackageDescription

/// Set `RC_COMPOSE_PLAYER_NATIVE_ONLY=1` when resolving the source-overlay wrapper without the
/// Kotlin/Native XCFramework. SwiftPM resolves every declared binary target before compilation, so
/// a conditional import alone cannot provide this mode.
///
/// Off Apple platforms the package is the pure-Swift document core and its tests alone: every
/// other target imports CoreGraphics, CoreText, UIKit or AppKit, and a remote binary target cannot
/// be resolved there at all. The manifest is compiled for the host, so `os()` decides it. This is
/// what lets the Linux CI job run `swift test --filter RcNativePlayerCoreTests`, which otherwise
/// builds every test target in the package, not just the filtered one.
#if os(Linux) || os(Windows)
  let coreOnly = true
#else
  let coreOnly = false
#endif
let nativeOnly =
  coreOnly || ProcessInfo.processInfo.environment["RC_COMPOSE_PLAYER_NATIVE_ONLY"] == "1"

var products: [Product] = [
  .library(name: "RcPlayerAppleFonts", targets: ["RcPlayerAppleFonts"]),
  .library(name: "RcComposePlayerSwiftUI", targets: ["RcComposePlayerSwiftUI"]),
  .library(name: "RcNativePlayerCore", targets: ["RcNativePlayerCore"]),
  // Authoring `.rc` documents from Swift, in SwiftUI's shape: views, modifiers and stacks. Pure
  // Swift with no player dependency, so it builds on every platform, Linux included.
  .library(name: "RcCreation", targets: ["RcCreation"]),
  // Apple's counterparts of AndroidX's remote-foundation and remote-material3, on RcCreation:
  // system colours, symbols, icons and images; then HIG controls and WidgetKit-style widgets.
  .library(name: "RcCreationFoundation", targets: ["RcCreationFoundation"]),
  .library(name: "RcCreationAppleUI", targets: ["RcCreationAppleUI"]),
  // Typed host writes, `set(variable, to: value)`, on the players, for a host that authored its
  // document with RcCreation. Opt-in, so an app that only plays documents links no authoring code.
  .library(name: "RcCreationHost", targets: ["RcCreationHost"]),
  .library(name: "RcNativePlayerUIKit", targets: ["RcNativePlayerUIKit"]),
  // The AppKit renderer as a command-line tool: what the preview server's `swift-appkit` lane
  // spawns. Released as `rc-swift-render-macos-arm64.zip`; see docs/design/RC_SWIFT_RENDER.md.
  .executable(name: "rc-swift-render", targets: ["RcSwiftRender"]),
]
if !nativeOnly {
  products.insert(.library(name: "RcComposePlayer", targets: ["RcComposePlayer"]), at: 0)
}

// The XCFramework carries iosArm64, iosSimulatorArm64 and macosArm64 slices only, so the overlay
// depends on it only for iOS and macOS. Every other Apple platform (visionOS, tvOS, watchOS) builds
// the overlay against the native Swift player instead: `Sources/RcComposePlayerSwiftUI` guards
// every Kotlin code path with `#if canImport(RcComposePlayer)`. An unconditional dependency let
// those platforms resolve the package and then fail at link time.
var swiftUIDependencies: [Target.Dependency] = [
  "RcPlayerAppleFonts", "RcNativePlayerCore", "RcNativePlayerUIKit",
]
if !nativeOnly {
  swiftUIDependencies.insert(
    .target(name: "RcComposePlayer", condition: .when(platforms: [.iOS, .macOS])), at: 0)
}

// The host writes reach every player the build has: the native session everywhere, and the
// SwiftUI controller and UIKit player on Apple platforms. Its sources import the latter two only
// where they can be imported.
var creationHostDependencies: [Target.Dependency] = ["RcCreation", "RcNativePlayerCore"]
if !coreOnly {
  creationHostDependencies += ["RcComposePlayerSwiftUI", "RcNativePlayerUIKit"]
}

var targets: [Target] = [
  // Each shipping Apple target carries an App Store privacy manifest. `RcNativePlayerUIKit`
  // declares the system-boot-time reason because its AppKit host still reads
  // `ProcessInfo.systemUptime`; the fonts target uses no required-reason API.
  .target(name: "RcPlayerAppleFonts", resources: [.copy("PrivacyInfo.xcprivacy")]),
  .target(name: "RcComposePlayerSwiftUI", dependencies: swiftUIDependencies),
  .target(name: "RcNativePlayerCore"),
  // Writes through the generated bindings: every operation it emits is a `WireOperation`.
  .target(
    name: "RcCreation",  // lint-ok: target names
    dependencies: ["RcWireOperations", "RcSwiftRuntime"]),  // lint-ok: target names
  // The Swift runtime calls RcCreation makes to find a view's state (enum value witnesses,
  // pointer-auth stripping), in C because only clang authenticates them on arm64e.
  .target(name: "RcSwiftRuntime"),  // lint-ok: target names
  .target(name: "RcCreationFoundation", dependencies: ["RcCreation"]),
  .target(name: "RcCreationAppleUI", dependencies: ["RcCreation", "RcCreationFoundation"]),
  .target(name: "RcCreationHost", dependencies: creationHostDependencies),
  .testTarget(
    name: "RcCreationHostTests",
    dependencies: ["RcCreation", "RcCreationHost", "RcNativePlayerCore"]),
  .testTarget(
    name: "RcCreationAppleUITests",
    dependencies: [
      "RcCreation", "RcCreationFoundation", "RcCreationAppleUI", "RcWireOperations",
      "RcNativePlayerCore",
    ]
      + (coreOnly
        ? []
        : [
          .target(name: "RcNativePlayerUIKit", condition: .when(platforms: [.macOS]))
        ])),
  // Upstream AndroidX's per-operation Swift bindings, generated Foundation-free by `:rc-codegen`
  // (target `swift`) from the forked schema in `third_party/remote-generator`. Not a product of
  // its own yet; RcCreation writes through it and its tests hold it to the documents this
  // repository plays.
  .target(name: "RcWireOperations"),
  .testTarget(name: "RcWireOperationsTests", dependencies: ["RcWireOperations", "RcCreation"]),
  // Round trips: documents written by RcCreation, read back by the native document core.
  .testTarget(
    name: "RcCreationTests", dependencies: ["RcCreation", "RcWireOperations", "RcNativePlayerCore"]),
  .target(
    name: "RcNativePlayerUIKit",
    dependencies: ["RcNativePlayerCore", "RcPlayerAppleFonts"],
    resources: [.copy("PrivacyInfo.xcprivacy")]
  ),
  // macOS-only in practice: on every other platform its sources compile to a stub that exits 2, so
  // building the whole package for visionOS still succeeds.
  .executableTarget(
    name: "RcSwiftRender",
    dependencies: ["RcNativePlayerCore", "RcNativePlayerUIKit"]
  ),
  // The native player's tests. They depend only on the pure-Swift targets, so
  // `RC_COMPOSE_PLAYER_NATIVE_ONLY=1 swift test` runs them without resolving the binary target.
  // The document core's suite is its own target so it also runs on Linux.
  .testTarget(
    name: "RcNativePlayerCoreTests",
    dependencies: ["RcNativePlayerCore"],
    resources: [.copy("Fixtures")]
  ),
  // Documents the UIKit and overlay suites both build, written once. Test-only: no product
  // includes it.
  .target(
    name: "RcNativePlayerTestDocuments",
    dependencies: ["RcNativePlayerCore"],
    path: "Tests/RcNativePlayerTestDocuments"
  ),
  .testTarget(
    name: "RcNativePlayerUIKitTests",
    dependencies: [
      "RcNativePlayerCore", "RcNativePlayerUIKit", "RcPlayerAppleFonts",
      "RcNativePlayerTestDocuments",
    ],
    resources: [.copy("Fixtures")]
  ),
]
// The overlay's own tests drive its native-fallback controller, so they exist only in native-only
// mode: with the Kotlin binary target in the graph the overlay would need the framework resolved.
if nativeOnly {
  targets.append(
    .testTarget(
      name: "RcComposePlayerSwiftUITests",
      dependencies: [
        "RcComposePlayerSwiftUI", "RcNativePlayerCore", "RcNativePlayerUIKit",
        "RcNativePlayerTestDocuments",
      ],
      // Read from the checkout by path (the JVM test writes it there), not as a bundle resource.
      exclude: ["Fixtures"]
    ))
  // Views from a module without field metadata, as apps built with `-disable-reflection-metadata`
  // ship them. Its unsafe flag keeps it out of the released package.
  targets.append(
    .target(
      name: "RcCreationReflectionFreeViews",  // lint-ok: target names
      dependencies: ["RcCreation"],  // lint-ok: target names
      path: "Tests/RcCreationReflectionFreeViews",
      swiftSettings: [.unsafeFlags(["-Xfrontend", "-disable-reflection-metadata"])]))
  targets.first { $0.name == "RcCreationTests" }?.dependencies.append(  // lint-ok: target names
    "RcCreationReflectionFreeViews")  // lint-ok: target names
}
if coreOnly {
  let coreTargets: Set<String> = [
    "RcNativePlayerCore", "RcNativePlayerCoreTests", "RcCreation", "RcCreationTests",
    "RcCreationFoundation", "RcCreationAppleUI", "RcCreationAppleUITests",
    "RcCreationHost", "RcCreationHostTests",
    "RcWireOperations", "RcWireOperationsTests",
    "RcSwiftRuntime", "RcCreationReflectionFreeViews",  // lint-ok: target names
  ]
  products = products.filter {
    [
      "RcNativePlayerCore", "RcCreation", "RcCreationFoundation", "RcCreationAppleUI",
      "RcCreationHost",
    ].contains($0.name)
  }
  targets = targets.filter { coreTargets.contains($0.name) }
}
if !nativeOnly {
  targets.insert(
    .binaryTarget(
      name: "RcComposePlayer",
      url:
        "https://github.com/yschimke/rc-players/releases/download/v0.0.0/RcComposePlayer.xcframework.zip",
      // On `main` these two are the placeholder and a resolve fails loudly on the checksum rather
      // than fetching something unverified. On a bare `X.Y.Z` tag they are the real released
      // values, written by scripts/update-package-swift.sh. Check which you are looking at.
      checksum: "0000000000000000000000000000000000000000000000000000000000000000"
    ), at: 0)
}

// Every target compiles in the Swift 6 language mode: complete strict-concurrency checking, with
// data races as errors. Tools 6.0 defaults to it already; stating it keeps a later tools bump from
// changing the mode silently. It does not move the deployment floor above: the concurrency
// annotations the sources rely on all back-deploy to iOS 13 and macOS 12.
let package = Package(
  name: "RcComposePlayer",
  platforms: [.iOS(.v13), .macOS(.v12), .visionOS(.v1)],
  products: products,
  targets: targets,
  swiftLanguageModes: [.v6]
)
