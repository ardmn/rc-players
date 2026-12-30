#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Testing
  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// A crop, which the view paints itself.
  extension NativeAppKitImagePlacementTests {
    /// A crop cuts itself as it paints; its layer would cut it once more on the screen.
    @Test func aCropIsNotCutByItsLayer() throws {
      let view = try NativeMacImageView(
        image: try picture(.landscape), draw: drawCommand(.crop), alpha: 1)

      view.place(in: CGRect(x: 0, y: 0, width: 30, height: 30))

      #expect(view.layer?.contentsRect == CGRect(x: 0, y: 0, width: 1, height: 1))
    }

    /// The longer side is the one that ImageScaling.java:200-209 takes with the fractions of the box.
    @Test(arguments: [
      (BitmapSize(width: 60, height: 15), CGSize(width: 51.501, height: 12.875)),
      (BitmapSize(width: 15, height: 60), CGSize(width: 12.875, height: 51.501)),
      (BitmapSize(width: 100, height: 1), CGSize(width: 110.01, height: 1.1)),
      (BitmapSize(width: 1, height: 100), CGSize(width: 1.1, height: 110.01)),
      // So near to a whole length that a rounded one would choose the other side.
      (BitmapSize(width: 80, height: 1), CGSize(width: 100.000244140625, height: 1.25)),
      (BitmapSize(width: 60, height: 15), CGSize(width: 51.000244140625, height: 12.75)),
    ])
    func aCropFillsTheWholePixelsOfItsBox(bitmap: BitmapSize, box: CGSize) throws {
      let painted = try paintedSize(
        ofACropOf: bitmap, in: box, scaledBy: CGSize(width: 1, height: 1))

      #expect(painted == CGSize(width: Int(box.width), height: Int(box.height)))
    }

    @Test(arguments: [CGSize(width: 2, height: 1), CGSize(width: 3, height: 2)])
    func aCropFillsItsBoxAlsoWhereTheAxesHaveOtherScales(scales: CGSize) throws {
      let side: CGFloat = 50

      let painted = try paintedSize(
        ofACropOf: .landscape, in: CGSize(width: side, height: side), scaledBy: scales)

      #expect(painted == CGSize(width: side * scales.width, height: side * scales.height))
    }

    /// A turned square of 50 points keeps its area, but for its smooth edge.
    @Test(arguments: [CGFloat(44), 45, 46, 90])
    func aCropKeepsItsSizeInATurnedParent(degrees: CGFloat) throws {
      let side: CGFloat = 50
      let paper = Int(2 * side)
      let view = try NativeMacImageView(
        image: redPicture(.landscape), draw: drawCommand(.crop), alpha: 1)
      view.place(in: CGRect(x: 0, y: 0, width: side, height: side))
      let context = try bitmapContext(width: paper, height: paper)
      context.translateBy(x: side, y: 0)
      context.rotate(by: degrees * .pi / 180)

      draw(view, in: context)

      #expect(try abs(paintedArea(of: context) - side * side) <= 2 * side)
    }

    /// The picture starts where the view does, so no strip of the view stays empty.
    @Test func aCropInAViewBetweenTwoPixelsFillsTheView() throws {
      let box = CGRect(x: 0, y: 0, width: 50, height: 50)
      let shareOfTheFirstPixel: CGFloat = 0.75
      let view = try NativeMacImageView(
        image: redPicture(.landscape), draw: drawCommand(.crop), alpha: 1)
      view.place(in: box)
      let context = try bitmapContext(width: 60, height: 60)
      context.translateBy(x: 1 - shareOfTheFirstPixel, y: 1 - shareOfTheFirstPixel)

      draw(view, in: context)

      // Where the picture and the view end in one pixel, a share `s` of it is painted as `s * s`.
      let shareOfTheLastPixel = 1 - shareOfTheFirstPixel
      let expected = [shareOfTheLastPixel, 1, shareOfTheFirstPixel].map { $0 * $0 * box.width }
      let rows = try paintedRows(of: context).filter { $0 > 0 }
      try #require(rows.count == Int(box.height) + 1)
      let alphaRounding = box.width / 100
      for (row, share) in zip([rows[0], rows[1], rows[rows.count - 1]], expected) {
        #expect(abs(row - share) <= alphaRounding)
      }
    }

    /// In pixels; one that is half transparent counts as a half.
    private func paintedArea(of context: CGContext) throws -> CGFloat {
      try paintedRows(of: context).reduce(0, +)
    }

    /// The painted area of each row of pixels, from the top.
    private func paintedRows(of context: CGContext) throws -> [CGFloat] {
      let bytesPerPixel = context.bitsPerPixel / context.bitsPerComponent
      let alphaOffset = bytesPerPixel - 1
      let bytes = try #require(context.data).assumingMemoryBound(to: UInt8.self)
      return (0..<context.height).map { row in
        (0..<context.width).reduce(0) { area, column in
          let alpha = bytes[row * context.bytesPerRow + column * bytesPerPixel + alphaOffset]
          return area + CGFloat(alpha) / CGFloat(UInt8.max)
        }
      }
    }

    /// In pixels, of which a point has `scales` along each axis.
    private func paintedSize(
      ofACropOf bitmap: BitmapSize, in box: CGSize, scaledBy scales: CGSize
    ) throws -> CGSize? {
      let view = try NativeMacImageView(
        image: redPicture(bitmap), draw: drawCommand(.crop), alpha: 1)
      view.place(in: CGRect(origin: .zero, size: box))
      let context = try bitmapContext(
        width: Int((box.width * scales.width).rounded(.up)),
        height: Int((box.height * scales.height).rounded(.up)))
      context.scaleBy(x: scales.width, y: scales.height)

      draw(view, in: context)

      return try PlacementPixels(#require(context.makeImage()), edgeSmoothing: .none)
        .paintedBounds(pixelsPerPoint: 1)?.size
    }

    /// Made of pixels, as a decoded one: AppKit leaves out the last row of one drawn by a closure.
    private func redPicture(_ bitmap: BitmapSize) throws -> NSImage {
      let size = CGSize(width: bitmap.width, height: bitmap.height)
      let context = try bitmapContext(width: Int(bitmap.width), height: Int(bitmap.height))
      context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
      context.fill(CGRect(origin: .zero, size: size))
      return try NSImage(cgImage: #require(context.makeImage()), size: size)
    }

    private func bitmapContext(width: Int, height: Int) throws -> CGContext {
      try #require(
        CGContext(
          data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
          space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    }

    private func draw(_ view: NSView, in context: CGContext) {
      NSGraphicsContext.saveGraphicsState()
      defer { NSGraphicsContext.restoreGraphicsState() }
      NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
      view.draw(view.bounds)
    }
  }
#endif
