import CoreGraphics
import Foundation
import Testing

@testable import RcNativePlayerUIKit

@Suite struct NativeTexturePolicyTests {
  @Test func texturePolicy() {
    // The shader matrix a title card carries: an 8x8 bitmap scaled 21.5x and offset -10.6.
    let titleCard = NativeTexturePolicy.transform(
      [21.5, 0, 0, 0, 21.5, -10.6, 0, 0, 1])
    #expect(titleCard.a == 21.5 && titleCard.d == 21.5)
    #expect(titleCard.tx == 0 && abs(titleCard.ty + 10.6) < 0.001)
    #expect(titleCard.b == 0 && titleCard.c == 0)

    // The 3x3 layout is [scaleX, skewX, translateX, skewY, scaleY, translateY, …], which is not
    // CGAffineTransform's argument order — a skew/translate pair catches a transposed mapping.
    let skewed = NativeTexturePolicy.transform([2, 1, 3, 4, 5, 6, 0, 0, 1])
    #expect(skewed.a == 2 && skewed.b == 4)
    #expect(skewed.c == 1 && skewed.d == 5)
    #expect(skewed.tx == 3 && skewed.ty == 6)

    #expect(NativeTexturePolicy.transform(nil) == .identity)
    #expect(NativeTexturePolicy.transform([]) == .identity)
    #expect(NativeTexturePolicy.transform([1, 2, 3]) == .identity)

    #expect(
      NativeTexturePolicy.mirrors(tileModeX: 2, tileModeY: 0) == (x: true, y: false))
    #expect(
      NativeTexturePolicy.mirrors(tileModeX: 1, tileModeY: 2) == (x: false, y: true))
    #expect(
      NativeTexturePolicy.mirrors(tileModeX: 0, tileModeY: 0) == (x: false, y: false))
    #expect(NativeTexturePolicy.isDecal(3))
    #expect(!NativeTexturePolicy.isDecal(0))
    #expect(!NativeTexturePolicy.isDecal(1))
    #expect(!NativeTexturePolicy.isDecal(2))

    // Filter quality: AndroidX's 0..3, and bilinear for a paint that never named one or named an
    // unknown level, as both reference players do.
    #expect(NativeTexturePolicy.interpolationQuality(forFilterQuality: 0) == CGInterpolationQuality.none)
    #expect(NativeTexturePolicy.interpolationQuality(forFilterQuality: 1) == .low)
    #expect(NativeTexturePolicy.interpolationQuality(forFilterQuality: 2) == .medium)
    #expect(NativeTexturePolicy.interpolationQuality(forFilterQuality: 3) == .high)
    #expect(NativeTexturePolicy.interpolationQuality(forFilterQuality: nil) == .low)
    #expect(NativeTexturePolicy.interpolationQuality(forFilterQuality: 9) == .low)
  }

  /// The pattern must land where the clipped path is, under a scaled CTM.
  ///
  /// A `CGPattern` matrix is device-space and ignores the CTM, so the policy premultiplies the
  /// shader's user-space matrix by the CTM. Without that the tile would be off by the document's
  /// density, which is exactly the class of bug this file exists to catch.
  @Test func patternLandsInUserSpace() {
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let context = CGContext(
      data: nil, width: 80, height: 80, bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let image = makeImage()
    context.scaleBy(x: 2, y: 2)
    context.clip(to: CGRect(x: 0, y: 0, width: 40, height: 40))
    NativeTexturePolicy.paint(
      image: image, transform: CGAffineTransform(scaleX: 10, y: 10),
      tileModeX: 0, tileModeY: 0, in: context)

    let data = context.data!.assumingMemoryBound(to: UInt8.self)
    func pixel(_ x: Int, _ y: Int) -> (UInt8, UInt8, UInt8) {
      let index = (y * 80 + x) * 4
      return (data[index], data[index + 1], data[index + 2])
    }
    // The CTM is 2 and the shader scale 10, so one bitmap pixel covers 20 device pixels. This
    // context is y-up (the UIKit context is flipped), so the bitmap's first row lands at the
    // bottom: red/green at the bottom, blue/white at the top.
    #expect(pixel(10, 10) == (255, 0, 0), "bottom-left of the tile was \(pixel(10, 10))")
    #expect(pixel(30, 10) == (0, 255, 0), "bottom-right of the tile was \(pixel(30, 10))")
    #expect(pixel(10, 70) == (0, 0, 255), "top-left of the tile was \(pixel(10, 70))")
    #expect(pixel(30, 70) == (255, 255, 255), "top-right of the tile was \(pixel(30, 70))")

    // A translated shader moves the tile in user space, not device space. Decal keeps the area
    // outside the bitmap transparent, so the tile's new origin is unambiguous.
    let shifted = CGContext(
      data: nil, width: 80, height: 20, bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    shifted.scaleBy(x: 2, y: 2)
    shifted.clip(to: CGRect(x: 0, y: 0, width: 40, height: 10))
    var transform = CGAffineTransform(scaleX: 10, y: 10)
    transform = transform.translatedBy(x: 2, y: 0)
    NativeTexturePolicy.paint(
      image: image, transform: transform, tileModeX: 3, tileModeY: 3, in: shifted)
    let shiftedData = shifted.data!.assumingMemoryBound(to: UInt8.self)
    func shiftedPixel(_ x: Int, _ y: Int) -> (UInt8, UInt8, UInt8) {
      let index = (y * 80 + x) * 4
      return (shiftedData[index], shiftedData[index + 1], shiftedData[index + 2])
    }
    // Two bitmap pixels in is 20 user points in, which is 40 device pixels: the first bitmap pixel
    // starts there, so 30 device is still transparent and 50 device is the bitmap's first column.
    #expect(shiftedPixel(30, 10) == (0, 0, 0), "unexpected paint at \(shiftedPixel(30, 10))")
    #expect(shiftedPixel(50, 10) == (0, 0, 255), "shifted tile was \(shiftedPixel(50, 10))")
  }

  /// A shader matrix, labelled for the test report.
  struct ShaderMatrix: CustomTestStringConvertible, Sendable {
    let label: String
    let transform: CGAffineTransform
    var testDescription: String { label }
  }

  /// Matrices with an entry a matrix expression overflowed to infinity or NaN: they map the bitmap
  /// nowhere, as a singular one does.
  static let nonFiniteShaderMatrices = [
    ShaderMatrix(label: "NaN x scale", transform: CGAffineTransform(scaleX: .nan, y: 1)),
    ShaderMatrix(
      label: "infinite x offset", transform: CGAffineTransform(translationX: .infinity, y: 0)),
  ]

  /// A scale whose inverse maps one canvas pixel past `Int.max` (about 9.2e18) bitmap widths.
  static let nearlySingularScale: CGFloat = 1e-30
  /// A small x scale, so the far offset beside it is mapped through a nearly singular inverse too.
  static let smallScale: CGFloat = 1e-20
  /// An offset past `Int.max` bitmap widths.
  static let farOffset: CGFloat = -1e30

  /// Finite matrices that map the clip past any `Int` tile index: a nearly singular scale, and a far
  /// offset with and without a small scale.
  static let extremeShaderMatrices = [
    ShaderMatrix(
      label: "\(nearlySingularScale) scale",
      transform: CGAffineTransform(scaleX: nearlySingularScale, y: nearlySingularScale)),
    ShaderMatrix(
      label: "\(smallScale) x scale, \(farOffset) x offset",
      transform: CGAffineTransform(a: smallScale, b: 0, c: 0, d: 1, tx: farOffset, ty: 0)),
    ShaderMatrix(
      label: "\(farOffset) offset",
      transform: CGAffineTransform(translationX: farOffset, y: farOffset)),
  ]

  /// The side of the canvas the matrix tests paint; any small canvas has a clip to tile.
  static let canvasSide = 8

  /// The tile modes whose ranges are computed differently: tiled, and the bitmap's own area only.
  static let tileModes = [NativeGradientTiling.mirror, NativeGradientTiling.decal]

  @Test(arguments: nonFiniteShaderMatrices, tileModes)
  func aNonFiniteShaderMatrixPaintsNothing(_ matrix: ShaderMatrix, tileMode: Int) throws {
    let canvas = try #require(Self.transparentCanvas(side: Self.canvasSide))

    NativeTexturePolicy.paint(
      image: makeImage(), transform: matrix.transform, tileModeX: tileMode, tileModeY: tileMode,
      in: canvas)

    #expect(try Self.isTransparent(canvas))
  }

  /// The tile range stays in floating point until it is known to be small: `Int(_:)` traps past
  /// `Int`'s range, which would end the app rather than the frame.
  @Test(arguments: extremeShaderMatrices, tileModes)
  func anExtremeShaderMatrixPaintsWithoutTrapping(_ matrix: ShaderMatrix, tileMode: Int) throws {
    let canvas = try #require(Self.transparentCanvas(side: Self.canvasSide))

    NativeTexturePolicy.paint(
      image: makeImage(), transform: matrix.transform, tileModeX: tileMode, tileModeY: tileMode,
      in: canvas)

    #expect(canvas.makeImage() != nil, "painting returned")
  }

  /// An offset past `Int32` bitmap widths but well inside `Int`, and a whole number of tiles.
  static let farOffsetInsideAnInt: CGFloat = -1e12

  @Test func aFarOffsetInsideAnIntStillTiles() throws {
    let canvas = try #require(Self.transparentCanvas(side: Self.canvasSide))
    let farShift = CGAffineTransform(
      translationX: Self.farOffsetInsideAnInt, y: Self.farOffsetInsideAnInt)

    NativeTexturePolicy.paint(
      image: makeImage(), transform: farShift, tileModeX: NativeGradientTiling.repeated,
      tileModeY: NativeGradientTiling.repeated, in: canvas)

    #expect(try !Self.isTransparent(canvas))
  }

  /// Bits per RGBA channel of the test canvases.
  static let bitsPerChannel = 8

  private static func transparentCanvas(side: Int) -> CGContext? {
    CGContext(
      data: nil, width: side, height: side, bitsPerComponent: Self.bitsPerChannel, bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
  }

  /// Whether every pixel of `canvas`, an RGBA canvas, is still fully transparent.
  private static func isTransparent(_ canvas: CGContext) throws -> Bool {
    let pixels = try #require(canvas.data).assumingMemoryBound(to: UInt8.self)
    let byteCount = canvas.bytesPerRow * canvas.height
    return UnsafeBufferPointer(start: pixels, count: byteCount).allSatisfy { $0 == 0 }
  }

  private func makeImage() -> CGImage {
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    // Row 0 is the top row: red, green. Row 1 is the bottom row: blue, white.
    let pixels: [UInt8] = [
      255, 0, 0, 255, 0, 255, 0, 255,
      0, 0, 255, 255, 255, 255, 255, 255,
    ]
    let provider = CGDataProvider(data: Data(pixels) as CFData)!
    return CGImage(
      width: 2, height: 2, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 8,
      space: colorSpace,
      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
      provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
  }
}
