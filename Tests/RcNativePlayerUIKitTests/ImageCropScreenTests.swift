#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerUIKit

  /// A crop whose window goes to a screen of another density, or that goes to another window.
  @MainActor @Suite(.serialized) struct ImageCropScreenTests {
    @Test(arguments: Move.all, Route.allCases)
    func aCropIsPaintedOnceForAnotherDensity(move: Move, route: Route) throws {
      let page = ImageCommandPage(try .ofFiveColours(.landscape), in: move.box)

      let counts = try route.showing(page, at: move.from, thenAt: move.to) { _ in
        page.paintCount
      }

      #expect(counts == [1, 2])
    }

    @Test(arguments: Move.all, Route.allCases)
    func aCropStandsInTheWholePixelsOfTheNewDensity(move: Move, route: Route) throws {
      let page = ImageCommandPage(try .ofFiveColours(.landscape), in: move.box)

      let shown = try route.showing(page, at: move.from, thenAt: move.to) {
        try ImageDrawingOutput.layer.pixels(of: $0)
      }

      let last = try #require(shown.last)
      #expect(last.paintedBounds(pixelsPerPoint: 1) == move.pixels)
      let place = ImagePlace(.landscape, in: move.box, .crop, density: move.to)
      let part = last.pixelsOfPart(of: place, pixelsPerPoint: 1, tolerance: 0)
      #expect(part.judged > 0)
      #expect(part.wrong == 0)
    }

    /// The window comes back before it paints: the painted picture is still right.
    @Test func aDensityThatIsTakenBackLeavesTheCropInItsPixels() throws {
      let move = Move.toRetina
      let page = ImageCommandPage(try .ofFiveColours(.landscape), in: move.box)
      let screen = ChangingScreen(page.view, density: move.to)
      defer { screen.close() }
      page.display()

      screen.change(to: move.from)
      screen.change(to: move.to)

      let shown = try ImageDrawingOutput.layer.pixels(of: screen.view)
      #expect(shown.paintedBounds(pixelsPerPoint: 1) == move.pixels)
    }

    @Test(arguments: Move.all)
    func anotherPictureOnAnotherScreenIsPaintedOnce(move: Move) throws {
      let page = ImageCommandPage(try .ofFiveColours(.landscape), in: move.box)
      let screen = ChangingScreen(page.view, density: move.from)
      defer { screen.close() }
      page.display()
      let first = page.paintCount

      page.show(try .ofFiveColours(.portrait))
      screen.change(to: move.to)
      page.display()

      #expect(first == 1)
      #expect(page.paintCount == 2)
    }

    /// It is painted for the pixels of the window at once. Core Animation may ask for another.
    @Test(arguments: ZoomedParent.allCases, zooms)
    func aCropFirstShownZoomedIsPaintedAtMostOnceMoreAtFullSize(
      parent: ZoomedParent, zoomed: CGFloat
    ) throws {
      let page = ImageCommandPage(try .ofFiveColours(.landscape), in: Self.boxInAZoomedParent)
      let root = parent.root(around: page.view)

      let counts = DensityWindow.showing(root, density: 1) { _ in
        [zoomed, 1].map { scale in
          parent.zoom(root, to: scale)
          page.display()
          return page.paintCount
        }
      }

      #expect(counts.first == 1)
      #expect(try #require(counts.last) <= 2)
    }

    @Test(arguments: ZoomedParent.allCases, zooms)
    func aCropFirstShownZoomedFillsItsPixelsAtFullSize(
      parent: ZoomedParent, zoomed: CGFloat
    ) throws {
      let box = Self.boxInAZoomedParent
      let page = ImageCommandPage(try .ofFiveColours(.landscape), in: box)
      let root = parent.root(around: page.view)

      let shown = try DensityWindow.showing(root, density: 1) { screen in
        parent.zoom(root, to: zoomed)
        page.display()
        parent.zoom(root, to: 1)
        return try ImageDrawingOutput.layer.pixels(of: screen)
      }

      #expect(shown.paintedBounds(pixelsPerPoint: 1) == box)
      let place = ImagePlace(.landscape, in: box, .crop, density: 1)
      #expect(shown.pixelsOfPart(of: place, pixelsPerPoint: 1, tolerance: 0).wrong == 0)
    }

    /// The zoom of one axis says nothing about the other. The box is no whole number of pixels long
    /// along the smaller one, and there the picture is no longer than the box.
    @Test(arguments: [
      (CGSize(width: 1, height: 0.25), BitmapSize.landscape),
      (CGSize(width: 0.25, height: 1), .portrait),
    ])
    func aCropFirstShownSmallerAlongOneAxisFillsItsPixelsAtFullSize(
      zoomed: CGSize, bitmap: BitmapSize
    ) throws {
      let box = CGRect(x: 10, y: 10, width: 41, height: 43)
      let page = ImageCommandPage(try .ofFiveColours(bitmap), in: box)
      let root = ZoomedParent.boundsOfAView.root(around: page.view)
      let size = root.frame.size
      root.setBoundsSize(
        CGSize(width: size.width / zoomed.width, height: size.height / zoomed.height))

      let shown = try DensityWindow.showing(root, density: 1) { screen in
        page.display()
        root.setBoundsSize(size)
        return try ImageDrawingOutput.layer.pixels(of: screen)
      }

      #expect(shown.paintedBounds(pixelsPerPoint: 1) == box)
    }

    typealias ZoomedParent = ImageDrawingDensityTests.ZoomedParent
    private nonisolated static let zooms: [CGFloat] = [0.25, 0.5, 1.5, 2]
    /// In the page also where it is twice as large.
    private static let boxInAZoomedParent = CGRect(x: 44, y: 84, width: 31, height: 33)
  }

  // MARK: - The rows

  extension ImageCropScreenTests {
    struct Move: CustomTestStringConvertible {
      let from: CGFloat
      let to: CGFloat
      /// Whole pixels at `to`.
      let box: CGRect

      private static let onWholePoints = CGRect(x: 20, y: 20, width: 40, height: 30)
      private static let onHalfPoints = CGRect(x: 20.5, y: 20.5, width: 40.5, height: 30.5)

      static let toRetina = Move(from: 1, to: 2, box: onWholePoints)
      static let all = [
        toRetina,
        Move(from: 2, to: 1, box: onWholePoints),
        Move(from: 1, to: 1.5, box: onWholePoints),
        Move(from: 1.5, to: 3, box: onWholePoints),
        // Between two pixels of the first screen.
        Move(from: 1, to: 2, box: onHalfPoints),
      ]

      var pixels: CGRect { box.scaled(by: to) }

      var testDescription: String { "\(from) to \(to) pixels a point, \(box.width) points wide" }
    }

    /// How a view gets to another density.
    enum Route: CaseIterable {
      case sameWindow, straightIntoAnotherWindow, throughNoWindow

      /// What `look` finds on the screen after `page` was painted at each density.
      @MainActor func showing<Look>(
        _ page: ImageCommandPage, at first: CGFloat, thenAt second: CGFloat,
        _ look: (NSView) throws -> Look
      ) throws -> [Look] {
        func painted(on screen: NSView) throws -> Look {
          page.display()
          return try look(screen)
        }

        switch self {
        case .sameWindow:
          let screen = ChangingScreen(page.view, density: first)
          defer { screen.close() }
          let before = try painted(on: screen.view)
          screen.change(to: second)
          return [before, try painted(on: screen.view)]
        case .straightIntoAnotherWindow:
          return try DensityWindow.showing(page.view, density: first) {
            let before = try painted(on: $0)
            return [before, try DensityWindow.showing(page.view, density: second, painted)]
          }
        case .throughNoWindow:
          let before = try DensityWindow.showing(page.view, density: first, painted)
          page.view.removeFromSuperview()
          return [before, try DensityWindow.showing(page.view, density: second, painted)]
        }
      }
    }
  }

  // MARK: - The window

  /// A window that goes from a screen of one density to one of another, and is never on either.
  @MainActor private final class ChangingScreen {
    private final class Window: NSWindow {
      var pixelsPerPoint: CGFloat = 1

      override var backingScaleFactor: CGFloat { pixelsPerPoint }
    }

    /// Shows the page with a point for each pixel of the screen.
    let view = NSView()
    private let page: NSView
    private let window: Window

    init(_ page: NSView, density: CGFloat) {
      self.page = page
      page.frame = ImagePlacementDocument.pageFrame
      window = Window(
        contentRect: page.frame, styleMask: .borderless, backing: .buffered, defer: true)
      window.isReleasedWhenClosed = false
      window.pixelsPerPoint = density
      view.wantsLayer = true
      view.addSubview(page)
      window.contentView = view
      fit(density)
    }

    /// AppKit tells every view of a window whose screen has another density.
    func change(to density: CGFloat) {
      window.pixelsPerPoint = density
      fit(density)
      Self.tell(view)
    }

    func close() {
      window.contentView = nil
      window.close()
      CATransaction.flush()
    }

    private func fit(_ density: CGFloat) {
      let size = page.frame.scaled(by: density).size
      window.setContentSize(size)
      view.setFrameSize(size)
      view.layer?.sublayerTransform = CATransform3DMakeScale(density, density, 1)
    }

    private static func tell(_ view: NSView) {
      view.viewDidChangeBackingProperties()
      view.subviews.forEach(tell)
    }
  }
#endif
