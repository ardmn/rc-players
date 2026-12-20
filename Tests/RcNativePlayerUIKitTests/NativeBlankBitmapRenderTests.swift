#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Foundation
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// `createBitmap(width, height)` declares a bitmap with `ENCODING_EMPTY` and no bytes: a blank
  /// target a `DrawToBitmap` draws into and a `DrawBitmap` then shows
  /// (`canvas_draw_bitmap_and_offscreen` as AndroidX's writer rebuilt it).
  @MainActor @Suite struct NativeBlankBitmapRenderTests {
    private typealias Op = NativeSwiftWireOpcode
    private static let size = 64
    private static let bitmapID = 42
    private static let bitmapSide = 16
    private static let green = Int(Int32(bitPattern: 0xFF00_FF00))

    private static func document() -> Data {
      let wire = NativeTestWire()
      wire.header(width: size, height: size)
      wire.u8(Op.dataBitmap).int(bitmapID).int(bitmapSide)
        .int(NativeSwiftBitmapEncoding.empty << 16 | bitmapSide).int(0)
      wire.u8(Op.layoutRoot).int(1)
      wire.u8(Op.layoutContent).int(2)
      wire.u8(Op.layoutCanvas).int(3).int(-1)
      for opcode in [Op.modifierWidth, Op.modifierHeight] {
        wire.u8(opcode).int(NativeSwiftDimensionType.exact).float(Float(size))
      }
      wire.u8(Op.canvasOperations)
      // Erased to green on the redirect, then back to the canvas.
      wire.u8(Op.drawToBitmap).int(bitmapID).int(0).int(green)
      wire.u8(Op.drawToBitmap).int(0).int(0).int(0)
      wire.u8(Op.drawBitmapInt).int(bitmapID)
      for word in [0, 0, bitmapSide, bitmapSide, 0, 0, 32, 32, 0] { wire.int(word) }
      wire.u8(Op.containerEnd).u8(Op.containerEnd).u8(Op.containerEnd).u8(Op.containerEnd)
      return wire.data
    }

    @Test func aBlankBitmapIsDrawnIntoAndShown() throws {
      let png = try NativeAppKitWindowController.renderPNG(
        data: Self.document(), pixelWidth: Self.size, pixelHeight: Self.size, density: 1)
      let image = try #require(NSBitmapImageRep(data: png))
      func pixel(_ x: Int, _ y: Int) throws -> [CGFloat] {
        let color = try #require(image.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB))
        return [color.redComponent, color.greenComponent, color.blueComponent]
      }
      // (16, 16) is inside the 32-point destination, (48, 48) outside it.
      let inside = try pixel(16, 16)
      #expect(inside[0] < 0.125 && inside[1] > 0.875 && inside[2] < 0.125)
      let outside = try pixel(48, 48)
      #expect(!(outside[0] < 0.125 && outside[1] > 0.875 && outside[2] < 0.125))
    }
  }
#endif
