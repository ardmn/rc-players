#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerTestDocuments
  import Testing

  /// A picture in a bitmap that has other numbers of pixels a point along its two sides.
  @MainActor @Suite(.serialized) struct ImageUnevenBitmapTests {
    /// ImageScaling.java:134-232 puts a picture in whole pixels. Those along x are the player's.
    @Test(arguments: Bitmap.all)
    func aPictureFillsTheNearestWholePixels(bitmap: Bitmap) throws {
      for scene in Self.scenes { try Self.check(scene, in: bitmap) }
    }

    /// It is one pixel wide, and the last digits of its width follow from where it stands.
    @Test(arguments: [CGFloat(20), 21])
    func aThinPictureFillsWholePixelsWhereverItStands(x: CGFloat) throws {
      let scene = ImageViewPage.Content(
        box: CGRect(x: x, y: 20, width: 60, height: 95), bitmap: BitmapSize(width: 1, height: 80),
        scale: .fit)
      let bitmap = Bitmap(
        viewSize: CGSize(width: 201.2, height: 150.95), pixelsPerPoint: CGSize(width: 1, height: 1))

      try Self.check(scene, in: bitmap)
    }

    /// A page that is turned or moved by less than can be seen: an edge at half a pixel falls to one
    /// side of it or the other.
    struct Nudge {
      var degrees: CGFloat = 0
      var origin: CGFloat = 0

      static let all = [
        Nudge(), Nudge(degrees: 360), Nudge(degrees: -360),
        Nudge(origin: 0.0000008), Nudge(origin: -0.0000008),
      ]
    }

    @Test(arguments: [160, 200, 161], Nudge.all)
    func aLineOfOneColumnStaysOneColumnWhereverItStands(pixelsWide: Int, nudge: Nudge) throws {
      let across = CGFloat(pixelsWide) / Self.side
      let line = BitmapSize(width: 1, height: 80)
      // It is made 1.2 times larger: reduced it would be less than a pixel, and is not drawn.
      let boxHeight = 96.25 / across

      for halfPoints in 0..<Self.placesOfTheLine {
        let box = CGRect(x: CGFloat(halfPoints) / 2, y: 5, width: 67, height: boxHeight)
        let painted = try Self.paintedBounds(
          of: .init(box: box, bitmap: line, scale: .fit), nudge: nudge, pixelsWide: pixelsWide,
          pixelsHigh: Int(Self.side))
        let exact = ImagePlace(line, in: box, .fit, density: across).picture
        #expect(painted.width == 1, "\(box)")
        #expect(abs(painted.minX - exact.minX) <= Self.halfAPixel, "\(box)")
      }
    }

    /// 2.5 pixels a point across and 1.25 down: the two pixels that `ImageScaling` counts are a row.
    @Test(arguments: Nudge.all)
    func aLineOfOneRowStaysOneRowWhereverItStands(nudge: Nudge) throws {
      for halfPoints in 0..<Self.placesOfTheLine {
        let box = CGRect(x: 5, y: CGFloat(halfPoints) / 2, width: 77, height: 67)
        let painted = try Self.paintedBounds(
          of: .init(box: box, bitmap: BitmapSize(width: 80, height: 1), scale: .fit), nudge: nudge,
          pixelsWide: 400, pixelsHigh: 200)
        #expect(painted.size == CGSize(width: 192, height: 1), "\(box)")
      }
    }

    /// The picture is larger than its box, whose edges cut it.
    @Test(arguments: [160, 200], Nudge.all)
    func aBoxOfWholePixelsKeepsThemWhereverItStands(pixelsWide: Int, nudge: Nudge) throws {
      let size = CGSize(width: 48, height: 64)
      let across = CGFloat(pixelsWide) / Self.side

      for halfPoints in 0..<Self.placesOfTheLine {
        let box = CGRect(origin: CGPoint(x: CGFloat(halfPoints) / 2, y: 5.5), size: size)
        let painted = try Self.paintedBounds(
          of: .init(box: box, bitmap: BitmapSize(width: 100, height: 100), scale: .crop),
          nudge: nudge, pixelsWide: pixelsWide, pixelsHigh: Int(Self.side))
        #expect(painted.size == CGSize(width: size.width * across, height: size.height), "\(box)")
      }
    }

    /// The first is a little wider than the 10 pixels it is near and ends at 14.50000003, or it
    /// starts half a pixel before the page, exactly or by 1 / 2^31 more. Where
    /// the box has whole pixels the picture is no larger, which would hide a gap.
    @Test(
      arguments: [
        (CGFloat(Float(0.9)) * 5, CGFloat(Float(0.1)) * 100, BitmapSize(width: 100, height: 100)),
        (-0.5, 10, BitmapSize(width: 10, height: 40)),
        (
          -(CGFloat(Float(0.001)) * 60 + CGFloat(Float(0.44))), 10,
          BitmapSize(width: 10, height: 40)
        ),
      ] as [(CGFloat, CGFloat, BitmapSize)])
    func picturesSideBySideLeaveNoGap(start: CGFloat, width: CGFloat, bitmap: BitmapSize) throws {
      let left = CGRect(x: start, y: 5, width: width, height: 40)
      let right = CGRect(x: left.maxX, y: 5, width: 10, height: 40)
      let pages = try [left, right].map {
        try ImageViewPage(
          .init(box: $0, bitmap: bitmap, scale: .crop))
      }
      pages[0].view.addSubview(pages[1].imageView)

      let pixels = try PlacementWindow.showing(pages[0].view) {
        try DensityDrawing(
          of: pages[0].view, pixelsPerPoint: CGSize(width: 1, height: 1)
        ).pixels
      }

      let columns = max(0, Int(left.minX.rounded()))..<Int(right.maxX)
      #expect(columns.filter { pixels.isPage(x: $0, y: Int(left.midY)) } == [])
    }

    /// Two pictures whose common edge is at half a pixel, on a page that is turned, moved or both.
    @Test(arguments: [CGFloat(0), 90, 180, 270, 360, -90])
    func picturesSideBySideLeaveNoGapOnATurnedPage(degrees: CGFloat) throws {
      let size = CGSize(width: 10, height: 40)
      for halfPoints in 80..<140 {
        let left = CGRect(origin: CGPoint(x: CGFloat(halfPoints) / 2, y: 60.5), size: size)
        let pages = try [left, left.offsetBy(dx: size.width, dy: 0)].map {
          try ImageViewPage(
            .init(box: $0, bitmap: BitmapSize(width: 100, height: 100), scale: .crop))
        }
        pages[0].view.addSubview(pages[1].imageView)

        let pixels = try Self.pixels(
          of: pages[0], nudge: Nudge(degrees: degrees), on: Self.squarePage)

        let painted = try #require(pixels.paintedBounds(pixelsPerPoint: 1))
        let isAside = painted.height < painted.width
        let sides = [painted.width, painted.height].sorted()
        #expect(sides == [2 * size.width, size.height], "\(left)")
        let middle = (x: Int(painted.midX), y: Int(painted.midY))
        let along = isAside ? painted.minY..<painted.maxY : painted.minX..<painted.maxX
        let gaps = (Int(along.lowerBound)..<Int(along.upperBound)).filter {
          isAside ? pixels.isPage(x: middle.x, y: $0) : pixels.isPage(x: $0, y: middle.y)
        }
        #expect(gaps == [], "\(left)")
      }
    }

    /// Full turns, whose slant is less than can be seen. One picture stands higher than the other,
    /// or their edge is so near half a pixel that the last digits choose its side.
    @Test(
      arguments: [
        (CGPoint(x: 60.5, y: 90), 60),
        (CGPoint(x: 10 - (CGFloat(Float(0.001)) * 60 + CGFloat(Float(0.44))), y: 70), 70),
        (CGPoint(x: 0.5 - 1e-9, y: 75), 75),
      ] as [(CGPoint, CGFloat)], [CGFloat(0), 360, -360, CGFloat(Float(360).nextDown)])
    func picturesThatShareAnEdgeLeaveNoGap(
      places: (start: CGPoint, nextTop: CGFloat), degrees: CGFloat
    ) throws {
      let pixels = try Self.pixelsOfNeighbours(
        from: places.start, nextTop: places.nextTop, nudge: Nudge(degrees: degrees),
        on: Self.squarePage)

      let height = Self.sizeOfNeighbours.height
      let rowOfBoth = Int((places.start.y + places.nextTop + height) / 2)
      let middle = Int(places.start.x + Self.sizeOfNeighbours.width / 2)
      let columns = middle..<(middle + Int(Self.sizeOfNeighbours.width))
      #expect(columns.filter { pixels.isPage(x: $0, y: rowOfBoth) } == [])
    }

    /// Just before half a pixel an edge goes to the greater pixel. Around the place where that
    /// begins, the last digits choose. A full turn changes them, by another amount on each page.
    @Test(arguments: [CGFloat(360), -360], pageHeights)
    func aFullTurnMovesNoPictureWhereTheLastDigitsChooseThePixel(
      degrees: CGFloat, pageHeight: CGFloat
    ) throws {
      let page = CGSize(width: 211, height: pageHeight)
      let (beginning, lastDigit) = (10.5 - 1e-9, CGFloat(10.5).ulp)
      for digits in stride(from: -32, through: 32, by: 3) {
        let start = CGPoint(x: beginning + CGFloat(digits) * lastDigit, y: 75)

        let (straight, turned) = (
          try Self.pixelsOfNeighbours(from: start, nextTop: start.y, nudge: Nudge(), on: page),
          try Self.pixelsOfNeighbours(
            from: start, nextTop: start.y, nudge: Nudge(degrees: degrees), on: page)
        )

        let place = try #require(straight.paintedBounds(pixelsPerPoint: 1))
        #expect(turned.paintedBounds(pixelsPerPoint: 1) == place, "\(digits) digits")
        let columns = Int(place.minX)..<Int(place.maxX)
        #expect(
          columns.allSatisfy { !turned.isPage(x: $0, y: Int(place.midY)) }, "\(digits) digits")
      }
    }

    /// On the two long pages a turn loses digits that move a picture, or part it from the next.
    nonisolated private static let pageHeights: [CGFloat] = [160, 1960, 2160]
    private static let sizeOfNeighbours = CGSize(width: 10, height: 40)

    /// A picture at `start`, and one beside its right edge whose top is at `nextTop`.
    private static func pixelsOfNeighbours(
      from start: CGPoint, nextTop: CGFloat, nudge: Nudge, on page: CGSize
    ) throws -> PlacementPixels {
      let left = CGRect(origin: start, size: sizeOfNeighbours)
      let right = CGRect(origin: CGPoint(x: left.maxX, y: nextTop), size: sizeOfNeighbours)
      let pages = try [left, right].map {
        try ImageViewPage(.init(box: $0, bitmap: BitmapSize(width: 10, height: 40), scale: .crop))
      }
      pages[0].view.addSubview(pages[1].imageView)
      return try pixels(of: pages[0], nudge: nudge, on: page)
    }

    /// A quarter turn puts the columns of the picture on the rows of the bitmap.
    @Test(arguments: [CGFloat(90), -90])
    func aLineOfOneColumnStaysOneRowWhereItIsTurned(degrees: CGFloat) throws {
      for halfPoints in 0..<Self.placesOfTheLine {
        let box = CGRect(x: CGFloat(halfPoints) / 2, y: 5, width: 67, height: 77)
        let painted = try Self.paintedBounds(
          of: .init(box: box, bitmap: BitmapSize(width: 1, height: 80), scale: .fit),
          nudge: Nudge(degrees: degrees), pixelsWide: 160, pixelsHigh: 200)
        #expect(painted.size == CGSize(width: 77, height: 1), "\(box)")
      }
    }

    /// Its left edge goes back a pixel by the last digits, and its right edge stays: no pixel is left.
    @Test(arguments: [ImageScale.fit, .none, .inside, .fixedScale])
    func aLineOfOneColumnIsNotLostWhereItsEdgesRoundToOnePixel(scale: ImageScale) throws {
      let box = CGRect(x: 30.5 - 1e-9, y: 20, width: 3, height: 40)

      let painted = try Self.paintedBounds(
        of: .init(box: box, bitmap: BitmapSize(width: 1, height: 40), scale: scale),
        nudge: Nudge(), pixelsWide: 160, pixelsHigh: 160)

      #expect(painted.size == CGSize(width: 1, height: 40))
    }

    private static func paintedBounds(
      of scene: ImageViewPage.Content, nudge: Nudge, pixelsWide: Int, pixelsHigh: Int
    ) throws -> CGRect {
      let pixels = try pixels(
        of: ImageViewPage(scene), nudge: nudge, on: squarePage,
        pixelsWide: pixelsWide, pixelsHigh: pixelsHigh)

      return try #require(
        pixels.paintedBounds(pixelsPerPoint: 1), "\(scene.box) has no picture")
    }

    private static func pixels(
      of page: ImageViewPage, nudge: Nudge, on size: CGSize, pixelsWide: Int? = nil,
      pixelsHigh: Int? = nil
    ) throws -> PlacementPixels {
      let root = NSView(frame: CGRect(origin: .zero, size: size))
      page.view.frame = root.frame
      root.addSubview(page.view)
      page.view.frameCenterRotation = nudge.degrees
      root.setBoundsOrigin(CGPoint(x: nudge.origin, y: nudge.origin))

      // The window gives its size to the view in it: the page has another one.
      let content = NSView()
      content.addSubview(root)
      return try PlacementWindow.showing(content) {
        try DensityDrawing(
          of: root, pixelsWide: pixelsWide ?? Int(size.width),
          pixelsHigh: pixelsHigh ?? Int(size.height)
        ).pixels
      }
    }

    private static let side: CGFloat = 160
    private static let squarePage = CGSize(width: side, height: side)
    /// Up to the 42 points where a full turn lost the line.
    private static let placesOfTheLine = 90
    /// The nearest pixel is no farther; the rest is for the last digits.
    private static let halfAPixel: CGFloat = 0.5 + 1e-5

    private static func check(_ scene: ImageViewPage.Content, in bitmap: Bitmap) throws {
      let page = try ImageViewPage(scene)

      let drawing = try PlacementWindow.showing(page.view) {
        page.view.setFrameSize(bitmap.viewSize)
        return try DensityDrawing(of: page.view, pixelsPerPoint: bitmap.pixelsPerPoint)
      }

      let row = Comment("\(scene.bitmap) \(scene.scale) in \(scene.box)")
      let expected = bitmap.place(of: scene)
      #expect(drawing.pixels.paintedBounds(pixelsPerPoint: 1) == expected.visiblePicture, row)
      let part = drawing.pixels.pixelsOfPart(of: expected, pixelsPerPoint: 1, tolerance: 1)
      #expect(part.wrong == 0, row)
    }

    struct Bitmap: CustomTestStringConvertible {
      let viewSize: CGSize
      let pixelsPerPoint: CGSize

      static let all = [
        CGSize(width: 240, height: 240), CGSize(width: 240, height: 99.5),
        CGSize(width: 200.6, height: 150.3), CGSize(width: 240, height: 99.9),
      ].flatMap { viewSize in
        [CGSize(width: 1, height: 1), CGSize(width: 2, height: 1), CGSize(width: 1, height: 2)]
          .map { Bitmap(viewSize: viewSize, pixelsPerPoint: $0) }
      }

      func place(of scene: ImageViewPage.Content) -> ImagePlace {
        let across = CGFloat(Int(viewSize.width * pixelsPerPoint.width)) / viewSize.width
        let down = CGFloat(Int(viewSize.height * pixelsPerPoint.height)) / viewSize.height
        let place = ImagePlace(scene.bitmap, in: scene.box, scene.scale, density: across)
        let toRows = CGAffineTransform(scaleX: 1, y: down / across)
        return ImagePlace(
          bitmap: place.bitmap, box: Self.wholePixels(place.box.applying(toRows)),
          picture: Self.wholePixels(place.picture.applying(toRows)))
      }

      private static func wholePixels(_ rect: CGRect) -> CGRect {
        let (minX, minY) = (rect.minX.rounded(), rect.minY.rounded())
        return CGRect(
          x: minX, y: minY, width: rect.maxX.rounded() - minX, height: rect.maxY.rounded() - minY)
      }

      var testDescription: String {
        "\(viewSize), \(pixelsPerPoint.width) by \(pixelsPerPoint.height) pixels a point"
      }
    }

    /// Each stays inside the lowest of the views.
    private static let scenes = ImageScale.allCases.flatMap { scale in
      [
        CGRect(x: 20, y: 20, width: 90, height: 50),
        CGRect(x: 20.5, y: 20.5, width: 64, height: 61),
        CGRect(x: 20, y: 20.6, width: 60, height: 65),
      ].map { ImageViewPage.Content(box: $0, bitmap: .landscape, scale: scale) }
    }
  }
#endif
