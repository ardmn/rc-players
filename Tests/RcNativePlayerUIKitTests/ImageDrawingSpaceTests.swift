#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Testing

  @testable import RcNativePlayerUIKit

  /// Every scale type with every kind of picture and of box, in everything a view is drawn into.
  @MainActor @Suite(.serialized) struct ImageDrawingSpaceTests {
    @Test(arguments: Scene.all, [ImageDrawingOutput.files, [.layer]])
    func everyOutputHasThePictureOnAndroidXsPixels(
      scene: Scene, outputs: [ImageDrawingOutput]
    ) throws {
      let player = try NativeAppKitWindowController.makeView(
        data: ImagePlacementDocument.data(scene.image))

      let differences = try PlacementWindow.showing(player) {
        try outputs.compactMap { output -> String? in
          let place = scene.place(in: output)
          if output == .pdf, place.visiblePicture == nil { return nil }
          return try Self.difference(of: output.pixels(of: player), from: place)
            .map { "\(output.testDescription): \($0)" }
        }
      }

      #expect(differences == [])
    }

    /// A page has no pixel that a picture could be less than: it keeps its own fraction of a point.
    @Test(
      arguments: [
        (.fit, BitmapSize(width: 100, height: 1), CGRect(x: 0, y: 9.95, width: 10, height: 0.1)),
        (.inside, BitmapSize(width: 100, height: 3), CGRect(x: 0, y: 9.85, width: 10, height: 0.3)),
        (.fit, BitmapSize(width: 4, height: 200), CGRect(x: 4.8, y: 0, width: 0.4, height: 20)),
      ] as [(ImageScale, BitmapSize, CGRect)])
    func aPageHasAPictureThatIsThinnerThanAPoint(
      scale: ImageScale, bitmap: BitmapSize, placeInBox: CGRect
    ) throws {
      let box = CGRect(x: 20, y: 20, width: 10, height: 20)
      let boxWithRoomAround = box.insetBy(dx: -1, dy: -1)
      let page = try ImageViewPage(.init(box: box, bitmap: bitmap, scale: scale))

      let painted = try PlacementWindow.showing(page.view) {
        try ImageDrawingOutput.pixels(
          ofPDF: page.view.dataWithPDF(inside: boxWithRoomAround),
          pixelsPerPoint: Self.pixelsPerPointOfFinePrinter)
      }.paintedBounds(pixelsPerPoint: CGFloat(Self.pixelsPerPointOfFinePrinter))

      let expected = placeInBox.offsetBy(
        dx: box.minX - boxWithRoomAround.minX, dy: box.minY - boxWithRoomAround.minY)
      let farthestEdge = try #require(painted).farthestEdge(from: expected)
      #expect(farthestEdge <= Self.pixelOfFinePrinter, "\(farthestEdge)")
    }

    /// The comparison itself: a picture drawn at its place is accepted, one a pixel lower is not.
    @Test(arguments: Scene.all, [1, 2])
    func onlyThePictureInItsPlaceIsAccepted(scene: Scene, pixelsPerPoint: Int) throws {
      let place = scene.place(pixelsPerPoint: pixelsPerPoint)
      var lower = place
      lower.picture.origin.y += 1

      let inPlace = try Self.page(of: place, pixelsPerPoint: pixelsPerPoint)
      let onePixelLower = try Self.page(of: lower, pixelsPerPoint: pixelsPerPoint)

      #expect(Self.difference(of: inPlace, from: place) == nil)
      // A box that cuts the picture, or its pixel, hides the step or leaves it within the tolerance.
      if let visible = place.visiblePicture, visible == place.picture, Self.isOnWholePixels(visible)
      {
        #expect(Self.difference(of: onePixelLower, from: place) != nil)
      }
    }

    private static func page(of place: ImagePlace, pixelsPerPoint: Int) throws -> PlacementPixels {
      let side = ImagePlacementDocument.side * pixelsPerPoint
      let bitmap = try PlacementBitmap.image(place.bitmap)
      func fromBottom(_ rectangle: CGRect) -> CGRect {
        CGRect(
          x: rectangle.minX, y: CGFloat(side) - rectangle.maxY, width: rectangle.width,
          height: rectangle.height)
      }
      return try PlacementPixels(width: side, height: side) {
        $0.clip(to: fromBottom(place.box))
        guard !place.picture.isEmpty else { return }
        $0.draw(bitmap, in: fromBottom(place.picture))
      }
    }

    /// How the edges and the parts of the painted picture differ from `place`, which is in pixels;
    /// nil when they do not.
    private static func difference(
      of page: PlacementPixels, from place: ImagePlace
    ) -> String? {
      let painted = page.paintedBounds(pixelsPerPoint: 1)
      guard let expected = place.visiblePicture else {
        return painted.map { "\($0) is painted, expected nothing" }
      }
      guard let painted else { return "nothing is painted, expected \(expected)" }

      let isWhole = isOnWholePixels(expected)
      let excess = isWhole ? channelRounding : pixelTheBoxEndsIn
      let lack = isWhole ? palenessOfMixedColours : pixelTheBoxEndsIn
      guard expected.insetBy(dx: -excess, dy: -excess).contains(painted),
        painted.insetBy(dx: -lack, dy: -lack).contains(expected)
      else {
        return "\(painted) is painted, expected \(expected)"
      }
      let part = page.pixelsOfPart(of: place, pixelsPerPoint: 1, tolerance: excess)
      return part.wrong == 0 ? nil : "wrong part of the picture: \(part.wrong) px"
    }

    private static func isOnWholePixels(_ rectangle: CGRect) -> Bool {
      rectangle == rectangle.integral
    }

    /// Every edge of the thin pictures is on one of its pixels.
    private static let pixelsPerPointOfFinePrinter = 40
    /// In points.
    private static let pixelOfFinePrinter = 1 / CGFloat(pixelsPerPointOfFinePrinter)

    /// The part of a pixel that four of a channel's 255 steps stand for.
    private static let channelRounding: CGFloat = 4 / 255
    /// An edge is measured by the channel that a colour lacks. Where a pixel mixes the colours of a
    /// reduced picture, half of it can be there: green, twice magenta and yellow.
    private static let palenessOfMixedColours: CGFloat = 0.5 + channelRounding
    /// A box that ends within a pixel: one output paints the share of it that is covered, another
    /// the whole pixel.
    private static let pixelTheBoxEndsIn: CGFloat = 1
  }

  extension ImageDrawingSpaceTests {
    struct Scene: CustomTestStringConvertible {
      let scale: ImageScale
      let picture: Picture
      let box: Box

      static let all = ImageScale.allCases.flatMap { scale in
        Picture.allCases.flatMap { picture in
          Box.allCases.map { Scene(scale: scale, picture: picture, box: $0) }
        }
      }

      var testDescription: String { "\(scale), \(picture) picture, box \(box)" }

      var image: FractionalImage {
        FractionalImage(
          frames: [box.modifiers(around: picture.size)], bitmap: picture.size, scale: scale)
      }

      func place(pixelsPerPoint: Int) -> ImagePlace {
        let content = box.content(around: picture.size)
        return ImagePlace(picture.size, in: content, scale, pixelsPerPoint: pixelsPerPoint)
          .reachingTheEdges(scaledBy: scale, ofBoxInPoints: content.size)
      }

      func place(in output: ImageDrawingOutput) -> ImagePlace {
        let place = place(pixelsPerPoint: output.pixelsPerPoint)
        // A page has no pixels, and a crop in a window keeps the pale edge of its box.
        let keepsFractions = output == .pdf || output == .layer && scale == .crop
        let startsOnAPixel = place.box.origin == place.box.integral.origin
        return startsOnAPixel && !keepsFractions ? place.onWholePixels : place
      }
    }

    enum Picture: CaseIterable {
      case thin, tall, small, large

      /// The thin and the tall one are less than a pixel across in some boxes.
      var size: BitmapSize {
        switch self {
        case .thin: BitmapSize(width: 100, height: 3)
        case .tall: BitmapSize(width: 3, height: 100)
        case .small: BitmapSize(width: 12, height: 8)
        case .large: BitmapSize(width: 110, height: 90)
        }
      }
    }

    /// The lengths are fractions that `Float` holds exactly, so that no rounding decides a cast.
    enum Box: CaseIterable {
      case halfThePicture
      case square
      case equalToThePicture
      /// Larger than every picture, by an odd number of points from most.
      case larger
      case ofFractionalLength
      case withAFractionalCorner

      private static let squareSide: Float = 20
      private static let largerWidth: Float = 115
      private static let largerHeight: Float = 111
      private static let fractionalWidth: Float = 50.625
      private static let fractionalHeight: Float = 33.375
      private static let paddedWidth: Float = 61
      private static let paddedHeight: Float = 47
      private static let paddingBefore: Float = 0.25
      private static let paddingAfter: Float = 0.5

      func modifiers(around picture: BitmapSize) -> [ImageModifier] {
        let size = outerSize(around: picture)
        let padding: [ImageModifier] =
          self == .withAFractionalCorner ? [.padding(Self.paddingBefore, Self.paddingAfter)] : []
        return [.width(size.width), .height(size.height)] + padding
      }

      /// The box within the padding, in the document.
      func content(around picture: BitmapSize) -> CGRect {
        let size = outerSize(around: picture)
        let (before, after): (Float, Float) =
          self == .withAFractionalCorner ? (Self.paddingBefore, Self.paddingAfter) : (0, 0)
        let corner = CGFloat(ImagePlacementDocument.inset) + CGFloat(before)
        return CGRect(
          x: corner, y: corner, width: CGFloat(size.width - before - after),
          height: CGFloat(size.height - before - after))
      }

      private func outerSize(around picture: BitmapSize) -> (width: Float, height: Float) {
        switch self {
        case .halfThePicture:
          (Float(max(picture.width / 2, 1)), Float(max(picture.height / 2, 1)))
        case .square: (Self.squareSide, Self.squareSide)
        case .equalToThePicture: (Float(picture.width), Float(picture.height))
        case .larger: (Self.largerWidth, Self.largerHeight)
        case .ofFractionalLength: (Self.fractionalWidth, Self.fractionalHeight)
        case .withAFractionalCorner: (Self.paddedWidth, Self.paddedHeight)
        }
      }
    }
  }
#endif
