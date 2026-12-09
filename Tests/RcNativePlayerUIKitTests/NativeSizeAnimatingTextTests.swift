import CoreGraphics
import Foundation
import QuartzCore
import Testing

@testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

/// How a text whose box animates is laid out, aligned and clipped, as AndroidX TextLayout and
/// CoreText paint it in the content box they are animating through (TextLayout.java:339-378,
/// CoreText.java:533-572).
@Suite struct NativeSizeAnimatingTextTests {
  typealias Inputs = SizeAnimatingTextInputs

  /// A box that only moves is not resizing, though its width comes back through a `Float`.
  @Test func aTextThatOnlyMovesPaintsAsLaidOut() {
    let box = NativeSizeAnimatingText.onlyMovedThroughAFloat()

    let paint = box.paintOfOneWord(style: Inputs.style(alignment: .center, isCoreText: true))

    #expect(box.shownContent.width != box.laidOutContent.width, "the width lost precision")
    #expect(paint == NativeSizeAnimatingTextPaint(settledIn: box.laidOutContent))
  }

  /// AndroidX draws a one run whole, at `px = (contentW - mTextW) / 2` when centred, and clips it
  /// to the shown box when it is wider (TextLayout.java:339-353, 368-378).
  @Test(arguments: BoxChange.allCases)
  func aCentredOneRunIsDrawnWholeAndCentredInTheShownBox(change: BoxChange) {
    let box = change.box(padding: 0)
    let runWiderThanBothBoxes = Inputs.wideWidth * 2

    let paint = box.paintOfOneWord(
      style: Inputs.style(alignment: .center), oneLineWidth: runWiderThanBothBoxes)

    #expect(paint.lineWidth == runWiderThanBothBoxes)
    #expect(paint.alignmentShift == (box.shownContent.width - runWiderThanBothBoxes) / 2)
    #expect(paint.clip == box.shownContent)
  }

  /// `CoreText` clips a one run by its overflow as well, so to the shown height too
  /// (CoreText.java:563-570).
  @Test func aCoreTextWhoseBoxOnlyChangesHeightClipsToTheShownHeight() {
    let laidOut = CGRect(x: 0, y: 0, width: Inputs.wideWidth, height: Inputs.boxHeight)
    let shown = CGRect(x: 0, y: 0, width: Inputs.wideWidth, height: Inputs.boxHeight / 2)
    let box = NativeSizeAnimatingText(laidOutContent: laidOut, shownContent: shown)

    let paint = box.paintOfOneWord(style: Inputs.style(isCoreText: true))

    #expect(paint.clip == shown)
  }

  /// `TextLayout` clips a one run only when it is wider than the shown box, whatever its overflow
  /// (TextLayout.java:368-378); `CoreText` clips it by its overflow too (CoreText.java:563).
  @Test func aOneRunNarrowerThanItsShownBoxClipsByItsOverflowOnlyInCoreText() {
    let box = BoxChange.grows.box(padding: 0)

    let textLayout = box.paintOfOneWord(style: Inputs.style(), oneLineWidth: Inputs.narrowWidth)
    let coreText = box.paintOfOneWord(
      style: Inputs.style(isCoreText: true), oneLineWidth: Inputs.narrowWidth)

    #expect(textLayout.clip == nil)
    #expect(coreText.clip == box.shownContent)
  }

  /// `CoreText` lays a text with autosize, letter spacing and the like out as lines
  /// (CoreText.java:800-810), so a visible overflow is not clipped even when its line is wider
  /// than the shown box (CoreText.java:549-560).
  @Test func aVisibleCoreTextForcedIntoLinesIsNotClipped() {
    let box = BoxChange.shrinks.box(padding: 0)

    let paint = box.paintOfOneWord(
      style: Inputs.style(
        overflow: NativeSwiftTextOverflow.visible, isCoreText: true, hasLineLayoutProperty: true))

    #expect(paint.lineWidth == box.laidOutContent.width)
    #expect(paint.clip == nil)
  }

  /// An ellipsis lays a `CoreText` out as lines of their laid-out width (CoreText.java:794-798) and
  /// leaves a one-line `TextLayout` one run drawn whole (TextLayout.java:511-517).
  @Test func anEllipsizedTextKeepsItsLaidOutLinesInCoreTextAndIsDrawnWholeInTextLayout() {
    let box = BoxChange.grows.box(padding: 0)
    let runWiderThanBothBoxes = Inputs.wideWidth * 2
    func paint(isCoreText: Bool) -> NativeSizeAnimatingTextPaint {
      box.paintOfOneWord(
        style: Inputs.style(overflow: NativeSwiftTextOverflow.ellipsis, isCoreText: isCoreText),
        oneLineWidth: runWiderThanBothBoxes)
    }

    let coreText = paint(isCoreText: true)
    let textLayout = paint(isCoreText: false)

    #expect(coreText.lineWidth == box.laidOutContent.width)
    #expect(textLayout.lineWidth == runWiderThanBothBoxes)
  }

  /// A one-line ellipsized `TextLayout` does not look for line breaks, so a text holding one is
  /// still drawn whole as one run at its measured width (TextLayout.java:511-527).
  @Test func aOneLineEllipsizedTextLayoutWithALineBreakIsDrawnWhole() {
    let box = BoxChange.grows.box(padding: 0)
    let runWiderThanBothBoxes = Inputs.wideWidth * 2

    let paint = box.paint(
      style: Inputs.style(overflow: NativeSwiftTextOverflow.ellipsis), ascent: Inputs.textAscent,
      pointsPerDocumentUnit: 1, hasLineBreaks: { true }, oneLineWidth: { runWiderThanBothBoxes })

    #expect(paint.lineWidth == runWiderThanBothBoxes)
  }

  /// A layer clipped to a moving box shows only the latest clip, and an ended clip shows it whole
  /// again: its mask is the clip region (TextLayout.java:368-378 clips to the shown box).
  @Test func aMovingClipFollowsTheLatestBoxAndAnEndedOneRemovesIt() throws {
    let layer = CALayer()
    let firstClip = CGRect(x: 0, y: 0, width: Inputs.wideWidth, height: Inputs.boxHeight)
    let nextClip = CGRect(x: 0, y: 0, width: Inputs.narrowWidth, height: Inputs.boxHeight)

    layer.mask(to: firstClip)
    layer.mask(to: nextClip)
    let clipRegion = try #require(layer.mask).frame
    layer.mask(to: nil)

    #expect(clipRegion == nextClip)
    #expect(layer.mask == nil)
  }

  /// Whether the shown box is narrower or wider than the laid-out one.
  enum BoxChange: CaseIterable, Sendable {
    case shrinks
    case grows

    /// A size-animating text's box, `padding` inside the component on every side.
    func box(padding: CGFloat) -> NativeSizeAnimatingText {
      let (laidOutWidth, shownWidth) =
        switch self {
        case .shrinks: (Inputs.wideWidth, Inputs.narrowWidth)
        case .grows: (Inputs.narrowWidth, Inputs.wideWidth)
        }
      func content(width: CGFloat) -> CGRect {
        CGRect(x: padding, y: padding, width: width, height: Inputs.boxHeight)
      }
      return NativeSizeAnimatingText(
        laidOutContent: content(width: laidOutWidth), shownContent: content(width: shownWidth))
    }

    /// The width a host writes to shrink or grow `textWithAHostWidth()`'s box.
    var writtenTextWidth: Float {
      typealias Documents = NativeSizeAnimationTestDocuments
      return switch self {
      case .shrinks: Documents.narrowerTextBoxWidth
      case .grows: Documents.widerTextBoxWidth
      }
    }
  }

  /// The edge of a box an aligned block keeps to.
  enum AlignedEdge: Sendable {
    case left
    case center
    case right

    func position(of box: CGRect) -> CGFloat {
      switch self {
      case .left: box.minX
      case .center: box.midX
      case .right: box.maxX
      }
    }

    /// How far right of `box`'s edge `block`'s edge is.
    func offset(of block: CGRect, from box: CGRect) -> CGFloat {
      position(of: block) - position(of: box)
    }

    /// Whether `ink`'s edge is `box`'s, to `inkEdgeTolerance`.
    func keeps(_ ink: CGRect, to box: CGRect) -> Bool {
      abs(offset(of: ink, from: box)) <= NativeSizeAnimatingTextTests.inkEdgeTolerance
    }

    /// Expects a label to ink, and its ink to keep to this edge of `content`.
    func expect(
      ink: CGRect?, keepsTo content: CGRect, sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
      let ink = try #require(ink, "the label inks", sourceLocation: sourceLocation)
      #expect(keeps(ink, to: content), "ink \(ink) in \(content)", sourceLocation: sourceLocation)
    }
  }

  /// An alignment, and the edge of the shown box the block keeps to under it.
  struct AlignmentCase: Sendable, CustomTestStringConvertible {
    let alignment: NativeSwiftTextAlignment
    let edge: AlignedEdge

    var testDescription: String { "\(alignment)" }
  }

  /// A glyph's side bearing at 16 pt plus the one-point ink grid; a line of the test texts leaves
  /// at least 6 pt of its box unfilled, so a misaligned line is further off.
  static let inkEdgeTolerance: CGFloat = 2
  /// Label shifts come from bounds that pass through `Float`: one ulp at 100 pt is under 1e-5 pt.
  static let floatRoundingTolerance: CGFloat = 0.001

  /// TextLayout.java:339-353's alignments; justify falls to the switch's default.
  static let alignmentCases: [AlignmentCase] = [
    AlignmentCase(alignment: .left, edge: .left),
    AlignmentCase(alignment: .center, edge: .center),
    AlignmentCase(alignment: .right, edge: .right),
    AlignmentCase(alignment: .start, edge: .left),
    AlignmentCase(alignment: .end, edge: .right),
    AlignmentCase(alignment: .justify, edge: .left),
  ]
  /// Start and end under a right-to-left host, and the edge a settled label keeps them to there.
  static let rightToLeftHostStartAndEndCases: [AlignmentCase] = [
    AlignmentCase(alignment: .start, edge: .right),
    AlignmentCase(alignment: .end, edge: .left),
  ]
  /// The alignments that name an edge whatever the direction.
  static let physicalAlignmentCases = alignmentCases.filter {
    [.left, .center, .right].contains($0.alignment)
  }
}

extension NativeSizeAnimatingText {
  /// A box moved by `moveDistance` whose size came back through `Float`, as the bounds state
  /// hands it back, from a width a `Float` does not hold exactly.
  fileprivate static func onlyMovedThroughAFloat() -> NativeSizeAnimatingText {
    let laidOut = CGRect(
      x: 0, y: 0, width: fractionalWidth, height: SizeAnimatingTextInputs.boxHeight)
    let movedThroughFloats = CGRect(
      x: moveDistance, y: 0, width: CGFloat(Float(laidOut.width)),
      height: CGFloat(Float(laidOut.height)))
    return NativeSizeAnimatingText(laidOutContent: laidOut, shownContent: movedThroughFloats)
  }

  /// How `oneWord`, measuring `oneLineWidth` on one line, paints in `style`.
  fileprivate func paintOfOneWord(
    style: NativeSizeAnimatingTextStyle,
    oneLineWidth: CGFloat = SizeAnimatingTextInputs.wideWidth
  ) -> NativeSizeAnimatingTextPaint {
    typealias Inputs = SizeAnimatingTextInputs
    return paint(
      style: style, ascent: Inputs.textAscent, pointsPerDocumentUnit: 1,
      hasLineBreaks: { false }, oneLineWidth: { oneLineWidth })
  }

  /// A width a `Float` does not hold exactly.
  private static let fractionalWidth: CGFloat = 100.0 / 3
  private static let moveDistance: CGFloat = 10
}
