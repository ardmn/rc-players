#if canImport(UIKit)
  import Foundation
  import RcNativePlayerTestDocuments
  import Testing
  import UIKit

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// The UIKit player's canvas inks the width a size-animating box shows on every frame (AndroidX
  /// Component.java:842-846, CoreDocument.java:2433-2487@eea249910d72), and the final width as
  /// soon as a host event lands the motion; its texts are placed and clipped in the shown box.
  @MainActor @Suite struct NativeUIKitSizeAnimationPaintSpecTests {
    typealias Documents = NativeSizeAnimationTestDocuments

    /// The canvas rasterizes a fractional width to whole pixels: one column either way.
    static let pixelTolerance: CGFloat = 1
    /// Glyph side bearings put a run's ink a little inside its advance box.
    static let sideBearingTolerance: CGFloat = 2
    static let writtenWidth = UIKitSizeAnimation.otherWrittenWidth
    /// The first frame after the write's own one, inside the default 300 ms motion.
    static let midMotionSeconds = UIKitSizeAnimation.oracleStepSeconds

    /// A player showing a box at `Documents.initialMeasuredBoxWidth` and a canvas inking its width.
    static func boxAndCanvas(hostRendersFrames: Bool = true) async throws
      -> RemoteComposeNativePlayerView
    {
      try await RemoteComposeNativePlayerView.openedWithoutAWindow(
        documentBytes: Documents.boxInAFixedBoxBesideACanvas(
          initialWidth: Documents.initialMeasuredBoxWidth),
        hostRendersFrames: hostRendersFrames)
    }

    /// Whether `shown` is strictly between the motion's ends, so the motion is running.
    static func isMidMotion(_ shown: CGFloat?) -> Bool {
      guard let shown else { return false }
      let ends = [CGFloat(writtenWidth), CGFloat(Documents.initialMeasuredBoxWidth)]
      return shown > ends.min() ?? 0 && shown < ends.max() ?? 0
    }

    static func inks(_ ink: CGRect?, width: CGFloat?) -> Bool {
      guard let ink, let width else { return false }
      return abs(ink.width - width) <= pixelTolerance
    }

    @Test func midMotionTheCanvasInksTheWidthTheBoxShows() async throws {
      let player = try await Self.boxAndCanvas()
      try await player.writeHostValue(Self.writtenWidth)

      try await player.renderAndInstallFrame(atSeconds: Self.midMotionSeconds)

      let shown = player.shownBoxWidth
      try #require(Self.isMidMotion(shown), "the box shows \(String(describing: shown))")
      let ink = try player.canvasInk()
      #expect(
        Self.inks(ink, width: shown),
        "inked \(String(describing: ink)), box \(String(describing: shown))")
    }

    /// Reduce Motion lands a running motion on the next frame (docs/design/RC_CONFORMANCE.md:183-186).
    @Test func turningReduceMotionOnMidMotionInksTheFinalWidth() async throws {
      let player = try await Self.boxAndCanvas()
      try await player.writeHostValue(Self.writtenWidth)
      try await player.renderAndInstallFrame(atSeconds: Self.midMotionSeconds)
      try #require(Self.isMidMotion(player.shownBoxWidth))

      player.reducesMotion = { true }
      try await player.renderAndInstallFrame(atSeconds: 2 * Self.midMotionSeconds)

      let ink = try player.canvasInk()
      #expect(try player.showsBoxWidth(Self.writtenWidth))
      #expect(Self.inks(ink, width: CGFloat(Self.writtenWidth)), "inked \(String(describing: ink))")
    }

    /// Leaving the window lands a running motion on the next layout pass, without a frame.
    @Test func leavingTheWindowMidMotionInksTheFinalWidth() async throws {
      let player = try await Self.boxAndCanvas(hostRendersFrames: false)
      let window = UIWindow.shown(holding: player)
      defer { window.isHidden = true }
      try await player.writeHostValue(Self.writtenWidth)
      try #require(!(try player.showsBoxWidth(Self.writtenWidth)), "the write is animating")

      player.removeFromSuperview()
      player.layoutIfNeeded()

      let ink = try player.canvasInk()
      #expect(try player.showsBoxWidth(Self.writtenWidth))
      #expect(Self.inks(ink, width: CGFloat(Self.writtenWidth)), "inked \(String(describing: ink))")
    }

    /// A resize re-measures the root and keeps the box's motion (CoreDocument.java:2327-2333,
    /// Component.java:816-818); the canvas still inks what the box shows.
    @Test func aResizeMidMotionKeepsTheCanvasOnTheShownWidth() async throws {
      let player = try await Self.boxAndCanvas()
      try await player.writeHostValue(Self.writtenWidth)
      try await player.renderAndInstallFrame(atSeconds: Self.midMotionSeconds)
      try #require(Self.isMidMotion(player.shownBoxWidth))

      player.frame.size = sizeAnimationResizedViewport
      player.layoutIfNeeded()

      let shown = player.shownBoxWidth
      let ink = try player.canvasInk()
      #expect(
        Self.inks(ink, width: shown),
        "inked \(String(describing: ink)), box \(String(describing: shown))")
    }

    // MARK: Text

    /// Where AndroidX puts a run `runWidth` wide in the shown content width `contentWidth`, by
    /// the alignment value and not the direction (TextLayout.java:339-353).
    struct RunAlignment: CustomTestStringConvertible, Sendable {
      let alignment: NativeSwiftTextAlignment
      let runStart: @Sendable (_ contentWidth: CGFloat, _ runWidth: CGFloat) -> CGFloat

      var testDescription: String { "\(alignment)" }
    }

    nonisolated static let runAlignments = [
      RunAlignment(alignment: .start, runStart: { _, _ in 0 }),
      RunAlignment(alignment: .center, runStart: { content, run in (content - run) / 2 }),
      RunAlignment(alignment: .end, runStart: { content, run in content - run }),
    ]

    @Test(arguments: runAlignments)
    func aRightToLeftSingleLineMidMotionSitsWhereItsAlignmentPutsItInTheShownBox(
      _ run: RunAlignment
    ) async throws {
      let player = try await RemoteComposeNativePlayerView.openedWithoutAWindow(
        documentBytes: Documents.textWithAHostWidth(
          alignment: run.alignment, maximumLines: 1, text: Documents.rightToLeftWord))
      try await player.writeHostValue(
        Documents.narrowerTextBoxWidth, named: Documents.measuredBoxWidthName)
      try await player.renderSixtyHertzFrame(Documents.textWidthWriteFrame)
      try await player.renderSixtyHertzFrame(Documents.textMidAnimationFrame)
      let textBox = try #require(player.componentView(showing: Documents.textID)?.frame)
      try #require(textBox.width > CGFloat(Documents.narrowerTextBoxWidth), "the box animates")

      let text = try #require(player.componentView(showing: Documents.textID))
      let ink = try #require(try text.drawnInk())

      let inkStart = ink.minX
      let expectedStart = run.runStart(textBox.width, ink.width)
      #expect(
        abs(inkStart - expectedStart) <= Self.sideBearingTolerance,
        "run at \(inkStart), expected \(expectedStart) in \(textBox.width)")
    }

    /// AndroidX lays wrapped lines out at the target height (TextLayout.java:520-540) and clips
    /// them to the shown content height unless the overflow is VISIBLE (TextLayout.java:355-366).
    @Test(arguments: [
      NativeSwiftTextOverflow.clip, NativeSwiftTextOverflow.ellipsis,
      NativeSwiftTextOverflow.visible,
    ])
    func wrappedLinesClipToTheShownHeightWhileTheHeightGrows(overflow: Int) async throws {
      let player = try await RemoteComposeNativePlayerView.openedWithoutAWindow(
        documentBytes: UIKitTextWithAHostHeight.document(overflow: overflow))
      try await player.writeHostValue(
        UIKitTextWithAHostHeight.grownHeight, named: UIKitTextWithAHostHeight.name)
      try await player.renderSixtyHertzFrame(Documents.textWidthWriteFrame)
      try await player.renderSixtyHertzFrame(Documents.textMidAnimationFrame)
      let text = try #require(player.componentView(showing: UIKitTextWithAHostHeight.textID))
      let shownHeight = text.frame.height
      try #require(
        shownHeight > CGFloat(UIKitTextWithAHostHeight.initialHeight)
          && shownHeight < CGFloat(UIKitTextWithAHostHeight.grownHeight), "the height animates")

      let visibleLinesBottom = try text.visibleTextBottom()

      if overflow == NativeSwiftTextOverflow.visible {
        #expect(visibleLinesBottom > shownHeight + Self.pixelTolerance, "lines overflow")
      } else {
        #expect(
          visibleLinesBottom <= shownHeight + Self.pixelTolerance,
          "lines reach \(visibleLinesBottom) in a box \(shownHeight) tall")
      }
    }
  }

  /// A text of four one-word lines, as wide as fits one word, as tall as the float named `name`.
  enum UIKitTextWithAHostHeight {
    static let textID = 12
    static let stringID = 574
    static let heightID = 575
    static let name = "textHeight"
    /// A height for one 16 pt line, then one tall enough for all four.
    static let initialHeight: Float = 20
    static let grownHeight: Float = 80
    private static let fontSize: Float = 16
    private static let normalStyle = 0
    private static let normalWeight: Float = 400
    private static let noFontFamily = -1
    private static let noLayoutAnimation = -1
    private static let rootID = 1

    static func document(overflow: Int) -> Data {
      typealias Op = NativeSwiftWireOpcode
      typealias Documents = NativeSizeAnimationTestDocuments
      let side = sizeAnimationDocumentSize
      let wire = NativeTestWire()
      wire.header(width: Int(side.width), height: Int(side.height))
      wire.u8(Op.dataText).int(stringID).utf8(Documents.wrappingText)
      wire.u8(Op.dataFloat).int(heightID).float(initialHeight)
        .named(heightID, NativeTestWire.NamedType.float, name)
      wire.u8(Op.layoutRoot).int(rootID)
      wire.u8(Op.layoutText).int(textID).int(noLayoutAnimation).int(stringID)
        .int(NativeTestDocuments.opaqueBlack)
      wire.float(fontSize).int(normalStyle).float(normalWeight).int(noFontFamily)
        .int(NativeSwiftTextAlignment.left.rawValue).int(overflow)
        .int(Documents.wrappingTextLines)
      wire.u8(Op.modifierWidth).int(NativeSwiftDimensionType.exact)
        .float(Documents.initialMeasuredBoxWidth)
      wire.u8(Op.modifierHeight).int(NativeSwiftDimensionType.exact)
        .float(Float(bitPattern: NativeSwiftFloatExpression.referenceWord(UInt32(heightID))))
      wire.u8(Op.containerEnd)
      wire.u8(Op.containerEnd)
      return wire.data
    }
  }

  extension RemoteComposeNativePlayerView {
    /// The columns the canvas drawing the box's measured width inks, in its own coordinates.
    func canvasInk() throws -> CGRect? {
      try #require(componentView(showing: NativeSizeAnimationTestDocuments.measuredCanvasID))
        .drawnInk()
    }
  }

  extension UIView {
    /// The full-height box of the columns this view's layer tree inks, after the layout and
    /// display passes a screen update runs.
    func drawnInk() throws -> CGRect? {
      layoutIfNeeded()
      displayLayerTreeIfNeeded(layer)
      return try DrawnInk.columns(size: bounds.size) { layer.render(in: $0) }
    }

    /// The lowest row a text label under this view inks inside its mask, in this view's
    /// coordinates: what the screen shows of its lines.
    func visibleTextBottom() throws -> CGFloat {
      let label = try #require(subviews.lazy.compactMap { $0 as? NativeTextLabel }.first)
      let turned = CGSize(width: label.bounds.height, height: label.bounds.width)
      let inkedRows = try #require(
        try DrawnInk.columns(size: turned) { context in
          // Swaps x and y, so a column is a row from the top of the label's UIKit drawing.
          context.concatenate(CGAffineTransform(a: 0, b: 1, c: 1, d: 0, tx: 0, ty: 0))
          UIGraphicsPushContext(context)
          label.drawText(in: label.bounds)
          UIGraphicsPopContext()
        })
      let inkBottom = label.frame.minY + inkedRows.maxX
      let mask = label.layer.mask.map { label.convert($0.frame, to: self) }
      return mask.map { min(inkBottom, $0.maxY) } ?? inkBottom
    }

    private func displayLayerTreeIfNeeded(_ root: CALayer) {
      root.displayIfNeeded()
      for sublayer in root.sublayers ?? [] { displayLayerTreeIfNeeded(sublayer) }
    }
  }
#endif
