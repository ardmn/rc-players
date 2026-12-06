#if os(macOS) || os(iOS)
  import CoreGraphics
  import Foundation
  import ImageIO
  import Testing
  import UniformTypeIdentifiers

  enum SwiftUIParityArtifacts {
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
