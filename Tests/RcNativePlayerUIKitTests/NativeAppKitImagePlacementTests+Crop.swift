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
    @Test(arguments: [CGFloat(44), 45, 46, 90], [ImageScale.crop, .none])
    func aCutPictureKeepsItsSizeInATurnedParent(degrees: CGFloat, scale: ImageScale) throws {
      let side = Self.cropSide
      let larger = BitmapSize(width: 80, height: 80)

      let context = try drawn(larger, scale) { context, side in
        context.translateBy(x: side, y: 0)
        context.rotate(by: degrees * .pi / 180)
      }

      #expect(try abs(paintedArea(of: context) - side * side) <= 2 * side)
    }

    /// Nothing of these is cut: the edge of the picture is that of its box.
    @Test(
      arguments: [
        (scale: .crop, side: 80), (.crop, 50), (.none, 50),
      ] as [(scale: ImageScale, side: Int)])
    func aPictureAsLargeAsItsBoxIsSmoothedOnceInATurnedParent(
      picture: (scale: ImageScale, side: Int)
    ) throws {
      let side = Self.cropSide
      let bitmap = BitmapSize(width: picture.side, height: picture.side)

      let context = try drawn(bitmap, picture.scale) { context, side in
        context.translateBy(x: side, y: 0)
        context.rotate(by: .pi / 4)
      }

      // Smoothed twice, a pixel shows the square of its covered share. An edge at 45 degrees has a
      // pixel in each diagonal, every √2 of its length. It loses least where it covers 1/8 of one
      // diagonal's pixels and 7/8 of the next one's: share - share² is 7/64 in both.
      let leastLossOfAPoint = 2 * (7.0 / 64) / 2.0.squareRoot()
      let leastLossOfTwoSmoothings = 4 * side * leastLossOfAPoint
      #expect(try abs(paintedArea(of: context) - side * side) < leastLossOfTwoSmoothings / 2)
    }

    /// One axis stays level, and the box is a parallelogram of the same area.
    @Test(
      arguments: [CGSize(width: 0.5, height: 0), CGSize(width: 0, height: 0.5)],
      [ImageScale.crop, .none])
    func aCutPictureKeepsItsSizeInASlantedParent(slant: CGSize, scale: ImageScale) throws {
      let side = Self.cropSide
      let larger = BitmapSize(width: 80, height: 80)

      let context = try drawn(larger, scale) { context, _ in
        context.concatenate(
          CGAffineTransform(a: 1, b: slant.height, c: slant.width, d: 1, tx: 0, ty: 0))
      }

      #expect(try abs(paintedArea(of: context) - side * side) <= 2 * side)
    }

    /// A row through the middle goes from one cut to the other: a line between two sides of the square.
    @Test func aCropInATurnedParentHasASmoothCut() throws {
      let (side, angle) = (Self.cropSide, CGFloat.pi / 9)
      let context = try drawnCrop { context, side in
        context.translateBy(x: side / 2, y: 0)
        context.rotate(by: angle)
      }

      let rows = try paintedRows(of: context).filter { $0 > 0 }
      try #require(!rows.isEmpty)
      let middle = rows[rows.count / 2]

      // A cut on whole pixels is a fifth of a pixel off.
      let errorOfASmoothCut = 0.05
      #expect(abs(middle - side / cos(angle)) <= errorOfASmoothCut)
    }

    /// Quartz takes twice as long for a picture that ends between two pixels.
    @Test(arguments: [CGFloat(0.25), 0.5, 0.75])
    func aCropInABitmapFillsWholePixels(offset: CGFloat) throws {
      let context = try drawnCrop { context, _ in context.translateBy(x: offset, y: offset) }

      let rows = try paintedRows(of: context).filter { $0 > 0 }

      #expect(rows == Array(repeating: Self.cropSide, count: Int(Self.cropSide)))
    }

    /// The sine of a quarter turn or of a whole one is a last digit away from a whole number.
    @Test(arguments: [CGFloat(90), 180, 270, 360])
    func aCropTurnedByQuartersFillsWholePixels(degrees: CGFloat) throws {
      let offset = 0.25
      let context = try drawnCrop { context, side in
        context.translateBy(x: side + offset, y: side + offset)
        context.rotate(by: degrees * .pi / 180)
      }

      let rows = try paintedRows(of: context).filter { $0 > 0 }

      #expect(rows == Array(repeating: Self.cropSide, count: Int(Self.cropSide)))
    }

    /// Each edge of the room goes to the nearest pixel, so none reaches into the padding
    /// (ImageLayout.java:149-152 clips to the room).
    @Test(arguments: [
      (ImageScale.crop, CGFloat(1)), (.fillHeight, 1), (.none, 1), (.none, 3),
    ])
    func aPictureBetweenTwoPixelsStaysInItsRoom(scale: ImageScale, density: CGFloat) throws {
      let room = CGRect(x: 0.75, y: 0.75, width: 20.25, height: 20.25)
      let view = try NativeMacImageView(
        image: redPicture(.landscape), draw: drawCommand(scale), alpha: 1)
      view.place(in: CGRect(origin: .zero, size: room.size))
      let page = CGRect(x: 0, y: 0, width: 30 * density, height: 30 * density)
      let context = try bitmapContext(width: Int(page.width), height: Int(page.height))
      context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
      context.fill(page)
      context.scaleBy(x: density, y: density)
      context.translateBy(x: room.minX, y: room.minY)

      draw(view, in: context)

      let painted = try PlacementPixels(#require(context.makeImage()), edgeSmoothing: .none)
        .paintedBounds(pixelsPerPoint: 1)
      let start = (room.minX * density).rounded()
      let length = (room.maxX * density).rounded() - start
      // The bitmap counts its rows from the other end.
      let top = page.height - start - length
      #expect(painted == CGRect(x: start, y: top, width: length, height: length))
    }

    private static let cropSide: CGFloat = 50

    private func drawnCrop(_ place: (CGContext, CGFloat) -> Void) throws -> CGContext {
      try drawn(.landscape, .crop, place)
    }

    /// A square box of `cropSide` points, drawn into a bitmap that `place` has moved or turned.
    private func drawn(
      _ bitmap: BitmapSize, _ scale: ImageScale, _ place: (CGContext, CGFloat) -> Void
    ) throws -> CGContext {
      let side = Self.cropSide
      let view = try NativeMacImageView(
        image: redPicture(bitmap), draw: drawCommand(scale), alpha: 1)
      view.place(in: CGRect(x: 0, y: 0, width: side, height: side))
      let context = try bitmapContext(width: Int(2 * side), height: Int(2 * side))
      place(context, side)
      draw(view, in: context)
      return context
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
