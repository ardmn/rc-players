#if canImport(SwiftUI) && (os(iOS) || os(macOS))
  import Foundation
  import ImageIO
  import RcCreation
  import RcNativePlayerUIKit
  import SwiftUI
  import Testing
  import UniformTypeIdentifiers

  #if os(iOS)
    import UIKit
  #endif

  /// Each fixture, rendered by SwiftUI and, from the bytes RcCreation writes for the same code, by
  /// this platform's native player: every colour must land where SwiftUI painted it.
  @MainActor
  @Suite struct SwiftUILayoutParityTests {
    /// One pixel at the fixtures' 2x: antialiasing may move an edge by one pixel.
    static let edgeTolerancePoints: CGFloat = 0.5
    /// How much less of a colour's bounds a renderer may paint than SwiftUI: a pixel's border.
    static let coverageTolerance = 0.05
    /// Fixtures whose stack writes a gap as a member's padding on one edge. The native players drop
    /// a one-edge padding from the box's size (AndroidX View and CMP keep it): a player fix, tracked
    /// separately.
    static let oneEdgePaddingFixtures: Set = [
      "hstack-spacer-no-automatic-gap", "vstack-spacer-no-automatic-gap",
      "vstack-flexible-member-automatic-spacing",
    ]

    @available(iOS 16, macOS 13, *)
    @Test(arguments: ParityFixture.stacks)
    func nativePlayerPaintsWhereSwiftUIPaints(_ fixture: ParityFixture) async throws {
      let document = try fixture.remote().encodedData()
      let reference = try ParityRendering.swiftUI(fixture)
      let rendered = try await ParityRendering.native(document, fixture: fixture)
      try ParityArtifacts.record(
        fixture, document: document, reference: reference, rendered: rendered)

      let expected = ParityGeometry(reference, pointWidth: fixture.width)
      #expect(!expected.regions.isEmpty)
      let mismatch = ParityGeometry(rendered, pointWidth: fixture.width).mismatch(
        from: expected, tolerance: Self.edgeTolerancePoints,
        coverageTolerance: Self.coverageTolerance)
      if Self.oneEdgePaddingFixtures.contains(fixture.name) {
        withKnownIssue("the native players drop a one-edge padding from the box's size") {
          #expect(mismatch == nil, "\(fixture.name): \(mismatch ?? "")")
        }
      } else {
        #expect(mismatch == nil, "\(fixture.name): \(mismatch ?? "")")
      }
    }
  }

  enum ParityRendering {
    /// SwiftUI's own rendering of the fixture's view, centred in the fixture's size as a hosting
    /// view centres its root view.
    @available(iOS 16, macOS 13, *)
    @MainActor static func swiftUI(_ fixture: ParityFixture) throws -> CGImage {
      let renderer = ImageRenderer(
        content: fixture.swiftUI().frame(width: fixture.width, height: fixture.height))
      renderer.scale = ParityFixture.displayScale
      renderer.isOpaque = false
      return try #require(renderer.cgImage)
    }

    /// The document's bytes rendered by the native player at the fixture's size and scale.
    @available(iOS 16, macOS 13, *)
    @MainActor static func native(_ document: Data, fixture: ParityFixture) async throws -> CGImage
    {
      #if os(iOS)
        let view = RemoteComposeNativePlayerView(
          data: document, background: .transparent, compatibilityPolicy: .strict,
          resourceResolver: nil)
        view.overrideUserInterfaceStyle = .light
        view.frame = CGRect(x: 0, y: 0, width: fixture.width, height: fixture.height)
        let deadline = ContinuousClock.now + .seconds(openingTimeoutSeconds)
        while view.isOpeningDocument && ContinuousClock.now < deadline {
          try await Task.sleep(for: .milliseconds(openingPollMilliseconds))
        }
        try #require(!view.isOpeningDocument)
        view.layoutIfNeeded()
        let format = UIGraphicsImageRendererFormat()
        format.scale = ParityFixture.displayScale
        format.opaque = false
        let image = UIGraphicsImageRenderer(bounds: view.bounds, format: format).image { context in
          view.layer.render(in: context.cgContext)
        }
        return try #require(image.cgImage)
      #else
        let png = try NativeAppKitWindowController.renderPNG(data: document)
        let source = try #require(CGImageSourceCreateWithData(png as CFData, nil))
        return try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
      #endif
    }

    /// How long the UIKit player may take to open a fixture, and how often it is checked.
    static let openingTimeoutSeconds = 10
    static let openingPollMilliseconds = 10
  }

  /// Writes each fixture's bytes and captures under `RC_SWIFTUI_PARITY_OUTPUT`, for
  /// `scripts/check-swiftui-render-parity.py` to render on the other players and compare.
  enum ParityArtifacts {
    /// The directory the script reads each fixture's bytes and manifest entry from.
    static let inputLane = "input"

    static func record(
      _ fixture: ParityFixture, document: Data, reference: CGImage, rendered: CGImage
    ) throws {
      guard let directory = ProcessInfo.processInfo.environment["RC_SWIFTUI_PARITY_OUTPUT"]
      else { return }
      let root = URL(fileURLWithPath: directory, isDirectory: true)
      #if os(iOS)
        let (referenceLane, nativeLane) = ("apple-swiftui-ios", "native-uikit")
      #else
        let (referenceLane, nativeLane) = ("apple-swiftui-macos", "native-appkit")
      #endif
      let source = try file(in: root, lane: inputLane, name: "\(fixture.name).rc")
      if let written = try? Data(contentsOf: source) {
        // Both platforms author the same fixture: the players must all read one set of bytes.
        try #require(written == document, "\(fixture.name) authored different bytes")
      } else {
        try document.write(to: source, options: .atomic)
      }
      let entry: [String: Any] = [
        "id": fixture.name,
        "width": Int(fixture.width * ParityFixture.displayScale),
        "height": Int(fixture.height * ParityFixture.displayScale),
        "density": ParityFixture.displayScale,
      ]
      try JSONSerialization.data(withJSONObject: entry, options: .sortedKeys)
        .write(to: file(in: root, lane: inputLane, name: "\(fixture.name).json"), options: .atomic)
      try writePNG(reference, to: file(in: root, lane: referenceLane, name: "\(fixture.name).png"))
      try writePNG(rendered, to: file(in: root, lane: nativeLane, name: "\(fixture.name).png"))
    }

    private static func file(in root: URL, lane: String, name: String) throws -> URL {
      let directory = root.appendingPathComponent(lane, isDirectory: true)
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      return directory.appendingPathComponent(name)
    }

    /// Writes `image` as 8-bit sRGB, the colour space the comparison script reads colours in: a
    /// capture in a wider space would move the palette colours' channel values.
    private static func writePNG(_ image: CGImage, to url: URL) throws {
      let sRGB = try #require(CGColorSpace(name: CGColorSpace.sRGB))
      let context = try #require(
        CGContext(
          data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
          bytesPerRow: image.width * 4, space: sRGB,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
      context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
      let target = try #require(
        CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
      let converted = try #require(context.makeImage())
      CGImageDestinationAddImage(target, converted, nil)
      try #require(CGImageDestinationFinalize(target))
    }
  }
#endif
