#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import CoreGraphics
  import RcNativePlayerTestDocuments
  import Testing

  @Suite struct NativeAppKitInsetClipDrawnShapeTests {
    /// An area narrower than a pixel holds the pixel whose centre is in it.
    @Test(arguments: [(0.2, 0.6, [0.5]), (0.6, 1.8, [1.5]), (0.6, 0.8, [])])
    func thePixelsOfAnAreaAreTheOnesWhoseCentresAreInIt(
      left: Double, width: Double, centres: [Double]
    ) throws {
      let image = try #require(
        CGContext(
          data: nil, width: 2, height: 1, bitsPerComponent: 8, bytesPerRow: 8,
          space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage())
      let pixels = try DrawnPixels(image)

      let found = pixels.points(in: CGRect(x: left, y: 0, width: width, height: 1)) { _, _ in true }

      #expect(found.map { Double($0.x) } == centres)
    }
  }
#endif
