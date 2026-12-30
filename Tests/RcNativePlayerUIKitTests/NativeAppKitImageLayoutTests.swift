#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Foundation
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  @MainActor @Suite struct NativeAppKitImageLayoutTests {
    private static let bitmapWidth = 28
    private static let bitmapHeight = 12
    private static let frameWidth = 56
    private static let frameHeight = 40
    private static let inset = 12
    private static let minimumSolidChannel = 0.9
    private static let edgeSampleDivisor = 16

    @Test(arguments: [
      NativeSwiftImageScaleType.crop, NativeSwiftImageScaleType.fit,
      NativeSwiftImageScaleType.fillBounds,
    ])
    func imageLayoutScalesToItsWireMode(_ scaleType: Int) throws {
      let documentBytes = try document(scaleType: scaleType)
      let png = try NativeAppKitWindowController.renderPNG(
        data: documentBytes, pixelWidth: Self.frameWidth + 2 * Self.inset,
        pixelHeight: Self.frameHeight + 2 * Self.inset, density: 1)
      let rendered = try #require(NSBitmapImageRep(data: png))
      let left = Self.inset
      let top = Self.inset
      let middleY = top + Self.frameHeight / 2
      let fitted = scaleType == NativeSwiftImageScaleType.fit
      let cropped = scaleType == NativeSwiftImageScaleType.crop

      let topPixel = try pixel(in: rendered, x: left + Self.frameWidth / 2, y: top)
      #expect(topPixel.alphaComponent == (fitted ? 0 : 1))
      if !fitted { #expect(topPixel.redComponent > Self.minimumSolidChannel) }
      let edge = try pixel(in: rendered, x: left + 1, y: middleY)
      #expect(edge.alphaComponent == 1)
      #expect((cropped ? edge.redComponent : edge.blueComponent) > Self.minimumSolidChannel)
      let center = try pixel(in: rendered, x: left + Self.frameWidth / 2, y: middleY)
      #expect(center.redComponent > Self.minimumSolidChannel)
      let outside = try pixel(in: rendered, x: left - 1, y: middleY)
      #expect(outside.alphaComponent == 0)
    }

    @Test func resizingUpdatesCropInTheSameImageView() throws {
      let documentBytes = try document(
        scaleType: NativeSwiftImageScaleType.crop, fillsViewport: true)
      let player = try NativeAppKitWindowController.makeView(data: documentBytes)
      let frame = CGRect(x: 0, y: 0, width: Self.frameWidth, height: Self.frameHeight)
      let window = NSWindow(
        contentRect: frame, styleMask: .borderless, backing: .buffered, defer: true)
      window.isReleasedWhenClosed = false
      defer {
        window.contentView = nil
        window.close()
      }
      window.contentView = player
      player.layoutSubtreeIfNeeded()
      let imageView = try #require(firstImageView(in: player))
      let initialEdge = try leftEdge(of: player)
      #expect(initialEdge.redComponent > Self.minimumSolidChannel)

      // A wider frame reveals the horizontal edges as the crop moves to the vertical axis.
      window.setContentSize(CGSize(width: 2 * Self.frameWidth, height: Self.frameHeight))
      player.layoutSubtreeIfNeeded()
      #expect(firstImageView(in: player) === imageView)
      let widenedEdge = try leftEdge(of: player)
      #expect(widenedEdge.blueComponent > Self.minimumSolidChannel)
    }

    private func document(scaleType: Int, fillsViewport: Bool = false) throws -> Data {
      let bitmapID = 10
      let imageComponentID = 2
      let wire = NativeTestWire()
      let inset = fillsViewport ? 0 : Self.inset
      wire.header(width: Self.frameWidth + 2 * inset, height: Self.frameHeight + 2 * inset)
      wire.inlinePNG(
        id: bitmapID, try bitmapPNG(), width: Self.bitmapWidth, height: Self.bitmapHeight)
      wire.beginRoot()
      wire.u8(NativeSwiftWireOpcode.layoutImage).int(imageComponentID)
        .int(NativeTestWire.noAnimationID).int(bitmapID).int(scaleType).float(1)
      let type = fillsViewport ? NativeSwiftDimensionType.fill : NativeSwiftDimensionType.exact
      wire.u8(NativeSwiftWireOpcode.modifierWidth).int(type).float(Float(Self.frameWidth))
      wire.u8(NativeSwiftWireOpcode.modifierHeight).int(type).float(Float(Self.frameHeight))
      wire.u8(NativeSwiftWireOpcode.modifierOffset).float(Float(inset)).float(Float(inset))
      wire.end(2)
      return wire.data
    }

    private func bitmapPNG() throws -> Data {
      let context = try #require(
        CGContext(
          data: nil, width: Self.bitmapWidth, height: Self.bitmapHeight, bitsPerComponent: 8,
          bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
      // Stretch and fit show the blue edges. Crop in the target aspect ratio removes them.
      let edgeWidth = 4
      context.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
      context.fill(CGRect(x: 0, y: 0, width: Self.bitmapWidth, height: Self.bitmapHeight))
      context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
      context.fill(
        CGRect(
          x: edgeWidth, y: 0, width: Self.bitmapWidth - 2 * edgeWidth, height: Self.bitmapHeight))
      let bitmap = try #require(context.makeImage())
      return try #require(
        NSBitmapImageRep(cgImage: bitmap).representation(using: .png, properties: [:]))
    }

    private func pixel(in bitmap: NSBitmapImageRep, x: Int, y: Int) throws -> NSColor {
      try #require(bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB))
    }

    private func firstImageView(in view: NSView) -> NativeMacImageView? {
      if let imageView = view as? NativeMacImageView { return imageView }
      for child in view.subviews {
        if let imageView = firstImageView(in: child) { return imageView }
      }
      return nil
    }

    private func leftEdge(of view: NSView) throws -> NSColor {
      let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
      view.cacheDisplay(in: view.bounds, to: bitmap)
      let x = bitmap.pixelsWide / Self.edgeSampleDivisor
      return try pixel(in: bitmap, x: x, y: bitmap.pixelsHigh / 2)
    }
  }
#endif
