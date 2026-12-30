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

    /// The edge of the view cuts the pixel it goes through; the picture itself starts on a whole one.
    @Test func aCropInAViewBetweenTwoPixelsIsCutOnlyByTheEdgeOfTheView() throws {
      let box = CGRect(x: 0, y: 0, width: 50, height: 50)
      let shareOfTheFirstPixel: CGFloat = 0.75
      let view = try NativeMacImageView(
        image: redPicture(.landscape), draw: drawCommand(.crop), alpha: 1)
      view.place(in: box)
      let context = try bitmapContext(width: 60, height: 60)
      context.translateBy(x: 1 - shareOfTheFirstPixel, y: 1 - shareOfTheFirstPixel)

      draw(view, in: context)

      // The picture is wider than the view, and as high: its last row of pixels is the view's 50th.
      let shownHeight = box.height - 1 + shareOfTheFirstPixel
      let alphaRounding: CGFloat = 1
      #expect(try abs(paintedArea(of: context) - box.width * shownHeight) <= alphaRounding)
    }

    /// In pixels; one that is half transparent counts as a half.
    private func paintedArea(of context: CGContext) throws -> CGFloat {
      let bytesPerPixel = context.bitsPerPixel / context.bitsPerComponent
      let alphaOffset = bytesPerPixel - 1
      let bytes = try #require(context.data).assumingMemoryBound(to: UInt8.self)
      let alphas = (0..<context.height).flatMap { row in
        (0..<context.width).map { column in
          bytes[row * context.bytesPerRow + column * bytesPerPixel + alphaOffset]
        }
      }
      return alphas.reduce(0) { $0 + CGFloat($1) } / CGFloat(UInt8.max)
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
