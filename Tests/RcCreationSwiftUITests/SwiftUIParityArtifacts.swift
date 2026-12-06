#if os(macOS) || os(iOS)
  import CoreGraphics
  import Foundation
  import ImageIO
  import RcNativePlayerUIKit
  import Testing
  import UniformTypeIdentifiers

  #if os(iOS)
    import UIKit
  #endif

  enum SwiftUIParityArtifacts {
    @available(iOS 16, macOS 13, *)
    @MainActor static func render(_ documentBytes: Data, size: CGSize) async throws
      -> CGImage
    {
      #if os(iOS)
        let view = RemoteComposeNativePlayerView(
          data: documentBytes, background: .transparent, compatibilityPolicy: .strict,
          resourceResolver: nil)
        view.overrideUserInterfaceStyle = .light
        view.frame = CGRect(x: 0, y: 0, width: size.width, height: size.height)
        let openingTimeoutSeconds = 10
        let readinessPollMilliseconds = 10
        let deadline = ContinuousClock.now + .seconds(openingTimeoutSeconds)
        while view.isOpeningDocument && ContinuousClock.now < deadline {
          try await Task.sleep(for: .milliseconds(readinessPollMilliseconds))
        }
        try #require(!view.isOpeningDocument)
        try #require(view.subviews.contains { $0.accessibilityIdentifier == "rc-native-document" })
        view.layoutIfNeeded()
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let image = UIGraphicsImageRenderer(bounds: view.bounds, format: format).image { context in
          view.layer.render(in: context.cgContext)
        }
        return try #require(image.cgImage)
      #else
        let png = try NativeAppKitWindowController.renderPNG(
          data: documentBytes, pixelWidth: Int(size.width), pixelHeight: Int(size.height),
          density: 1)
        let source = try #require(CGImageSourceCreateWithData(png as CFData, nil))
        return try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
      #endif
    }

    static func record(
      _ id: String, document: Data, reference: CGImage, rendered: CGImage
    ) throws {
      guard let directory = ProcessInfo.processInfo.environment["RC_SWIFTUI_PARITY_OUTPUT"]
      else { return }
      let root = URL(fileURLWithPath: directory, isDirectory: true)
      let source = try file(in: root, lane: "input", name: "\(id).rc")
      #if os(macOS)
        try document.write(to: source, options: .atomic)
        try writePNG(reference, to: file(in: root, lane: "apple-swiftui", name: "\(id).png"))
        let lane = "native-appkit"
      #else
        try #require(Data(contentsOf: source) == document)
        let lane = "native-uikit"
      #endif
      try writePNG(rendered, to: file(in: root, lane: lane, name: "\(id).png"))
    }

    private static func file(in root: URL, lane: String, name: String) throws -> URL {
      let directory = root.appendingPathComponent(lane, isDirectory: true)
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      return directory.appendingPathComponent(name)
    }

    private static func writePNG(_ image: CGImage, to url: URL) throws {
      let target = try #require(
        CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
      CGImageDestinationAddImage(target, image, nil)
      try #require(CGImageDestinationFinalize(target))
    }
  }
#endif
