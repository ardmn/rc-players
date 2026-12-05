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

  /// AndroidX places wrapped lines in the shown content width by the alignment value alone (left
  /// and start 0, centre half, right and end all of the width they do not fill:
  /// TextLayout.java:339-353), whatever the direction.
  @Test(arguments: alignmentCases, BoxChange.allCases)
  func sizeAnimatingLinesKeepToTheirAlignedEdgeOfTheShownBox(
    _ alignment: AlignmentCase, change: BoxChange
  ) {
    let box = change.box(padding: 0)

    let paint = box.paintOfLines(style: Inputs.style(alignment: alignment.alignment))

    #expect(paint.lineWidth == box.laidOutContent.width, "lines keep their laid-out width")
    #expect(
      alignment.edge.position(of: box.label(paint)) == alignment.edge.position(of: box.shownContent)
    )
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

  /// AndroidX aligns and clips inside the padding (TextLayout.java:321-323, 339-361).
  @Test(arguments: BoxChange.allCases)
  func aPaddedSizeAnimatingTextIsAlignedAndClippedInItsContentBox(change: BoxChange) {
    let box = change.box(padding: Self.padding)

    let paint = box.paintOfLines(style: Inputs.style(alignment: .right))

    #expect(box.label(paint).maxX == box.shownContent.maxX)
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

  /// An ellipsis lays a text out as lines in `CoreText` (CoreText.java:794-798), and leaves a
  /// one-line `TextLayout` as one run (TextLayout.java:511-517).
  @Test func anEllipsizedTextIsLinesInCoreTextAndOneRunInTextLayout() {
    let box = BoxChange.grows.box(padding: 0)
    func paint(isCoreText: Bool) -> NativeSizeAnimatingTextPaint {
      box.paintOfOneWord(
        style: Inputs.style(overflow: NativeSwiftTextOverflow.ellipsis, isCoreText: isCoreText))
    }

    let coreText = paint(isCoreText: true)
    let textLayout = paint(isCoreText: false)

    #expect(!coreText.isOneRun)
    #expect(textLayout.isOneRun)
  }

  /// A one-line ellipsized `TextLayout` skips the line-break scan, so a line break leaves it one
  /// run (TextLayout.java:511-527).
  @Test func aOneLineEllipsizedTextLayoutWithALineBreakIsOneRun() {
    let box = BoxChange.grows.box(padding: 0)
    let style = Inputs.style(overflow: NativeSwiftTextOverflow.ellipsis)

    let paint = box.paint(
      style: style, ascent: Inputs.textAscent, pointsPerDocumentUnit: 1,
      hasLineBreaks: {
        Issue.record("one-line ellipsis should skip the scan")
        return true
      },
      oneLineWidth: { Inputs.wideWidth })

    #expect(paint.isOneRun)
  }

  /// A clip that follows the animation frame by frame moves one mask rather than building one per
  /// frame, and an unclipped text has none.
  @Test func aMovingClipReusesItsMaskAndAnEndedOneRemovesIt() throws {
    let layer = CALayer()
    let firstClip = CGRect(x: 0, y: 0, width: Inputs.wideWidth, height: Inputs.boxHeight)
    let nextClip = CGRect(x: 0, y: 0, width: Inputs.narrowWidth, height: Inputs.boxHeight)

    layer.mask(to: firstClip)
    let firstMask = try #require(layer.mask)
    layer.mask(to: nextClip)
    let nextMask = try #require(layer.mask)
    layer.mask(to: nil)

    #expect(nextMask === firstMask)
    #expect(nextMask.frame == nextClip)
    #expect(layer.mask == nil)
  }

  /// The padding on every side of the padded test's box.
  private static let padding: CGFloat = 7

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
  }

  /// An alignment, and the edge of the shown box the block keeps to under it.
  struct AlignmentCase: Sendable, CustomTestStringConvertible {
    let alignment: NativeSwiftTextAlignment
    let edge: AlignedEdge

    var testDescription: String { "\(alignment)" }
  }

  /// TextLayout.java:339-353's alignments; justify falls to the switch's default.
  static let alignmentCases: [AlignmentCase] = [
    AlignmentCase(alignment: .left, edge: .left),
    AlignmentCase(alignment: .center, edge: .center),
    AlignmentCase(alignment: .right, edge: .right),
    AlignmentCase(alignment: .start, edge: .left),
    AlignmentCase(alignment: .end, edge: .right),
    AlignmentCase(alignment: .justify, edge: .left),
  ]
}

extension NativeSizeAnimatingText {
  /// A box moved by `moveDistance` whose size came back through `Float`, as the bounds animator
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

  /// How a text that wraps in every box paints in `style`, allowed several lines.
  fileprivate func paintOfLines(style: NativeSizeAnimatingTextStyle)
    -> NativeSizeAnimatingTextPaint
  {
    var linesStyle = style
    linesStyle.maximumLines = SizeAnimatingTextInputs.severalLines
    let widerThanEitherBox = SizeAnimatingTextInputs.wideWidth * 2
    return paintOfOneWord(style: linesStyle, oneLineWidth: widerThanEitherBox)
  }

  /// The label frame `paint` gives a label laid out in `laidOutContent`.
  fileprivate func label(_ paint: NativeSizeAnimatingTextPaint) -> CGRect {
    CGRect(
      x: laidOutContent.minX + paint.alignmentShift, y: laidOutContent.minY,
      width: paint.lineWidth, height: laidOutContent.height)
  }

  /// A width a `Float` does not hold exactly.
  private static let fractionalWidth: CGFloat = 100.0 / 3
  private static let moveDistance: CGFloat = 10
}
