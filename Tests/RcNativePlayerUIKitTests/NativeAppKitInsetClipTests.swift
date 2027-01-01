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

      withKnownIssue("a clip drawn as before cuts the whole box") {
        #expect(outside.isEmpty, "\(outside.count) px, first \(outside.first.debugDescription)")
      } when: {
        scene.chain.isCutTooWide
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

    @Test(arguments: InsetClipScene.all.filter(\.content.isSolid))
    func everythingInsideTheClipIsPainted(scene: InsetClipScene) throws {
      let pixels = try DrawnPixels.rendering(scene.document(), density: scene.density)

      let blank = pixels.points(in: scene.judged) { pixel, centre in
        !pixel.isPainted && scene.distance(to: centre) < -DrawnPixels.smoothedWidth
      }

      withKnownIssue("a clip drawn as before ends at the box") {
        #expect(blank.isEmpty, "\(blank.count) px, first \(blank.first.debugDescription)")
      } when: {
        scene.chain == .requiredWidthWithoutPadding
      }
    }

    /// Without this, content that never reaches a corner passes the first test for free.
    @Test(arguments: InsetClipScene.all.filter { !$0.cutCorners.isEmpty })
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
    /// The modifiers before the clip, where AndroidX puts it at density 2, and the radius that the
    /// player cuts it with: a component that is cut at its whole box keeps the one of the document.
    private nonisolated static let clipsInDp:
      [(before: [WrapperModifier], origin: CGPoint, radius: CGFloat)] = [
        ([], .zero, 6), ([.padding(0)], .zero, 6),
        ([.padding(8), .offset(x: 5, y: 7)], CGPoint(x: 26, y: 30), 12),
        ([.unevenPadding(left: 0, top: 0, right: 8, bottom: 8)], .zero, 12),
      ]

    /// AndroidX multiplies an offset and a radius by the density
    /// (`OffsetModifierOperation.java:109-123`, `RoundedClipRectModifierOperation.java:106-119`).
    @Test(arguments: clipsInDp)
    func aClipInADocumentInDpScalesItsPlace(
      clip: (before: [WrapperModifier], origin: CGPoint, radius: CGFloat)
    ) throws {
      let density: Float = 2
      var document = WrapperDocument(items: [
        .node(
          .box, componentID: InsetClipContent.componentID,
          clip.before + [
            .roundedClip(radius: 6), .size(width: 40, height: 24), .background(.red),
          ])
      ])
      document.dpDensity = density
      let scaledSize = CGSize(width: 80, height: 48)
      let frame = try NativeAppKitWindowController.renderFrame(
        data: document.wireData, executionLimits: .init(), density: CGFloat(density))
      let pixels = try DrawnPixels(png: frame.png)
      let pixelsPerUnit = CGFloat(pixels.width) / CGFloat(WrapperDocument.side)
      func misplaced(from radius: CGFloat) -> [CGPoint] {
        let shape = RoundedShape(CGRect(origin: clip.origin, size: scaledSize), radius: radius)
        return pixels.pointsThatDiffer(from: shape.scaled(by: pixelsPerUnit))
      }

      let drawn = misplaced(from: clip.radius)
      let scaled = misplaced(from: 12)

      #expect(drawn.isEmpty, "\(drawn.count) px")
      withKnownIssue("the Mac player does not scale the radius of a clip at the edge of its box") {
        #expect(scaled.isEmpty, "\(scaled.count) px")
      } when: {
        clip.radius != 12
      }
    }

    /// A known difference from AndroidX: at the edge of the box the radius is not scaled, and all
    /// corners are cut with the largest one. The child stands in a corner, where the clip cuts it.
    @Test(arguments: [
      WrapperModifier.roundedClip(radius: 6), .cornerClip(radii: [6, 0, 0, 0]),
    ])
    func aClipAtTheEdgeOfItsBoxCutsAChildInADocumentInDp(clip: WrapperModifier) throws {
      let density: Float = 2
      var document = WrapperDocument(items: [
        .node(
          .box, componentID: InsetClipContent.componentID,
          [clip, .size(width: 40, height: 24), .background(.red)],
          [WrapperScene.box(WrapperScene.second, .blue, side: WrapperScene.buttonSide)])
      ])
      document.dpDensity = density

      let frame = try NativeAppKitWindowController.renderFrame(
        data: document.wireData, executionLimits: .init(), density: CGFloat(density))

      let pixels = try DrawnPixels(png: frame.png)
      let scale = CGFloat(pixels.width) / CGFloat(WrapperDocument.side)
      let shape = RoundedShape(CGRect(x: 0, y: 0, width: 80, height: 48), radius: 6)
      let misplaced = pixels.pointsThatDiffer(from: shape.scaled(by: scale))
      let child = CGRect(x: 0, y: 0, width: 40 * scale, height: 40 * scale)
      let page = CGRect(x: 0, y: 0, width: pixels.width, height: pixels.height)
      let miscoloured = pixels.points(in: page) { pixel, centre in
        pixel.isPainted && (pixel.blue > pixel.red) != child.contains(centre)
      }
      #expect(misplaced.isEmpty, "\(misplaced.count) px")
      #expect(miscoloured.isEmpty, "\(miscoloured.count) px")
    }

    /// The clip stands at 30 and is 180 wide with the radius 66, so that its corner shows the square.
    @Test func aSquareInTheCornerOfAClipShowsInADocumentOfLowDensity() throws {
      let density: Float = 0.75
      let square = WrapperItem.node(
        .box, componentID: WrapperScene.second,
        [.offset(x: 28, y: 28), .size(width: 4, height: 4), .background(.blue)])
      var document = WrapperDocument(items: [
        .node(
          .box, componentID: InsetClipContent.componentID,
          [.padding(40), .roundedClip(radius: 88), .size(width: 240, height: 240)],
          [WrapperScene.wrapped([square])])
      ])
      document.dpDensity = density
      let window = CGSize(width: 240, height: 240)

      let frame = try NativeAppKitWindowController.renderFrame(
        data: document.wireData, viewport: window, executionLimits: .init(),
        density: CGFloat(density))
      let image = try #require(NSBitmapImageRep(data: frame.png)?.cgImage)
      let shown = try WrapperPicture(image, pointsWide: window.width).bounds(of: .blue)

      #expect(shown == CGRect(x: 51, y: 51, width: 3, height: 3))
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
