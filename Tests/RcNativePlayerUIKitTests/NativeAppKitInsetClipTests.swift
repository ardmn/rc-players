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
        #expect(outside.isEmpty, "\(outside.count) px, first \(outside.first.debugDescription)")
      } when: {
        scene.chain == .scroll
      }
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
      let (inset, writtenRadius) = (Float(8), Float(100))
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
      let onPixels = shape.scaled(by: CGFloat(pixels.width) / view.bounds.width)
      let page = CGRect(x: 0, y: 0, width: pixels.width, height: pixels.height)
      return pixels.points(in: page) { pixel, centre in
        let distance = onPixels.distance(to: centre)
        return pixel.isPainted
          ? distance > DrawnPixels.smoothedWidth
          : isSolid && distance < -DrawnPixels.smoothedWidth
      }
    }
  }
#endif
