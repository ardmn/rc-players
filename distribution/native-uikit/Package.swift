// swift-tools-version:6.0
import PackageDescription

let package = Package(
  name: "RcNativePlayerUIKit",
  platforms: [.iOS(.v13), .macOS(.v12), .visionOS(.v1)],
  products: [
    .library(name: "RcPlayerAppleFonts", targets: ["RcPlayerAppleFonts"]),
    .library(name: "RcNativePlayerCore", targets: ["RcNativePlayerCore"]),
    .library(name: "RcNativePlayerUIKit", targets: ["RcNativePlayerUIKit"]),
  ],
  targets: [
    .target(name: "RcPlayerAppleFonts", resources: [.copy("PrivacyInfo.xcprivacy")]),
    .target(name: "RcNumerics"),
    .target(name: "RcNativePlayerCore", dependencies: ["RcNumerics"]),
    .target(
      name: "RcNativePlayerUIKit",
      dependencies: ["RcNativePlayerCore", "RcPlayerAppleFonts"],
      resources: [.copy("PrivacyInfo.xcprivacy")]
    ),
    .testTarget(
      name: "RcNativePlayerCoreTests",
      dependencies: ["RcNativePlayerCore", "RcNumerics"],
      resources: [.copy("Fixtures")]
    ),
    .testTarget(
      name: "RcNativePlayerUIKitTests",
      dependencies: ["RcNativePlayerCore", "RcNativePlayerUIKit"],
      resources: [.copy("Fixtures")]
    ),
  ],
  // The repository package's sources, in its Swift 6 language mode (complete strict concurrency).
  swiftLanguageModes: [.v6]
)
