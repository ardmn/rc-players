#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// One rounded clip cuts at its own place in the chain: a padding before it stays outside.
  @MainActor @Suite(.serialized, RemovesWrapperPlayers()) struct NativeAppKitInsetClipTests {
    @Test(arguments: InsetClipScene.all)
    func nothingIsPaintedOutsideTheClip(scene: InsetClipScene) throws {
      let pixels = try DrawnPixels.rendering(scene.document(), density: scene.density)

      let outside = pixels.points(in: scene.judged) { pixel, centre in
        pixel.isPainted && scene.distance(to: centre) > DrawnPixels.smoothedWidth
      }

      // One layer cannot cut at both the viewport and the longer clip, so a scroll stays as it was.
      withKnownIssue("a clip after a scroll cuts the whole box") {
        // Another task than the clip's: an offset before a background doesn't move it.
        withKnownIssue("a background ignores its place in the chain") {
          #expect(outside.isEmpty, "\(outside.count) px, first \(outside.first.debugDescription)")
        } when: {
          scene.chain == .offsetAfterTheClip && scene.content == .color
        }
      } when: {
        scene.chain == .scroll
      }
    }

    /// A scene that shows nothing passes the test above.
    @Test(arguments: InsetClipScene.all)
    func theContentIsPaintedInsideTheClip(scene: InsetClipScene) throws {
      let pixels = try DrawnPixels.rendering(scene.document(), density: scene.density)

      let inside = pixels.points(in: scene.judged) { pixel, centre in
        pixel.isPainted && scene.distance(to: centre) < -DrawnPixels.smoothedWidth
      }

      #expect(!inside.isEmpty)
    }

    /// AndroidX translates what a scroll holds (`LayoutComponent.java:825-839`), at the position of
    /// its touch expression.
    @Test func theContentOfAScrollMovesUnderItsClip() throws {
      func shownContent(at position: Float) throws -> CGRect? {
        func child(_ componentID: Int, _ color: WrapperColor?) -> WrapperItem {
          .node(
            .box, componentID: componentID,
            [.size(width: 20, height: componentID == WrapperScene.second ? 20 : 10)]
              + (color.map { [.background($0)] } ?? []))
        }
        let scrolled = WrapperItem.node(
          .column, componentID: WrapperScene.first,
          [
            .padding(8), .size(width: 40, height: 24),
            .draggedVerticalScroll(position: position), .roundedClip(radius: 6),
            .size(width: 40, height: 60),
          ],
          [
            WrapperScene.wrapped([
              child(WrapperScene.second, nil), child(WrapperScene.third, .blue),
            ])
          ])
        var document = WrapperDocument(items: [scrolled])
        document.floats[WrapperVariables.scrollPosition] = position
        return try WrapperPlayer(document).picture().bounds(of: .blue)
      }

      let atTheStart = try shownContent(at: 0)
      let scrolled = try shownContent(at: InsetClipChain.scrolledDistance)

      #expect(atTheStart?.origin == CGPoint(x: 8, y: 28))
      // No `clipRect` is written, so AndroidX cuts nothing at the viewport.
      #expect(atTheStart?.height == 10)  // lint-ok: R13 the whole of the third child
      // Another task than the clip's.
      withKnownIssue("the Mac player does not draw where a scroll stands") {
        #expect(scrolled == CGRect(x: 8, y: 18, width: 20, height: 10))
      }
    }

    /// AndroidX multiplies the radius by the density wherever the clip stands
    /// (`RoundedClipRectModifierOperation.java:106-119`). Only an inset clip does so here: a clip of
    /// the whole box keeps the one radius of four, as written.
    @Test(arguments: zip([[], [WrapperModifier.padding(0)]], [6, 12]))
    func aClipInDpTakesTheDensityOnceItIsInset(
      before: [WrapperModifier], radius: CGFloat
    ) throws {
      let density: Float = 2
      var document = WrapperDocument(items: [
        .node(
          .box, componentID: InsetClipContent.componentID,
          before + [.roundedClip(radius: 6), .size(width: 40, height: 24), .background(.red)])
      ])
      document.dpDensity = density
      let scaledClip = RoundedShape(CGRect(x: 0, y: 0, width: 80, height: 48), radius: radius)

      let frame = try NativeAppKitWindowController.renderFrame(
        data: document.wireData, executionLimits: .init(), density: CGFloat(density))
      let pixels = try DrawnPixels(png: frame.png)
      let misplaced = pixels.pointsThatDiffer(
        from: scaledClip.scaled(by: CGFloat(pixels.width) / CGFloat(WrapperDocument.side)))

      #expect(misplaced.isEmpty, "\(misplaced.count) px, first \(misplaced.first.debugDescription)")
    }

    @Test(arguments: InsetClipScene.all.filter(\.content.isSolid))
    func everythingInsideTheClipIsPainted(scene: InsetClipScene) throws {
      let pixels = try DrawnPixels.rendering(scene.document(), density: scene.density)

      let blank = pixels.points(in: scene.judged) { pixel, centre in
        !pixel.isPainted && scene.distance(to: centre) < -DrawnPixels.smoothedWidth
      }

      #expect(blank.isEmpty, "\(blank.count) px, first \(blank.first.debugDescription)")
    }

    /// Without this, content that never reaches a corner passes the first test for free.
    @Test(arguments: InsetClipScene.all)
    func withoutTheClipTheContentReachesTheCornersItCuts(scene: InsetClipScene) throws {
      let pixels = try DrawnPixels.rendering(
        scene.document(clips: false), density: scene.density)

      for corner in scene.cutCorners {
        let cutAway = pixels.points(in: corner) { pixel, centre in
          pixel.isPainted && scene.distance(to: centre) > DrawnPixels.smoothedWidth
        }

        // Another task than the clip's: the place of a background in its chain.
        withKnownIssue("a background ends at the box, not at the required width") {
          #expect(!cutAway.isEmpty, "corner \(corner)")
        } when: {
          scene.chain == .requiredWidthWithoutPadding && scene.content == .color
        }
      }
    }

    /// The matrix gives the same places from right to left: a padding names left and right.
    @Test(arguments: InsetClipContent.allCases)
    func aPlayerFromRightToLeftCutsAtTheSamePlace(content: InsetClipContent) throws {
      let scene = InsetClipScene(chain: .unevenPadding, content: content, density: 1)
      let player = try WrapperPlayer(scene.document())
      player.view.userInterfaceLayoutDirection = .rightToLeft
      player.layout()

      let misplaced = try player.pixelsThatDiffer(from: scene.chain.clip, isSolid: content.isSolid)

      #expect(misplaced.isEmpty, "\(misplaced.count) px, first \(misplaced.first.debugDescription)")
    }

    /// The clip fills its parent, so another window gives it another size and another radius.
    @Test func aClipFollowsTheSizeOfTheWindow() throws {
      let (inset, writtenRadius) = (Float(8), Float(100))  // lint-ok: R13 over half the height
      let player = try WrapperPlayer(
        WrapperDocument(items: [
          .node(
            .box, componentID: InsetClipContent.componentID,
            [.padding(inset), .roundedClip(radius: writtenRadius), .fill, .background(.red)])
        ]))
      let content = CGRect(x: 8, y: 8, width: 40, height: 24)
      let window = CGRect(x: 0, y: 0, width: 56, height: 40)

      player.view.frame = window
      player.layout()
      let misplaced = try player.pixelsThatDiffer(from: RoundedShape(content, radius: 12))

      #expect(misplaced.isEmpty, "\(misplaced.count) px, first \(misplaced.first.debugDescription)")
    }
  }

  extension NativeAppKitInsetClipTests {
    /// The box stays 40 wide while the clip is half the window, centred on it
    /// (`CompositionalMeasurePolicy.java:656-676`); its radius is half its width.
    @Test func aClipFollowsAWindowThatLeavesItsBoxAsItWas() throws {
      let (half, writtenRadius) = (Float(0.5), Float(100))  // lint-ok: R13 over half the clip
      let player = try WrapperPlayer(
        WrapperDocument(items: [
          .node(
            .box, componentID: InsetClipContent.componentID,
            [
              .size(width: 40, height: 40), .requiredWidthIn(minimum: 0, maximum: 120),
              .fillParentWidth(half), .roundedClip(radius: writtenRadius), .background(.red),
            ])
        ]))
      let narrowClip = CGRect(x: 5, y: 0, width: 30, height: 40)
      let wideClip = CGRect(x: 0, y: 0, width: 40, height: 40)
      let narrow = (side: 60, clip: RoundedShape(narrowClip, radius: 15))
      let wide = (side: 80, clip: RoundedShape(wideClip, radius: 20))

      for window in [narrow, wide, narrow] {
        player.resize(window.side)
        let misplaced = try player.pixelsThatDiffer(from: window.clip)

        #expect(misplaced.isEmpty, "window \(window.side): \(misplaced.count) px")
      }
    }

    /// The box fills the window and the clip stays 40 by 40, centred in it
    /// (`CompositionalMeasurePolicy.java:656-676`): the children move with it.
    @Test func theChildrenFollowAClipThatKeepsItsSize() throws {
      let clipSide = 40
      let child = WrapperItem.node(
        .box, componentID: WrapperScene.second, [.fill, .background(.blue)])
      let player = try WrapperPlayer(
        WrapperDocument(items: [
          .node(
            .box, componentID: InsetClipContent.componentID,
            [
              .fill, .requiredWidth(Float(clipSide)), .requiredHeight(Float(clipSide)),
              .roundedClip(radius: 6),
            ],
            [WrapperScene.wrapped([child])])
        ]))

      let (narrow, wide) = (60, 80)  // lint-ok: R13 two windows wider than the clip
      for side in [narrow, wide, narrow] {
        player.resize(side)
        let centred = (side - clipSide) / 2
        let clipped = CGRect(x: centred, y: centred, width: clipSide, height: clipSide)
        let misplaced = try player.pixelsThatDiffer(from: RoundedShape(clipped, radius: 6))

        #expect(misplaced.isEmpty, "window \(side): \(misplaced.count) px")
      }
    }

    /// AndroidX multiplies an offset and a radius by the density
    /// (`OffsetModifierOperation.java:109-123`, `RoundedClipRectModifierOperation.java:106-119`).
    @Test func aClipInADocumentInDpScalesItsPlaceAndRadius() throws {
      let density: Float = 2
      var document = WrapperDocument(items: [
        .node(
          .box, componentID: InsetClipContent.componentID,
          [
            .padding(8), .offset(x: 5, y: 7), .roundedClip(radius: 6),
            .size(width: 40, height: 24), .background(.red),
          ])
      ])
      document.dpDensity = density
      let scaledClip = RoundedShape(CGRect(x: 26, y: 30, width: 80, height: 48), radius: 12)

      let frame = try NativeAppKitWindowController.renderFrame(
        data: document.wireData, executionLimits: .init(), density: CGFloat(density))
      let pixels = try DrawnPixels(png: frame.png)
      let misplaced = pixels.pointsThatDiffer(
        from: scaledClip.scaled(by: CGFloat(pixels.width) / CGFloat(WrapperDocument.side)))

      #expect(misplaced.isEmpty, "\(misplaced.count) px, first \(misplaced.first.debugDescription)")
    }
  }

  extension DrawnPixels.Pixel {
    /// A channel this far from the white page is painted: half of the half transparent picture.
    private static let leastPaint = 64
    private static let page = DrawnPixels.Pixel(red: 0, green: 0, blue: 0, alpha: 0)

    var isPainted: Bool { difference(from: Self.page) >= Self.leastPaint }
  }

  extension DrawnPixels {
    /// What the player draws of `document` at `density` pixels a point.
    @MainActor static func rendering(
      _ document: WrapperDocument, density: Int = 1
    ) throws -> DrawnPixels {
      try autoreleasepool { try DrawnPixels(png: document.renderedPNG(density: density)) }
    }

    init(png: Data) throws {
      try self.init(#require(NSBitmapImageRep(data: png)?.cgImage))
    }
  }

  extension WrapperDocument {
    @MainActor func renderedPNG(density: Int = 1) throws -> Data {
      try NativeAppKitWindowController.renderPNG(
        data: wireData, pixelWidth: Self.side * density, pixelHeight: Self.side * density,
        density: .init(density))
    }
  }

  extension WrapperPlayer {
    /// The pixels painted outside `shape`, given in points, or blank inside it when it `isSolid`.
    func pixelsThatDiffer(from shape: RoundedShape, isSolid: Bool = true) throws -> [CGPoint] {
      let pixels = try DrawnPixels(#require(try bitmap().cgImage))
      return pixels.pointsThatDiffer(
        from: shape.scaled(by: CGFloat(pixels.width) / view.bounds.width), isSolid: isSolid)
    }
  }

  extension DrawnPixels {
    /// The pixels painted outside `shape`, given in pixels, or blank inside it when it `isSolid`.
    func pointsThatDiffer(from shape: RoundedShape, isSolid: Bool = true) -> [CGPoint] {
      let page = CGRect(x: 0, y: 0, width: width, height: height)
      return points(in: page) { pixel, centre in
        let distance = shape.distance(to: centre)
        return pixel.isPainted
          ? distance > DrawnPixels.smoothedWidth
          : isSolid && distance < -DrawnPixels.smoothedWidth
      }
    }
  }
#endif
