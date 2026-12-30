import CoreGraphics
import Testing

/// The comparison the image placement suites judge a player with: it accepts the picture drawn
/// in its place, and nothing else.
@Suite struct ImagePlacementComparisonTests {
  /// A wrong way to draw a picture of `place`.
  enum Fault: CaseIterable {
    case unclipped, stretched, halfTransparent
  }

  /// Moves of a picture by a part of a point, to each side.
  private static let nearMisses = [
    CGVector(dx: 0.25, dy: 0), CGVector(dx: 0, dy: -0.25), CGVector(dx: -0.5, dy: 0),
    CGVector(dx: 0, dy: 0.5),
  ]
  /// The least change of an edge that shows, more than the comparison leaves to rounding.
  private static let seenChange: CGFloat = 0.1

  /// The crop leaves the box on both sides when it is not clipped, and is no stretch.
  private static let cropped = ImagePlacementScene(
    surroundings: .exact(.square), scale: .crop, bitmaps: [.landscape])

  @Test(arguments: ImagePlacementScene.scaling + ImagePlacementScene.padding)
  func onlyThePictureInItsPlaceIsAccepted(scene: ImagePlacementScene) throws {
    let places = try scene.places()

    let drawn = try Self.page(places)
    let blank = try Self.page([])

    #expect(drawn.difference(from: places) == nil)
    let isEmpty = places.allSatisfy { $0.box.isEmpty }
    #expect((blank.difference(from: places) == nil) == isEmpty)
  }

  @Test(arguments: Fault.allCases)
  func aWrongPictureIsRefused(fault: Fault) throws {
    let places = try Self.cropped.places()

    let drawn = try Self.page(places, fault: fault)

    #expect(drawn.difference(from: places) != nil)
  }

  /// Every scene that shows an edge of its picture shows the picture's move.
  @Test(arguments: ImagePlacementScene.scaling + ImagePlacementScene.padding)
  func aPictureMovedByAPartOfAPointIsRefused(scene: ImagePlacementScene) throws {
    let places = try scene.places()
    for move in Self.nearMisses {
      let moved = Self.changed(places) { $0.offsetBy(dx: move.dx, dy: move.dy) }
      guard Self.anEdgeChanges(from: places, to: moved) else { continue }

      let drawn = try Self.page(moved)

      #expect(drawn.difference(from: places) != nil, "\(move)")
    }
  }

  /// The edges of an enlarged crop are outside the box: its move shows where its colours meet.
  @Test(arguments: [BitmapSize.landscape, .portrait, .banner])
  func aCropMovedByHalfAPointIsRefused(bitmap: BitmapSize) throws {
    let places = try ImagePlacementScene(
      surroundings: .exact(.square), scale: .crop, bitmaps: [bitmap]
    ).places()
    for move in Self.nearMisses where max(abs(move.dx), abs(move.dy)) == 0.5 {
      let moved = Self.changed(places) { $0.offsetBy(dx: move.dx, dy: move.dy) }

      let drawn = try Self.page(moved)

      #expect(drawn.difference(from: places) != nil, "\(move)")
    }
  }

  /// A cut to whole points: whole sides, and whole distances from the box.
  @Test func aPictureCutToWholePointsIsRefused() throws {
    var refusedCount = 0
    for scene in ImagePlacementScene.scaling + ImagePlacementScene.padding {
      let places = try scene.places()
      let cut = places.map { place in
        var cut = place
        let width = place.picture.width.rounded(.down)
        let height = place.picture.height.rounded(.down)
        cut.picture = CGRect(
          x: place.box.minX + ((place.box.width - width) / 2).rounded(.towardZero),
          y: place.box.minY + ((place.box.height - height) / 2).rounded(.towardZero),
          width: width, height: height)
        return cut
      }
      guard Self.anEdgeChanges(from: places, to: cut) else { continue }

      let drawn = try Self.page(cut)

      #expect(drawn.difference(from: places) != nil, "\(scene.testDescription)")
      refusedCount += 1
    }
    #expect(refusedCount > 0)
  }

  @Test(arguments: FractionalImage.all)
  func aFractionalPictureIsAcceptedInItsPlaceOnly(image: FractionalImage) throws {
    let place = try image.place()
    func difference(_ picture: CGRect) throws -> String? {
      let drawn = try Self.page(
        Self.changed([place]) { _ in picture }, on: image.page())
      return try image.difference(from: drawn)
    }

    #expect(try difference(place.picture) == nil)
    guard place.visiblePicture != nil else { return }
    #expect(try difference(.zero) != nil)
    for move in Self.nearMisses {
      let moved = place.picture.offsetBy(dx: move.dx, dy: move.dy)
      guard Self.anEdgeChanges(from: [place], to: Self.changed([place]) { _ in moved }) else {
        continue
      }
      #expect(try difference(moved) != nil, "\(move)")
    }
  }

  /// A crop that shows another part of its picture, or all of it, keeps its edges.
  @Test func aFractionalCropOfAnotherPartIsRefused() throws {
    var refusedCount = 0
    for image in FractionalImage.all where image.scale == .crop {
      let place = try image.place()
      let cutOff = CGVector(
        dx: place.box.minX - place.picture.minX, dy: place.box.minY - place.picture.minY)
      guard max(cutOff.dx, cutOff.dy) > 0 else { continue }
      for wrongPicture in [place.picture.offsetBy(dx: cutOff.dx, dy: cutOff.dy), place.box] {
        let drawn = try Self.page(
          Self.changed([place]) { _ in wrongPicture }, on: image.page())

        #expect(try image.difference(from: drawn) != nil, "\(image.testDescription)")
        refusedCount += 1
      }
    }
    #expect(refusedCount > 0)
  }

  /// Where no edge is smoothed, the pixels a picture touches are its place, and no pixel more.
  @Test(arguments: FractionalImage.all)
  func aPictureThatFillsMorePixelsIsRefused(image: FractionalImage) throws {
    guard let seen = try image.place().visiblePicture else { return }
    let page = try image.page()
    let pixelsPerPoint = CGFloat(page.pixelsPerPoint)
    // More than the comparison leaves to rounding.
    let slack = image.tolerance + Self.seenChange / pixelsPerPoint
    /// The fewest points past `edge` that no rounding of the table explains.
    func excess(over edge: CGFloat) -> CGFloat {
      let last = (edge * pixelsPerPoint).rounded(.up)
      let lastByRounding = ((edge + slack) * pixelsPerPoint).rounded(.up)
      return (lastByRounding - last + 1) / pixelsPerPoint
    }
    func difference(left: CGFloat = 0, right: CGFloat = 0, bottom: CGFloat = 0) throws -> String? {
      let shown = CGRect(
        x: seen.minX - left, y: seen.minY, width: seen.width + left + right,
        height: seen.height + bottom)
      return try image.difference(
        from: Self.unsmoothedPage(
          Self.onWholePixels(image.place(), showing: shown, on: page), on: page))
    }

    #expect(try difference() == nil)
    #expect(try difference(left: excess(over: -seen.minX)) != nil)
    #expect(try difference(right: excess(over: seen.maxX)) != nil)
    #expect(try difference(bottom: excess(over: seen.maxY)) != nil)
  }

  /// A box cuts its picture at a pixel: one more on any side of it is not the picture's.
  @Test(arguments: FractionalImage.all)
  func aPictureOnePixelOutsideItsBoxIsRefused(image: FractionalImage) throws {
    let place = try image.place()
    guard let seen = place.visiblePicture else { return }
    let page = try image.page()
    let pixel = 1 / CGFloat(page.pixelsPerPoint)
    /// As much of the pixel after the one with `edge` as makes it painted.
    func onePixelPast(_ edge: CGFloat) -> CGFloat {
      ((edge / pixel - 0.001).rounded(.up) + 0.5) * pixel
    }
    func difference(_ edges: (CGRect) -> CGRect) throws -> String? {
      try image.difference(
        from: Self.unsmoothedPage(
          Self.onWholePixels(place, showing: edges(seen), on: page), on: page))
    }

    let (left, top) = (-onePixelPast(-place.box.minX), -onePixelPast(-place.box.minY))
    let (right, bottom) = (onePixelPast(place.box.maxX), onePixelPast(place.box.maxY))

    #expect(try difference { $0.union(CGRect(x: left, y: $0.minY, width: 0, height: 1)) } != nil)
    #expect(try difference { $0.union(CGRect(x: $0.minX, y: top, width: 1, height: 0)) } != nil)
    #expect(try difference { $0.union(CGRect(x: right, y: $0.minY, width: 0, height: 1)) } != nil)
    #expect(try difference { $0.union(CGRect(x: $0.minX, y: bottom, width: 1, height: 0)) } != nil)
  }

  /// Where an edge is not smoothed its pixel is painted whole or not at all.
  @Test func anEdgeThatIsHalfPaintedIsRefusedWhereNothingIsSmoothed() throws {
    // It starts at 20.2 points, so near the end of a pixel that the next one may be its first too:
    // half of this one is between the two.
    let image = FractionalImage(
      frames: [[.width(2), .height(2), .padding(0.2, 0.8)]], bitmap: .landscape,
      scale: .fillBounds)
    let (place, scale) = (try image.place(), try image.page())
    let whole = Self.onWholePixels(
      place, showing: try #require(place.visiblePicture), on: scale)
    let halfAPixel = 0.5 / CGFloat(scale.pixelsPerPoint)
    var half = whole
    half.box = CGRect(
      x: whole.box.minX + halfAPixel, y: whole.box.minY, width: whole.box.width - halfAPixel,
      height: whole.box.height)

    #expect(try image.difference(from: Self.unsmoothedPage(whole, on: scale)) == nil)
    #expect(try image.difference(from: Self.unsmoothedPage(half, on: scale)) != nil)
    #expect(try image.differenceOnWholePixels(from: Self.unsmoothedPage(half, on: scale)) != nil)
  }

  /// `place` with every pixel that `shown` touches painted whole.
  private static func onWholePixels(
    _ place: ImagePlace, showing shown: CGRect, on scale: PageScale
  ) -> ImagePlace {
    let pixelsPerPoint = CGFloat(scale.pixelsPerPoint)
    let pixels = shown.applying(CGAffineTransform(scaleX: pixelsPerPoint, y: pixelsPerPoint))
      .integral
    var whole = place
    whole.box = pixels.applying(
      CGAffineTransform(scaleX: 1 / pixelsPerPoint, y: 1 / pixelsPerPoint))
    // The picture goes on past its edges as far as the pixels do.
    whole.picture = place.picture.union(whole.box)
    return whole
  }

  private static func unsmoothedPage(
    _ place: ImagePlace, on scale: PageScale
  ) throws -> PlacementPixels {
    var page = try page([place], on: scale)
    page.edgeSmoothing = .none
    return page
  }

  @Test func aTransparentPictureIsAcceptedAtItsAlphaOnly() throws {
    let places = try Self.cropped.places()

    let drawn = try Self.page(places, fault: .halfTransparent)

    #expect(drawn.difference(from: places, alpha: ImagePlacementDocument.fadedAlpha) == nil)
    let otherAlphas: [Float] = [0.3, 0.45, 0.55, 0.7, 1]
    let acceptedAlphas = otherAlphas.filter { drawn.difference(from: places, alpha: $0) == nil }
    #expect(acceptedAlphas.isEmpty)
  }

  private static func changed(
    _ places: [ImagePlace], picture: (CGRect) -> CGRect
  ) -> [ImagePlace] {
    places.map { place in
      var changed = place
      changed.picture = picture(place.picture)
      return changed
    }
  }

  /// Whether an edge that shows is elsewhere in `others`.
  private static func anEdgeChanges(from places: [ImagePlace], to others: [ImagePlace]) -> Bool {
    zip(places, others).contains { place, other in
      guard let seen = place.visiblePicture, let otherSeen = other.visiblePicture else {
        return (place.visiblePicture == nil) != (other.visiblePicture == nil)
      }
      let changes = [
        seen.minX - otherSeen.minX, seen.maxX - otherSeen.maxX, seen.minY - otherSeen.minY,
        seen.maxY - otherSeen.maxY,
      ]
      return changes.contains { abs($0) >= seenChange }
    }
  }

  /// `places` drawn by Quartz, with `fault` if any; one pixel a point unless `scale` says otherwise.
  private static func page(
    _ places: [ImagePlace], fault: Fault? = nil,
    on scale: PageScale = PageScale(side: ImagePlacementDocument.side, pixelsPerPoint: 1)
  ) throws -> PlacementPixels {
    let side = scale.side * scale.pixelsPerPoint
    let pixelsPerPoint = CGFloat(scale.pixelsPerPoint)
    let pictures = try places.map { try PlacementBitmap.image($0.bitmap) }
    return try PlacementPixels(width: side, height: side) { context in
      context.scaleBy(x: pixelsPerPoint, y: pixelsPerPoint)
      // `flipped` counts from the top of the whole document.
      context.translateBy(x: 0, y: CGFloat(scale.side - ImagePlacementDocument.side))
      for (place, picture) in zip(places, pictures) where !place.box.isEmpty {
        context.saveGState()
        if fault != .unclipped { context.clip(to: flipped(place.box)) }
        if fault == .halfTransparent {
          context.setAlpha(CGFloat(ImagePlacementDocument.fadedAlpha))
        }
        context.draw(picture, in: flipped(fault == .stretched ? place.box : place.picture))
        context.restoreGState()
      }
    }
  }

  /// `rectangle`, measured from the top of the page, in Quartz's coordinates.
  private static func flipped(_ rectangle: CGRect) -> CGRect {
    CGRect(
      x: rectangle.minX, y: CGFloat(ImagePlacementDocument.side) - rectangle.maxY,
      width: rectangle.width, height: rectangle.height)
  }
}
