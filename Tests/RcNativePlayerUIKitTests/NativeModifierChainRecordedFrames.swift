import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import RcNativePlayerCore

/// Our own frame of every chain check (each cell, and on UIKit its right-to-left checks), recorded
/// per platform by
/// `scripts/modifier-chain-androidx-goldens/record_frames.py`: the AndroidX comparison tolerates
/// antialiasing, so this exact match is what catches any repaint, and a re-record shows in the diff.
enum ChainRecordedFrames {
  #if canImport(UIKit)
    static let platform = "uikit"
  #else
    static let platform = "appkit"
  #endif

  /// The command that re-records this platform's frames, run from the package root.
  static let reRecordCommand =
    "scripts/modifier-chain-androidx-goldens/record_frames.py \(platform)"
    + (platform == "uikit" ? " --device <simulator udid>" : "")

  /// The recorded frame `name`, or nil when none is recorded.
  static func recorded(_ name: String) throws -> RGBAImage? {
    let names = try ChainGoldenNames.shared.get()
    let path = "\(names.framesDirectory)/\(platform)/\(name)\(names.pngSuffix)"
    guard (try? NativeTestFixtures.url(path)) != nil else { return nil }

    return try RGBAImage(ChainGoldenManifest.decodePNG(NativeTestFixtures.data(path)))
  }

  /// Why `frame` is not `recorded` byte for byte, or nil when it is.
  static func difference(of frame: RGBAImage, from recorded: RGBAImage?) -> String? {
    guard let recorded else { return "no frame is recorded" }
    guard recorded.width == frame.width, recorded.height == frame.height else {
      let recordedSize = "\(recorded.width)×\(recorded.height)"
      return "the frame is \(frame.width)×\(frame.height), recorded \(recordedSize)"
    }

    let pixelCount = frame.width * frame.height
    let changed = (0..<pixelCount).count { pixel in
      let channels = pixel * RGBAImage.bytesPerPixel..<(pixel + 1) * RGBAImage.bytesPerPixel
      return frame.bytes[channels] != recorded.bytes[channels]
    }
    return changed == 0 ? nil : "\(changed) of \(pixelCount) pixels changed"
  }

  /// Writes `image` as a PNG at `url`.
  static func writePNG(_ image: CGImage, to url: URL) throws {
    let destination = try #require(
      CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, nil)
    try #require(CGImageDestinationFinalize(destination))
  }
}

/// Writes every check's frame to the directory named by `recordFramesVariable`; only
/// `record_frames.py` runs it.
@MainActor @Suite struct ChainFrameRecorder {
  nonisolated static let directory = (try? ChainGoldenNames.shared.get()).flatMap {
    ProcessInfo.processInfo.environment[$0.recordFramesVariable]
  }

  @Test(.enabled(if: directory != nil))
  func recordEveryFrame() throws {
    let base = URL(fileURLWithPath: try #require(Self.directory))
    let suffix = try ChainGoldenNames.shared.get().pngSuffix
    try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    for check in ChainCheck.onThisPlatform {
      try ChainRecordedFrames.writePNG(
        ModifierChainPixels.frame(check), to: base.appendingPathComponent("\(check.name)\(suffix)"))
    }
  }
}
