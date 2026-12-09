#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Foundation
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// In a real AppKit window, a canvas drawing a box's measured width inks the width the box
  /// shows on every frame (AndroidX Component.java:842-846, CoreDocument.java:2433-2487
  /// @eea249910d72), and the final width as soon as a host event lands the motion.
  @MainActor @Suite struct NativeAppKitSizeAnimationPaintSpecTests {
    typealias Documents = NativeSizeAnimationTestDocuments

    /// The canvas rasterizes a fractional width to whole pixels: one column either way.
    static let pixelTolerance: CGFloat = 1
    static let writtenWidth = AppKitSizeAnimationHost.writtenBoxWidth

    /// A box at `Documents.initialMeasuredBoxWidth` and a canvas inking its measured width.
    static func boxAndCanvas(
      hostConditions: NativeMacHostConditions = .activeAppWithMotion
    ) throws -> AppKitSizeAnimationHost {
      try AppKitSizeAnimationHost(
        document: Documents.boxInAFixedBoxBesideACanvas(
          initialWidth: Documents.initialMeasuredBoxWidth),
        hostConditions: hostConditions)
    }

    /// Writes `writtenWidth` on frame 1 and shows frame 2, inside the default 300 ms motion
    /// (AnimationSpec.java:43); returns the width the box shows there.
    static func startMotion(_ host: AppKitSizeAnimationHost) throws -> CGFloat {
      #expect(host.session.setFloat(writtenWidth, for: sizeAnimationHostValueName))
      try host.showFrame(1)
      try host.showFrame(2)
      return try host.boxBounds().width
    }

    /// Whether `shown` is strictly between the motion's ends, so the motion is running.
    static func isMidMotion(_ shown: CGFloat) -> Bool {
      let ends = [CGFloat(writtenWidth), CGFloat(Documents.initialMeasuredBoxWidth)]
      return shown > ends.min() ?? 0 && shown < ends.max() ?? 0
    }

    /// Whether the canvas inks `width` columns from its left edge.
    static func inks(_ ink: CGRect?, width: CGFloat) -> Bool {
      guard let ink else { return false }
      return abs(ink.width - width) <= pixelTolerance
    }

    @Test func midMotionTheCanvasInksTheWidthTheBoxShows() throws {
      let host = try Self.boxAndCanvas()
      defer { host.close() }

      let shown = try Self.startMotion(host)

      try #require(Self.isMidMotion(shown), "the box shows \(shown)")
      let ink = try host.view.drawnInk()
      #expect(Self.inks(ink, width: shown), "inked \(String(describing: ink)), box \(shown)")
    }

    /// Host events that land a running motion: the documented contract
    /// (docs/design/RC_CONFORMANCE.md:183-186) is that it lands when its clock stops.
    enum LandingEvent: CaseIterable, CustomTestStringConvertible {
      case appResignsActive, reduceMotionTurnsOn

      var testDescription: String { "\(self)" }
    }

    @Test(arguments: LandingEvent.allCases)
    func aLandedMotionInksTheFinalWidthRightAfterTheEvent(_ event: LandingEvent) throws {
      let (reduceMotion, appIsInactive) = (NativeTestSwitch(), NativeTestSwitch())
      let host = try Self.boxAndCanvas(
        hostConditions: .switchable(reducesMotion: reduceMotion, appIsInactive: appIsInactive))
      defer { host.close() }
      try #require(Self.isMidMotion(try Self.startMotion(host)))

      switch event {
      case .appResignsActive:
        appIsInactive.isOn = true
        host.postAppResignedActive()
      case .reduceMotionTurnsOn:
        reduceMotion.isOn = true
        host.postAccessibilityDisplayOptionsChanged()
      }

      let ink = try host.view.drawnInk()
      #expect(try host.boxBounds().width == CGFloat(Self.writtenWidth))
      #expect(Self.inks(ink, width: CGFloat(Self.writtenWidth)), "inked \(String(describing: ink))")
    }

    @Test func leavingTheWindowMidMotionInksTheFinalWidth() throws {
      let host = try Self.boxAndCanvas()
      defer { host.close() }
      try #require(Self.isMidMotion(try Self.startMotion(host)))

      host.leaveTheWindow()

      let ink = try host.view.drawnInk()
      #expect(Self.inks(ink, width: CGFloat(Self.writtenWidth)), "inked \(String(describing: ink))")
    }

    /// A window resize re-measures the root and keeps the box's motion (CoreDocument.java:2327-2333,
    /// Component.java:816-818); the canvas still inks what the box shows.
    @Test func aWindowResizeMidMotionKeepsTheCanvasOnTheShownWidth() throws {
      let host = try Self.boxAndCanvas()
      defer { host.close() }
      try #require(Self.isMidMotion(try Self.startMotion(host)))

      host.view.frame = NSRect(origin: .zero, size: sizeAnimationResizedViewport)
      host.layOut()

      let shown = try host.boxBounds().width
      let ink = try host.view.drawnInk()
      #expect(Self.inks(ink, width: shown), "inked \(String(describing: ink)), box \(shown)")
    }

    // MARK: (e) Text

    /// A one-word right-to-left run narrower than every width the motion shows.
    struct RunAlignment: CustomTestStringConvertible, Sendable {
      let alignment: NativeSwiftTextAlignment
      /// Where AndroidX puts the run in the shown content width `contentWidth` for a run
      /// `runWidth` wide (TextLayout.java:339-353: by the alignment value, not the direction).
      let runStart: @Sendable (_ contentWidth: CGFloat, _ runWidth: CGFloat) -> CGFloat

      var testDescription: String { "\(alignment)" }
    }

    nonisolated static let runAlignments = [
      RunAlignment(alignment: .start, runStart: { _, _ in 0 }),
      RunAlignment(alignment: .center, runStart: { content, run in (content - run) / 2 }),
      RunAlignment(alignment: .end, runStart: { content, run in content - run }),
    ]

    /// Glyph side bearings put a run's ink a little inside its advance box.
    static let sideBearingTolerance: CGFloat = 2

    @Test(arguments: runAlignments)
    func aRightToLeftSingleLineMidMotionSitsWhereItsAlignmentPutsItInTheShownBox(
      _ run: RunAlignment
    ) throws {
      let host = try AppKitSizeAnimationHost(
        document: Documents.textWithAHostWidth(
          alignment: run.alignment, maximumLines: 1, text: Documents.rightToLeftWord))
      defer { host.close() }
      #expect(
        host.session.setFloat(
          Documents.narrowerTextBoxWidth, for: Documents.measuredBoxWidthName))
      try host.showFrame(Documents.textWidthWriteFrame)
      try host.showFrame(Documents.textMidAnimationFrame)
      let textBox = try host.bounds(of: Documents.textID)
      try #require(textBox.width > CGFloat(Documents.narrowerTextBoxWidth), "the box animates")

      let ink = try #require(try host.view.drawnInk())

      let inkStart = ink.minX - textBox.minX
      let expectedStart = run.runStart(textBox.width, ink.width)
      #expect(
        abs(inkStart - expectedStart) <= Self.sideBearingTolerance,
        "run at \(inkStart), expected \(expectedStart) in \(textBox.width)")
    }

    /// AndroidX lays wrapped lines out at the target height (TextLayout.java:520-540) and clips
    /// them to the shown content height unless the overflow is VISIBLE (TextLayout.java:355-366),
    /// so a growing box shows only the lines that fit it so far.
    @Test(arguments: [
      NativeSwiftTextOverflow.clip, NativeSwiftTextOverflow.ellipsis,
      NativeSwiftTextOverflow.visible,
    ])
    func wrappedLinesClipToTheShownHeightWhileTheHeightGrows(overflow: Int) throws {
      let host = try AppKitSizeAnimationHost(
        document: TextWithAHostHeight.document(overflow: overflow))
      defer { host.close() }
      #expect(host.session.setFloat(TextWithAHostHeight.grownHeight, for: TextWithAHostHeight.name))
      try host.showFrame(Documents.textWidthWriteFrame)
      try host.showFrame(Documents.textMidAnimationFrame)
      let textBox = try host.bounds(of: TextWithAHostHeight.textID)
      try #require(
        textBox.height > CGFloat(TextWithAHostHeight.initialHeight)
          && textBox.height < CGFloat(TextWithAHostHeight.grownHeight), "the height animates")

      let visibleLinesBottom = try host.view.visibleTextBottom(within: textBox)

      if overflow == NativeSwiftTextOverflow.visible {
        #expect(visibleLinesBottom > textBox.height + Self.pixelTolerance, "lines overflow")
      } else {
        #expect(
          visibleLinesBottom <= textBox.height + Self.pixelTolerance,
          "lines reach \(visibleLinesBottom) in a box \(textBox.height) tall")
      }
    }
  }

  /// A text of four one-word lines, as wide as fits one word, as tall as the float named `name`.
  enum TextWithAHostHeight {
    static let textID = 12
    static let stringID = 574
    static let heightID = 575
    static let name = "textHeight"
    static let text = NativeSizeAnimationTestDocuments.wrappingText
    static let lines = NativeSizeAnimationTestDocuments.wrappingTextLines
    static let width = NativeSizeAnimationTestDocuments.initialMeasuredBoxWidth
    /// A height for one 16 pt line, then one tall enough for all four.
    static let initialHeight: Float = 20
    static let grownHeight: Float = 80
    static let fontSize: Float = 16
    private static let normalStyle = 0
    private static let normalWeight: Float = 400
    private static let noFontFamily = -1
    private static let noLayoutAnimation = -1
    private static let rootID = 1

    static func document(overflow: Int) -> Data {
      typealias Op = NativeSwiftWireOpcode
      let side = sizeAnimationDocumentSize
      let wire = NativeTestWire()
      wire.header(width: Int(side.width), height: Int(side.height))
      wire.u8(Op.dataText).int(stringID).utf8(text)
      wire.u8(Op.dataFloat).int(heightID).float(initialHeight)
        .named(heightID, NativeTestWire.NamedType.float, name)
      wire.u8(Op.layoutRoot).int(rootID)
      wire.u8(Op.layoutText).int(textID).int(noLayoutAnimation).int(stringID)
        .int(NativeTestDocuments.opaqueBlack)
      wire.float(fontSize).int(normalStyle).float(normalWeight).int(noFontFamily)
        .int(NativeSwiftTextAlignment.left.rawValue).int(overflow).int(lines)
      wire.u8(Op.modifierWidth).int(NativeSwiftDimensionType.exact).float(width)
      wire.u8(Op.modifierHeight).int(NativeSwiftDimensionType.exact)
        .float(Float(bitPattern: NativeSwiftFloatExpression.referenceWord(UInt32(heightID))))
      wire.u8(Op.containerEnd)
      wire.u8(Op.containerEnd)
      return wire.data
    }
  }

  extension NSView {
    /// The full-height box of the columns this view and its subviews ink, in its coordinates,
    /// after the layout pass a window runs before it displays.
    func drawnInk() throws -> CGRect? {
      layoutSubtreeIfNeeded()
      let image = try renderedImage()
      return try DrawnInk.columns(size: bounds.size) { context in
        context.draw(image, in: CGRect(origin: .zero, size: bounds.size))
      }
    }

    /// The lowest row a text label under this view inks inside its mask, in `textBox`'s
    /// coordinates: what the window shows of its lines.
    func visibleTextBottom(within textBox: CGRect) throws -> CGFloat {
      layoutSubtreeIfNeeded()
      var pending: [NSView] = [self]
      var bottom: CGFloat = 0
      while let next = pending.popLast() {
        pending.append(contentsOf: next.subviews)
        guard let label = next as? NSTextField, !label.stringValue.isEmpty else { continue }
        let inkRows = try label.inkedRows()
        let labelFrame = label.convert(label.bounds, to: self)
        let mask = label.layer?.mask.map { label.convert($0.frame, to: self) }
        let inkTop = labelFrame.minY + inkRows.lowerBound
        let inkBottom = labelFrame.minY + inkRows.upperBound
        let shownBottom = mask.map { min(inkBottom, $0.maxY) } ?? inkBottom
        if shownBottom > inkTop { bottom = max(bottom, shownBottom - textBox.minY) }
      }
      return bottom
    }

    /// The rows from the top this view inks, read as the columns of its image turned a quarter.
    fileprivate func inkedRows() throws -> ClosedRange<CGFloat> {
      let image = try renderedImage()
      let turned = CGSize(width: bounds.height, height: bounds.width)
      let ink = try #require(
        try DrawnInk.columns(size: turned) { context in
          context.translateBy(x: turned.width, y: 0)
          context.rotate(by: .pi / 2)
          context.draw(image, in: CGRect(origin: .zero, size: bounds.size))
        })
      return ink.minX...ink.maxX
    }

    private func renderedImage() throws -> CGImage {
      let bitmap = try #require(bitmapImageRepForCachingDisplay(in: bounds))
      cacheDisplay(in: bounds, to: bitmap)
      return try #require(bitmap.cgImage)
    }
  }
#endif
