#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Foundation
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @_spi(RemoteComposeController) @testable import RcNativePlayerUIKit

  /// A `DrawBitmapScaled` the AppKit renderer places by `NativeImageGeometry`, the UIKit
  /// renderer's rule, so a huge scale factor never traps converting to `Int`.
  @MainActor @Suite struct NativeAppKitCanvasOperandTests {
    /// The side of the square document and of the destination the bitmap is drawn into.
    static let documentSide = 100
    static let canvasID = 2
    static let canvasContentID = 3
    static let bitmapID = 90
    /// The containers the document opens: the root, the canvas and its content.
    static let openContainers = 3
    /// The bitmap drawn: 2:1, so fitting it scales one side by 2.
    static let bitmapWidth = 8
    static let bitmapHeight = 4

    /// Scale factors whose scaled bitmap size is past `Int.max` (about 9.2e18).
    nonisolated static let scaleFactorsPastAnInt: [Float] = [1e30, -1e30, 4e18, .infinity]

    /// A ``documentSide`` square whose canvas draws the whole bitmap into the whole canvas at a
    /// fixed `scaleFactor`.
    static func fixedScaleBitmap(scaleFactor: Float) throws -> Data {
      let wire = NativeTestWire()
      wire.header(width: documentSide, height: documentSide)
      wire.inlinePNG(
        id: bitmapID, try transparentPNG(width: bitmapWidth, height: bitmapHeight),
        width: bitmapWidth, height: bitmapHeight)
      wire.beginRoot()
      wire.beginCanvas(id: canvasID, side: Float(documentSide), contentID: canvasContentID)
      let side = Float(documentSide)
      wire.drawBitmapScaled(
        imageID: bitmapID, source: [0, 0, Float(bitmapWidth), Float(bitmapHeight)],
        destination: [0, 0, side, side], scaleType: NativeSwiftImageScaleType.fixed,
        scaleFactor: scaleFactor)
      wire.end(Self.openContainers)
      return wire.data
    }

    static func transparentPNG(width: Int, height: Int) throws -> Data {
      let bitsPerChannel = 8
      let rgbaChannels = 4
      let pixels = try #require(
        NSBitmapImageRep(
          bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
          bitsPerSample: bitsPerChannel, samplesPerPixel: rgbaChannels, hasAlpha: true,
          isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
      return try #require(pixels.representation(using: .png, properties: [:]))
    }

    @Test(arguments: scaleFactorsPastAnInt)
    func aFixedScaleBitmapPastAnIntRendersWithoutTrapping(_ scaleFactor: Float) throws {
      let document = try Self.fixedScaleBitmap(scaleFactor: scaleFactor)

      let frame = try NativeAppKitWindowController.renderFrame(data: document, executionLimits: .init())

      #expect(!frame.png.isEmpty, "scale factor \(scaleFactor)")
    }
  }
#endif
