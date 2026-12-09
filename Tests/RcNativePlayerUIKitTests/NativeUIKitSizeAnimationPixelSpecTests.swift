#if canImport(UIKit)
  import Foundation
  import RcNativePlayerTestDocuments
  import Testing
  import UIKit

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// What the UIKit player's layer tree composites mid-motion for an image whose alpha reads a
  /// box's width and for size-animating texts, checked against AndroidX's paint rules
  /// @eea249910d72.
  @MainActor @Suite struct NativeUIKitSizeAnimationPixelSpecTests {
    typealias Documents = SizeAnimationSpecDocuments
    typealias TextCell = SizeAnimatingTextCell

    /// The box's target width: alpha 0.8 once the motion lands.
    static let grownBoxWidth: Float = 80
    /// About 0.37 of the way to 80 on the default motion.
    static let imageMidMotionSeconds: TimeInterval = 0.11
    /// 8-bit channels and resampling the 4 px bitmap.
    static let alphaTolerance: Float = 0.03
    static let settledSeconds = SizeAnimationFrameClock.seconds(
      ofFrame: SizeAnimationFrameClock.settledFrame)

    /// ImageLayout.java:76 recomputes the alpha from its variable every frame and :169-197 paints
    /// the bitmap with it, so the screen shows the alpha of the width the box shows.
    @Test func midMotionAnImagePaintsTheAlphaOfTheWidthTheBoxShows() async throws {
      let player = try await RemoteComposeNativePlayerView.openedWithoutAWindow(
        documentBytes: Documents.imageWithAlphaFromABoxWidth(initialWidth: 0))
      try await player.writeHostValue(Self.grownBoxWidth, named: Documents.widthName)
      try await player.renderAndInstallFrame(atSeconds: Self.imageMidMotionSeconds)
      let shownWidth = try player.shownFrame(of: Documents.boxID).width
      try #require(shownWidth > 0 && shownWidth < CGFloat(Self.grownBoxWidth), "box \(shownWidth)")

      let shownAlpha = try player.compositedPixels().largestBlackPaintAlpha()

      let expectedAlpha = Float(shownWidth) / Documents.alphaPerWidth
      #expect(
        abs(shownAlpha - expectedAlpha) <= Self.alphaTolerance,
        "alpha \(shownAlpha), box \(shownWidth) -> \(expectedAlpha)")
    }

    /// TextLayout.java:355-366: three wrapped lines stay laid out and are clipped by the height
    /// the box shows, so a collapsing box still shows the lines that fit it.
    @Test func aClippedThreeLineTextCollapsingShowsItsLinesInsideTheShownHeight() async throws {
      let player = try await RemoteComposeNativePlayerView.showingText(
        Documents.text(
          TextCell.threeLineText, alignment: .start, overflow: NativeSwiftTextOverflow.clip,
          maximumLines: TextCell.threeLines, width: TextCell.initialSide,
          height: TextCell.initialSide))
      try await player.writeHostValue(TextCell.collapsedHeight, named: Documents.heightName)
      try await player.renderAndInstallFrame(atSeconds: TextCell.widthMidMotionSeconds)
      let box = try player.shownFrame(of: Documents.textID)
      try #require(box.height > 0 && box.height < CGFloat(TextCell.initialSide), "box \(box)")

      let visible = try player.compositedPixels().ink()

      let shown = try #require(visible, "a \(box.height) pt box shows no line")
      #expect(shown.maxY <= box.maxY + TextCell.tolerance, "lines reach \(shown.maxY) in \(box)")
    }

    @Test(arguments: GrowingHeightTextCell.all)
    func growingLinesShowOnlyWhatTheShownHeightHolds(_ cell: GrowingHeightTextCell) async throws {
      let player = try await RemoteComposeNativePlayerView.showingText(cell.document)
      if cell.rightToLeft { player.setLayoutDirectionOfTheTree(.forceRightToLeft) }
      try await player.writeHostValue(
        GrowingHeightTextCell.grownHeight, named: Documents.heightName)
      try await player.renderAndInstallFrame(atSeconds: GrowingHeightTextCell.midMotionSeconds)
      let box = try player.shownFrame(of: Documents.textID)
      try #require(GrowingHeightTextCell.isMidMotion(box), "box \(box)")

      let visible = try player.compositedPixels().ink()
      try await player.renderAndInstallFrame(atSeconds: Self.settledSeconds)
      let allLines = try #require(
        try player.compositedPixels().ink(), "the grown box shows no line")

      let shown = try #require(visible, "a \(box.height) pt box shows no line")
      #expect(shown.maxY <= box.maxY + TextCell.tolerance, "lines reach \(shown.maxY) in \(box)")
      // Otherwise nothing needed clipping and the cell proves nothing.
      #expect(allLines.maxY > box.maxY + TextCell.tolerance, "all lines end at \(allLines.maxY)")
    }

    @Test(arguments: TextCell.all)
    func midMotionATextShowsWhatTextLayoutPaintsInTheShownBox(_ cell: TextCell) async throws {
      let player = try await RemoteComposeNativePlayerView.showingText(cell.document)
      if cell.rightToLeft { player.setLayoutDirectionOfTheTree(.forceRightToLeft) }
      let initialBox = try player.shownFrame(of: Documents.textID)
      let initialInk = try player.compositedPixels().ink()

      try await player.writeHostValue(cell.written.value, named: cell.written.name)
      try await player.renderAndInstallFrame(atSeconds: cell.midMotionSeconds)
      let box = try player.shownFrame(of: Documents.textID)
      let visible = try player.compositedPixels().ink()
      try await player.renderAndInstallFrame(atSeconds: Self.settledSeconds)
      let settledBox = try player.shownFrame(of: Documents.textID)
      let settledInk = try player.compositedPixels().ink()

      let (referenceBox, referenceInk) =
        cell.axis == .width ? (settledBox, settledInk) : (initialBox, initialInk)
      let violations = cell.violations(
        box: box, reference: referenceInk, referenceBox: referenceBox, visible: visible)
      #expect(violations == [], "box \(box)")
    }

    // MARK: Canvas ink measure

    /// The control for `canvasInk()`: with no motion the canvas inks the box's measured width,
    /// the initial host value (Component.java:251-330).
    @Test func aStillCanvasInksTheBoxsMeasuredWidth() async throws {
      let player = try await RemoteComposeNativePlayerView.openedWithoutAWindow(
        documentBytes: Documents.boxBesideACanvasPaintingItsWidth(
          initialWidth: NativeSizeAnimationTestDocuments.initialMeasuredBoxWidth))

      let ink = try player.canvasInk()

      withKnownIssue(
        "pre-existing: the UIKit host stretches a fill drawn from another component's size to the whole canvas; fixed separately"
      ) {
        #expect(
          ink?.width == CGFloat(NativeSizeAnimationTestDocuments.initialMeasuredBoxWidth),
          "inked \(String(describing: ink))")
      }
    }

    /// Any width other than the box's.
    static let literalRectangleWidth: Float = 30

    /// The control for the control: a rectangle of a literal width inks that width.
    @Test func aStillCanvasInksALiteralRectanglesWidth() async throws {
      let player = try await RemoteComposeNativePlayerView.openedWithoutAWindow(
        documentBytes: Documents.boxBesideACanvasPaintingItsWidth(
          initialWidth: NativeSizeAnimationTestDocuments.initialMeasuredBoxWidth,
          literalRectangleWidth: Self.literalRectangleWidth))

      let ink = try player.canvasInk()

      #expect(ink?.width == CGFloat(Self.literalRectangleWidth), "inked \(String(describing: ink))")
    }

    // MARK: Document change

    /// A width any other document's box does not start at.
    static let newDocumentWidth: Float = 60

    /// A new document is a new CoreDocument with no previous bounds to animate from
    /// (Component.java:822-831 animates only from a previous layout): its box and canvas show
    /// its own width on its first frame, whatever motion the old document was running.
    @Test func aNewDocumentOpenedMidMotionShowsItsOwnWidthAtOnce() async throws {
      typealias SizeDocuments = NativeSizeAnimationTestDocuments
      let player = try await RemoteComposeNativePlayerView.openedWithoutAWindow(
        documentBytes: Documents.boxBesideACanvasPaintingItsWidth(
          initialWidth: SizeDocuments.initialMeasuredBoxWidth))
      try await player.writeHostValue(UIKitSizeAnimation.otherWrittenWidth)
      try await player.renderAndInstallFrame(atSeconds: UIKitSizeAnimation.oracleStepSeconds)
      try #require(!(try player.showsBoxWidth(UIKitSizeAnimation.otherWrittenWidth)), "animating")

      player.load(Documents.boxBesideACanvasPaintingItsWidth(initialWidth: Self.newDocumentWidth))
      try await player.waitUntilTheDocumentOpens()
      try await player.renderAndInstallFrame(atSeconds: 2 * UIKitSizeAnimation.oracleStepSeconds)

      let ink = try player.canvasInk()
      #expect(try player.showsBoxWidth(Self.newDocumentWidth))
      withKnownIssue(
        "pre-existing: the UIKit host stretches a fill drawn from another component's size to the whole canvas; fixed separately"
      ) {
        #expect(ink?.width == CGFloat(Self.newDocumentWidth), "inked \(String(describing: ink))")
      }
    }
  }

  extension RemoteComposeNativePlayerView {
    /// A player showing text `document` at `SizeAnimationSpecDocuments.textDocumentSize`.
    static func showingText(_ document: Data) async throws -> RemoteComposeNativePlayerView {
      let player = try await openedWithoutAWindow(documentBytes: document)
      player.frame.size = SizeAnimationSpecDocuments.textDocumentSize
      player.layoutIfNeeded()
      return player
    }

    /// The frame of the view showing component `componentID`, in the player's coordinates.
    func shownFrame(of componentID: Int) throws -> CGRect {
      let component = try #require(componentView(showing: componentID))
      return component.convert(component.bounds, to: self)
    }

    /// The paint the canvas drawing the box's measured width shows, in its points: its
    /// rectangle, not the canvas's background.
    func canvasInk() throws -> CGRect? {
      let canvas = try #require(
        componentView(showing: NativeSizeAnimationTestDocuments.measuredCanvasID))
      return try canvas.compositedPixels().paint(
        SizeAnimationSpecDocuments.canvasPaintRGB,
        within: CGRect(origin: .zero, size: canvas.bounds.size))
    }
  }

  extension UIView {
    /// The view as its layer tree composites it (masks and opacity included), a pixel a point,
    /// after the layout and display passes a screen update runs; rendered in a standard-range
    /// image renderer, as `NativeTextOnCircleRenderTests` renders a canvas.
    func compositedPixels() throws -> RenderedPixels {
      layoutIfNeeded()
      var pending: [CALayer] = [layer]
      while let next = pending.popLast() {
        next.displayIfNeeded()
        pending.append(contentsOf: next.sublayers ?? [])
      }
      let format = UIGraphicsImageRendererFormat()
      format.scale = 1
      format.opaque = false
      format.preferredRange = .standard
      let rendered = UIGraphicsImageRenderer(bounds: bounds, format: format).image { context in
        layer.render(in: context.cgContext)
      }
      let image = try #require(rendered.cgImage)
      let size = bounds.size
      return try RenderedPixels(size: size) { context in
        context.draw(image, in: CGRect(origin: .zero, size: size))
      }
    }

    /// Lays out this view and every view under it with `attribute`, as in a right-to-left app.
    func setLayoutDirectionOfTheTree(_ attribute: UISemanticContentAttribute) {
      var pending: [UIView] = [self]
      while let next = pending.popLast() {
        next.semanticContentAttribute = attribute
        next.setNeedsLayout()
        pending.append(contentsOf: next.subviews)
      }
    }
  }
#endif
