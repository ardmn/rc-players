#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// Which updates of a crop in a window paint it again.
  @MainActor @Suite(.serialized) struct ImageCropUpdateTests {
    private nonisolated static let box = CGRect(x: 20, y: 20, width: 40, height: 40)
    private nonisolated static let densities: [CGFloat] = [1, 2]
    private static let framesOfADocument = 1...10

    /// `ImageLayout` gives ImageScaling the whole bitmap, the whole room and the factor 1
    /// (ImageLayout.java:180-190), so none of these can change a pixel.
    @Test(arguments: UnusedPart.allCases, densities)
    func aPartOfTheCommandThatACropDoesNotUsePaintsNothing(
      part: UnusedPart, density: CGFloat
    ) throws {
      let counts = try Self.counts(
        density: density,
        updates: Self.framesOfADocument.map { frame in
          { $0.show(nil, part.command(frame: frame)) }
        })

      #expect(counts == Array(repeating: 1, count: 1 + Self.framesOfADocument.count))
    }

    @Test(arguments: UnusedPart.allCases, densities)
    func aPartOfTheCommandThatACropDoesNotUseMovesNothing(
      part: UnusedPart, density: CGFloat
    ) throws {
      let shown = try Self.shown(density: density) { $0.show(nil, part.command(frame: 1)) }

      #expect(Self.shows(.landscape, shown, density: density))
    }

    @Test(arguments: densities)
    func aNewAlphaPaintsNothing(density: CGFloat) throws {
      let alphas: [Float] = [0.75, 0.5, 0.25, 0, 1]

      let counts = try Self.counts(
        density: density,
        updates: alphas.map { alpha in
          { $0.show(alpha: alpha) }
        })

      #expect(counts == Array(repeating: 1, count: 1 + alphas.count))
    }

    @Test func aNewAlphaIsSeen() throws {
      let faded: Float = 0.5

      let shown = try Self.shown(density: 1) { $0.show(alpha: faded) }

      let place = ImagePlace(.landscape, in: Self.box, .crop, density: 1)
      #expect(shown.difference(from: [place], alpha: faded) == nil)
    }

    @Test(arguments: densities)
    func anotherPictureIsPaintedOnce(density: CGFloat) throws {
      let portrait = try NSImage.ofFiveColours(.portrait)

      let counts = try Self.counts(density: density, updates: [{ $0.show(portrait) }])

      #expect(counts == [1, 2])
    }

    /// Two commands can come before the window paints: the second does not take back the first.
    @Test(arguments: UnusedPart.allCases, densities)
    func aPictureThatWaitsIsPaintedAfterAnUnusedPartChanges(
      part: UnusedPart, density: CGFloat
    ) throws {
      let portrait = try NSImage.ofFiveColours(.portrait)

      let shown = try Self.shown(density: density) { page in
        page.show(portrait)
        page.show(nil, part.command(frame: 1))
      }

      #expect(Self.shows(.portrait, shown, density: density))
    }

    /// From a crop and back to it: the last one is painted for its box again.
    @Test(arguments: otherScales, densities)
    func aPictureThatBecomesACropIsPainted(scale: ImageScale, density: CGFloat) throws {
      let counts = try Self.counts(
        density: density, updates: [{ $0.show(nil, .command(scale)) }, { $0.show() }])

      #expect(counts[2] == counts[1] + 1)
    }

    @Test(arguments: otherScales, densities)
    func anotherScaleTypeIsSeen(scale: ImageScale, density: CGFloat) throws {
      let shownInIt = try Self.shown(density: density) { $0.show(nil, .command(scale)) }
      let shownAsACropAgain = try Self.shown(density: density) { page in
        page.show(nil, .command(scale))
        page.display()
        page.show()
      }

      #expect(Self.shows(.landscape, scaledBy: scale, shownInIt, density: density))
      #expect(Self.shows(.landscape, shownAsACropAgain, density: density))
    }

    @Test(arguments: densities)
    func aNewSizeIsPaintedOnce(density: CGFloat) throws {
      let sizes = [CGSize(width: 60, height: 40), CGSize(width: 60, height: 30), Self.box.size]

      let counts = try Self.counts(
        density: density,
        updates: sizes.map { size in
          { $0.show(in: CGRect(origin: Self.box.origin, size: size)) }
        })

      #expect(counts == [1, 2, 3, 4])
    }

    /// How often the view was painted, after the window showed it and after each update.
    private static func counts(
      density: CGFloat, updates: [(ImageCommandPage) -> Void]
    ) throws -> [Int] {
      let page = ImageCommandPage(try .ofFiveColours(.landscape), in: box)
      return DensityWindow.showing(page.view, density: density) { _ in
        page.display()
        let first = page.paintCount
        return [first]
          + updates.map { update in
            update(page)
            page.display()
            return page.paintCount
          }
      }
    }

    /// What a window that has painted a crop shows after `update`.
    private static func shown(
      density: CGFloat, after update: (ImageCommandPage) -> Void
    ) throws -> PlacementPixels {
      let page = ImageCommandPage(try .ofFiveColours(.landscape), in: box)
      return try DensityWindow.showing(page.view, density: density) { screen in
        page.display()
        update(page)
        return try ImageDrawingOutput.layer.pixels(of: screen)
      }
    }
  }

  // MARK: - The rows

  extension ImageCropUpdateTests {
    private nonisolated static let otherScales = ImageScale.allCases.filter { $0 != .crop }

    enum UnusedPart: CaseIterable {
      case none, source, destination, scaleFactor, all

      /// Another value in each frame.
      func command(frame: Int) -> NativeSwiftImageDrawSnapshot {
        let step = CGFloat(frame)
        let source = CGRect(x: step, y: step, width: 20 + step, height: 10 + step)
        let destination = CGRect(x: -step, y: step, width: 30 + step, height: 50 - step)
        let scaleFactor = 1 + Float(frame) / 4
        return switch self {
        case .none: .command(.crop)
        case .source: .command(.crop, source: source)
        case .destination: .command(.crop, destination: destination)
        case .scaleFactor: .command(.crop, scaleFactor: scaleFactor)
        case .all:
          .command(.crop, source: source, destination: destination, scaleFactor: scaleFactor)
        }
      }
    }

    /// Whether the window shows `bitmap` where `ImageScaling` puts it in the box.
    private static func shows(
      _ bitmap: BitmapSize, scaledBy scale: ImageScale = .crop, _ page: PlacementPixels,
      density: CGFloat
    ) -> Bool {
      let place = ImagePlace(bitmap, in: box, scale, density: density)
      guard let painted = page.paintedBounds(pixelsPerPoint: 1), let visible = place.visiblePicture
      else { return false }
      // Where a pixel mixes two colours of the picture, half of the channel that tells an edge is left.
      let palenessOfMixedColours = 0.5 + PlacementPixels.colourRounding
      let part = page.pixelsOfPart(of: place, pixelsPerPoint: 1, tolerance: 0)
      return painted.farthestEdge(from: visible) <= palenessOfMixedColours && part.judged > 0
        && part.wrong == 0
    }
  }
#endif
