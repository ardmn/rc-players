import CoreGraphics
import Foundation
import ImageIO
import RcNativePlayerTestDocuments
import Testing

@testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

#if canImport(UIKit)
  import UIKit
#elseif canImport(AppKit)
  import AppKit
#endif

/// A bitmap the host loads is drawn whole at its own size, whatever size the document declares: a
/// writer that does not know a remote image's size declares a 1×1 placeholder, which the AndroidX
/// and Compose players replace with the loaded size. An embedded bitmap of another size than
/// declared stays an error.
@MainActor @Suite struct NativeLoadedImageSizeTests {
  /// How the document shows the bitmap.
  enum Drawing: CaseIterable { case imageLayout, drawBitmap }

  /// The loaded image: its left half red and its right half blue.
  private static let imageWidth = 40
  private static let imageHeight = 20
  /// The document and the box the image fills.
  private static let side = 80
  private static let bitmapID = 42
  private static let componentID = 2
  private static let canvasContentID = 3
  private static let strongChannel: UInt8 = 200
  private static let weakChannel: UInt8 = 60

  @Test(
    arguments: [NativeSwiftBitmapEncoding.url, NativeSwiftBitmapEncoding.file], Drawing.allCases)
  func aLoadedImageIsDrawnWholeOverItsPlaceholder(encoding: Int, drawing: Drawing) async throws {
    let image = try await rendered(
      Self.document(encoding: encoding, declared: (1, 1), drawing: drawing))
    try expectWholeImage(image)
  }

  /// The declared size need not be a placeholder: the Compose player draws whatever loads.
  @Test(arguments: Drawing.allCases)
  func aLoadedImageOfAnotherSizeIsDrawnWhole(drawing: Drawing) async throws {
    let image = try await rendered(
      Self.document(encoding: NativeSwiftBitmapEncoding.url, declared: (10, 10), drawing: drawing))
    try expectWholeImage(image)
  }

  @Test func anEmbeddedImageOfAnotherSizeIsRefused() async throws {
    let document = try Self.document(
      encoding: NativeSwiftBitmapEncoding.inline, declared: (1, 1), drawing: .imageLayout)
    await #expect(throws: (any Error).self) { try await rendered(document) }
  }

  // MARK: - The document

  private static func document(
    encoding: Int, declared: (width: Int, height: Int), drawing: Drawing
  ) throws -> Data {
    let wire = NativeTestWire()
    wire.header(width: side, height: side)
    let data =
      encoding == NativeSwiftBitmapEncoding.inline
      ? try png() : Data("https://images.invalid/speaker.png".utf8)
    wire.u8(NativeSwiftWireOpcode.dataBitmap).int(bitmapID)
      .int(NativeSwiftBitmapType.pngARGB8888 << NativeTestWire.highHalfShift | declared.width)
      .int(encoding << NativeTestWire.highHalfShift | declared.height).int(data.count)
    for byte in data { wire.u8(Int(byte)) }
    wire.beginRoot()
    switch drawing {
    case .imageLayout:
      wire.u8(NativeSwiftWireOpcode.layoutImage).int(componentID)
        .int(NativeTestWire.noAnimationID).int(bitmapID)
        .int(NativeSwiftImageScaleType.fillBounds).float(1)
      for opcode in [NativeSwiftWireOpcode.modifierWidth, NativeSwiftWireOpcode.modifierHeight] {
        wire.u8(opcode).int(NativeSwiftDimensionType.exact).float(Float(side))
      }
      wire.end(2)
    case .drawBitmap:
      wire.beginCanvas(id: componentID, side: Float(side), contentID: canvasContentID)
      wire.u8(NativeSwiftWireOpcode.drawBitmap).int(bitmapID)
      for edge in [0, 0, side, side] { wire.float(Float(edge)) }
      wire.int(NativeTestWire.noContentDescriptionID)
      wire.end(3)
    }
    return wire.data
  }

  private static func png() throws -> Data {
    let context = try bitmapContext(width: imageWidth, height: imageHeight)
    context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: imageWidth / 2, height: imageHeight))
    context.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
    context.fill(CGRect(x: imageWidth / 2, y: 0, width: imageWidth / 2, height: imageHeight))
    let data = NSMutableData()
    let destination = try #require(
      CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil))
    CGImageDestinationAddImage(destination, try #require(context.makeImage()), nil)
    try #require(CGImageDestinationFinalize(destination))
    return data as Data
  }

  private static func bitmapContext(width: Int, height: Int) throws -> CGContext {
    try #require(
      CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
  }

  // MARK: - Pixels

  /// Both halves of the image, each where the whole image puts it.
  private func expectWholeImage(_ image: CGImage) throws {
    let context = try Self.bitmapContext(width: Self.side, height: Self.side)
    context.draw(image, in: CGRect(x: 0, y: 0, width: Self.side, height: Self.side))
    let bytes = try #require(context.data).assumingMemoryBound(to: UInt8.self)
    func pixel(x: Int) -> (red: UInt8, blue: UInt8) {
      let offset = (Self.side / 2) * context.bytesPerRow + x * 4
      return (bytes[offset], bytes[offset + 2])
    }
    let left = pixel(x: Self.side / 4)
    #expect(left.red > Self.strongChannel && left.blue < Self.weakChannel, "left: \(left)")
    let right = pixel(x: Self.side * 3 / 4)
    #expect(right.blue > Self.strongChannel && right.red < Self.weakChannel, "right: \(right)")
  }

  #if canImport(UIKit)
    private final class Resolver: RemoteComposeNativeResourceResolving {
      let data: Data
      init(_ data: Data) { self.data = data }
      func resolve(_ request: RemoteComposeNativeResourceRequest) async throws -> Data { data }
    }

    private func rendered(_ document: Data) async throws -> CGImage {
      var failure: RemoteComposeNativePlayerError?
      let view = RemoteComposeNativePlayerView(
        data: document, resourceResolver: Resolver(try Self.png()), onError: { failure = $0 })
      try await waitUntil("the document opens") { !view.isOpeningDocument }
      if let failure { throw failure }
      view.frame = CGRect(x: 0, y: 0, width: Self.side, height: Self.side)
      view.layoutIfNeeded()
      let format = UIGraphicsImageRendererFormat()
      format.scale = 1
      let image = UIGraphicsImageRenderer(bounds: view.bounds, format: format).image {
        view.layer.render(in: $0.cgContext)
      }
      return try #require(image.cgImage)
    }
  #elseif canImport(AppKit)
    private func rendered(_ document: Data) async throws -> CGImage {
      let view = try NativeAppKitWindowController.makeView(
        data: document, resolvedImages: [Self.bitmapID: try Self.png()])
      let frame = NSRect(x: 0, y: 0, width: Self.side, height: Self.side)
      let window = NSWindow(
        contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      defer {
        window.contentView = nil
        window.close()
      }
      window.contentView = view
      view.frame = frame
      view.layoutSubtreeIfNeeded()
      let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
      view.cacheDisplay(in: view.bounds, to: bitmap)
      return try #require(bitmap.cgImage)
    }
  #endif
}
