#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Foundation
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// What a real AppKit window composites mid-motion for an image whose alpha reads a box's width
  /// and for size-animating texts, checked against AndroidX's paint rules @eea249910d72.
  @MainActor @Suite struct NativeAppKitSizeAnimationPixelSpecTests {
    typealias Documents = SizeAnimationSpecDocuments
    typealias TextCell = SizeAnimatingTextCell

    /// The box's target width: alpha 0.8 once the motion lands.
    static let grownBoxWidth: Float = 80
    /// About 0.37 of the way to 80 on the default motion.
    static let imageMidMotionSeconds: TimeInterval = 0.11
    /// 8-bit channels and resampling the 4 px bitmap.
    static let alphaTolerance: Float = 0.03
    static let motionStartSeconds = SizeAnimationFrameClock.seconds(ofFrame: 1)
    static let settledSeconds = SizeAnimationFrameClock.seconds(
      ofFrame: SizeAnimationFrameClock.settledFrame)

    /// ImageLayout.java:76 recomputes the alpha from its variable every frame and :169-197 paints
    /// the bitmap with it, so the window shows the alpha of the width the box shows.
    @Test func midMotionAnImagePaintsTheAlphaOfTheWidthTheBoxShows() throws {
      let host = try AppKitSizeAnimationHost(
        document: Documents.imageWithAlphaFromABoxWidth(initialWidth: 0))
      defer { host.close() }
      #expect(host.session.setFloat(Self.grownBoxWidth, for: Documents.widthName))
      try host.showFrame(atSeconds: Self.motionStartSeconds)
      try host.showFrame(atSeconds: Self.motionStartSeconds + Self.imageMidMotionSeconds)
      let shownWidth = try host.bounds(of: Documents.boxID).width
      try #require(shownWidth > 0 && shownWidth < CGFloat(Self.grownBoxWidth), "box \(shownWidth)")

      let shownAlpha = try host.view.compositedPixels().largestBlackPaintAlpha()

      let expectedAlpha = Float(shownWidth) / Documents.alphaPerWidth
      #expect(
        abs(shownAlpha - expectedAlpha) <= Self.alphaTolerance,
        "alpha \(shownAlpha), box \(shownWidth) -> \(expectedAlpha)")
    }

    /// TextLayout.java:355-366: three wrapped lines stay laid out and are clipped by the height
    /// the box shows, so a collapsing box still shows the lines that fit it.
    @Test func aClippedThreeLineTextCollapsingShowsItsLinesInsideTheShownHeight() throws {
      let host = try AppKitSizeAnimationHost.showingText(
        Documents.text(
          TextCell.threeLineText, alignment: .start, overflow: NativeSwiftTextOverflow.clip,
          maximumLines: TextCell.threeLines, width: TextCell.initialSide,
          height: TextCell.initialSide))
      defer { host.close() }
      #expect(host.session.setFloat(TextCell.collapsedHeight, for: Documents.heightName))
      try host.showFrame(atSeconds: Self.motionStartSeconds)
      try host.showFrame(atSeconds: Self.motionStartSeconds + TextCell.widthMidMotionSeconds)
      let box = try host.bounds(of: Documents.textID)
      try #require(box.height > 0 && box.height < CGFloat(TextCell.initialSide), "box \(box)")

      let visible = try host.view.compositedPixels().ink()

      let shown = try #require(visible, "a \(box.height) pt box shows no line")
      #expect(shown.maxY <= box.maxY + TextCell.tolerance, "lines reach \(shown.maxY) in \(box)")
    }

    @Test(arguments: GrowingHeightTextCell.all)
    func growingLinesShowOnlyWhatTheShownHeightHolds(_ cell: GrowingHeightTextCell) throws {
      let host = try AppKitSizeAnimationHost.showingText(cell.document)
      defer { host.close() }
      if cell.rightToLeft { host.view.setLayoutDirectionOfTheTree(.rightToLeft) }
      #expect(host.session.setFloat(GrowingHeightTextCell.grownHeight, for: Documents.heightName))
      try host.showFrame(atSeconds: Self.motionStartSeconds)
      try host.showFrame(
        atSeconds: Self.motionStartSeconds + GrowingHeightTextCell.midMotionSeconds)
      let box = try host.bounds(of: Documents.textID)
      try #require(GrowingHeightTextCell.isMidMotion(box), "box \(box)")

      let visible = try host.view.compositedPixels().ink()
      try host.showFrame(atSeconds: Self.settledSeconds)
      let allLines = try #require(
        try host.view.compositedPixels().ink(), "the grown box shows no line")

      let shown = try #require(visible, "a \(box.height) pt box shows no line")
      #expect(shown.maxY <= box.maxY + TextCell.tolerance, "lines reach \(shown.maxY) in \(box)")
      // Otherwise nothing needed clipping and the cell proves nothing.
      #expect(allLines.maxY > box.maxY + TextCell.tolerance, "all lines end at \(allLines.maxY)")
    }

    @Test(arguments: TextCell.all)
    func midMotionATextShowsWhatTextLayoutPaintsInTheShownBox(_ cell: TextCell) throws {
      let host = try AppKitSizeAnimationHost.showingText(cell.document)
      defer { host.close() }
      if cell.rightToLeft { host.view.setLayoutDirectionOfTheTree(.rightToLeft) }
      try host.showFrame(atSeconds: 0)
      let initialBox = try host.bounds(of: Documents.textID)
      let initialInk = try host.view.compositedPixels().ink()

      #expect(host.session.setFloat(cell.written.value, for: cell.written.name))
      try host.showFrame(atSeconds: Self.motionStartSeconds)
      try host.showFrame(atSeconds: Self.motionStartSeconds + cell.midMotionSeconds)
      let box = try host.bounds(of: Documents.textID)
      let visible = try host.view.compositedPixels().ink()
      try host.showFrame(atSeconds: Self.settledSeconds)
      let settledBox = try host.bounds(of: Documents.textID)
      let settledInk = try host.view.compositedPixels().ink()

      let (referenceBox, referenceInk) =
        cell.axis == .width ? (settledBox, settledInk) : (initialBox, initialInk)
      let violations = cell.violations(
        box: box, reference: referenceInk, referenceBox: referenceBox, visible: visible)
      #expect(violations == [], "box \(box)")
    }
  }

  extension AppKitSizeAnimationHost {
    /// A host showing text `document` in a view of `SizeAnimationSpecDocuments.textDocumentSize`.
    static func showingText(_ document: Data) throws -> AppKitSizeAnimationHost {
      let host = try AppKitSizeAnimationHost(document: document)
      host.view.frame = NSRect(origin: .zero, size: SizeAnimationSpecDocuments.textDocumentSize)
      host.layOut()
      return host
    }
  }

  extension NSView {
    /// The view as its window composites it (masks and opacity included), a pixel a point.
    func compositedPixels() throws -> RenderedPixels {
      layoutSubtreeIfNeeded()
      window?.displayIfNeeded()
      let rootLayer = try #require(layer, "a window's content view is layer-backed")
      let (height, isFlipped) = (bounds.height, isFlipped)
      return try RenderedPixels(size: bounds.size) { context in
        // A flipped view's layer renders bottom row first; flip it back to rows from the top.
        if isFlipped {
          context.translateBy(x: 0, y: height)
          context.scaleBy(x: 1, y: -1)
        }
        rootLayer.render(in: context)
      }
    }

    /// Lays out this view and every view under it in `direction`, as in a right-to-left app.
    func setLayoutDirectionOfTheTree(_ direction: NSUserInterfaceLayoutDirection) {
      var pending: [NSView] = [self]
      while let next = pending.popLast() {
        next.userInterfaceLayoutDirection = direction
        pending.append(contentsOf: next.subviews)
      }
    }
  }
#endif
