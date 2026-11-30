import CoreGraphics
import Foundation
import QuartzCore
import Testing

@testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

/// How a text whose box animates is aligned and clipped, as AndroidX TextLayout and CoreText paint
/// it in the content box they are animating through (TextLayout.java:339-378).
@Suite struct NativeSizeAnimatingTextTests {
  fileprivate static let narrowWidth: CGFloat = 50
  fileprivate static let wideWidth: CGFloat = 100
  fileprivate static let boxHeight: CGFloat = 40
  /// Any font ascent smaller than `wideWidth`.
  private static let textAscent: CGFloat = 12

  /// A box that only moves is not resizing, though the bounds animator hands its width back
  /// through a `Float`, so its text is not clipped.
  @Test func aTextThatOnlyMovesAtAFractionalWidthIsNotClipped() {
    let laidOut = CGRect(x: 0, y: 0, width: Self.fractionalWidth, height: Self.boxHeight)
    let movedThroughFloats = CGRect(
      x: Self.moveDistance, y: 0, width: CGFloat(Float(laidOut.width)),
      height: CGFloat(Float(laidOut.height)))
    let box = NativeSizeAnimatingText(laidOutContent: laidOut, shownContent: movedThroughFloats)

    let clip = box.clip(
      "MMMM", style: Self.style(), ascent: Self.textAscent, pointsPerDocumentUnit: 1
    ) { Self.wideWidth }

    #expect(movedThroughFloats.width != laidOut.width, "the width does not survive a Float")
    #expect(clip == nil)
  }

  /// TextLayout places the block in the shown content width by its alignment (left 0, centre
  /// half, right all of the width it does not fill: TextLayout.java:339-353), whether the box
  /// shrinks or grows.
  @Test(arguments: alignmentCases, BoxChange.allCases)
  func aSizeAnimatingTextKeepsToItsAlignedEdgeOfTheShownBox(
    _ alignment: AlignmentCase, change: BoxChange
  ) {
    let box = change.box(padding: 0)

    let label = box.aligned(box.laidOutContent, style: alignment.style)

    #expect(alignment.edge.position(of: label) == alignment.edge.position(of: box.shownContent))
  }

  /// A box that only moves, its width handed back through a `Float`, leaves its label where it was
  /// laid out instead of shifting it by that rounding error.
  @Test func aTextThatOnlyMovesKeepsItsLabelWhereItWasLaidOut() {
    let laidOut = CGRect(x: 0, y: 0, width: Self.fractionalWidth, height: Self.boxHeight)
    let movedThroughFloats = CGRect(
      x: Self.moveDistance, y: 0, width: CGFloat(Float(laidOut.width)),
      height: CGFloat(Float(laidOut.height)))
    let box = NativeSizeAnimatingText(laidOutContent: laidOut, shownContent: movedThroughFloats)

    let label = box.aligned(laidOut, style: Self.style(alignment: .center))

    #expect(movedThroughFloats.width != laidOut.width, "the width does not survive a Float")
    #expect(label == laidOut)
  }

  /// AndroidX adds the ascent as `Math.round` of the negative ascent in document units
  /// (AndroidPaintContext.java:647), so half a unit rounds towards the baseline: a run whose
  /// width plus that rounded ascent just fits stays one run, at any points per unit.
  @Test func anAscentOfHalfADocumentUnitRoundsTowardsTheBaseline() {
    let pointsPerDocumentUnit: CGFloat = 2
    let ascentInDocumentUnits: CGFloat = 10.5
    let roundedAscentInDocumentUnits: CGFloat = 10
    let run = NativeTextRun(
      text: "MMMM", maximumLines: Self.severalLines,
      ascent: ascentInDocumentUnits * pointsPerDocumentUnit,
      pointsPerDocumentUnit: pointsPerDocumentUnit)
    let runWidth = Self.wideWidth - roundedAscentInDocumentUnits * pointsPerDocumentUnit

    let paintsAsOneRun = run.paintsAsOneRun(widerThan: Self.narrowWidth, laidOutIn: Self.wideWidth)
    { runWidth }

    #expect(paintsAsOneRun)
  }

  /// TextLayout aligns and clips inside the padding (TextLayout.java:321-323, 339-361).
  @Test(arguments: BoxChange.allCases)
  func aPaddedSizeAnimatingTextIsAlignedAndClippedInItsContentBox(change: BoxChange) {
    let box = change.box(padding: Self.padding)

    let label = box.aligned(box.laidOutContent, style: Self.style(alignment: .right))
    let clip = box.clip(
      "MMMM", style: Self.style(), ascent: Self.textAscent, pointsPerDocumentUnit: 1
    ) { Self.wideWidth }

    #expect(label.maxX == box.shownContent.maxX)
    #expect(clip == box.shownContent)
    #expect(box.shownContent.minX == Self.padding)
  }

  /// TextLayout clips to the shown content height too (TextLayout.java:357-361), so a box that
  /// only changes height clips.
  @Test func aTextWhoseBoxOnlyChangesHeightClipsToTheShownHeight() {
    let laidOut = CGRect(x: 0, y: 0, width: Self.wideWidth, height: Self.boxHeight)
    let shown = CGRect(x: 0, y: 0, width: Self.wideWidth, height: Self.boxHeight / 2)
    let box = NativeSizeAnimatingText(laidOutContent: laidOut, shownContent: shown)

    let clip = box.clip(
      "MMMM", style: Self.style(), ascent: Self.textAscent, pointsPerDocumentUnit: 1
    ) { Self.wideWidth }

    #expect(clip == shown)
  }

  /// AndroidX lays a text with a line or tab break out as lines (TextLayout.java:519-527), which
  /// a visible overflow leaves unclipped however wide its run is; its run is never measured.
  @Test(arguments: ["MMMM\nMMMM", "MMMM\tMMMM"])
  func aRunWithALineOrTabBreakIsNotPaintedAsOneRun(text: String) {
    let run = NativeTextRun(
      text: text, maximumLines: 1, ascent: Self.textAscent, pointsPerDocumentUnit: 1)
    var measurements = 0

    let paintsAsOneRun = run.paintsAsOneRun(widerThan: Self.narrowWidth, laidOutIn: Self.wideWidth)
    {
      measurements += 1
      return Self.wideWidth
    }

    #expect(!paintsAsOneRun)
    #expect(measurements == 0)
  }

  /// AndroidX wraps a text allowed several lines when its run's right edge less its top, its
  /// width plus ascent, passes the laid-out width (TextLayout.java:532), so a run that fits by
  /// width alone still lays out as lines; one allowed a single line stays one run.
  @Test func aRunWhoseWidthPlusAscentPassesTheBoxWrapsOnlyWhenAllowedSeveralLines() {
    let widthLeavingLessThanTheAscent = Self.wideWidth - Self.textAscent / 2
    let severalLines = NativeTextRun(
      text: "MMMM", maximumLines: Self.severalLines, ascent: Self.textAscent,
      pointsPerDocumentUnit: 1)
    let oneLine = NativeTextRun(
      text: "MMMM", maximumLines: 1, ascent: Self.textAscent, pointsPerDocumentUnit: 1)

    func paintsAsOneRun(_ run: NativeTextRun, widerThan shownWidth: CGFloat) -> Bool {
      run.paintsAsOneRun(widerThan: shownWidth, laidOutIn: Self.wideWidth) {
        widthLeavingLessThanTheAscent
      }
    }

    #expect(!paintsAsOneRun(severalLines, widerThan: Self.narrowWidth))
    #expect(paintsAsOneRun(oneLine, widerThan: Self.narrowWidth))
    #expect(!paintsAsOneRun(oneLine, widerThan: Self.wideWidth))
  }

  /// AndroidX lays a text out as lines only within a positive width (TextLayout.java:532), so a
  /// text laid out at no width stays one run.
  @Test func aRunLaidOutAtNoWidthIsPaintedAsOneRun() {
    let run = NativeTextRun(
      text: "MMMM", maximumLines: Self.severalLines, ascent: Self.textAscent,
      pointsPerDocumentUnit: 1)

    let paintsAsOneRun = run.paintsAsOneRun(widerThan: Self.narrowWidth, laidOutIn: 0) {
      Self.wideWidth
    }

    #expect(paintsAsOneRun)
  }

  /// A clip that follows the animation frame by frame moves one mask rather than building one per
  /// frame, and an unclipped text has none.
  @Test func aMovingClipReusesItsMaskAndAnEndedOneRemovesIt() throws {
    let layer = CALayer()
    let firstClip = CGRect(x: 0, y: 0, width: Self.wideWidth, height: Self.boxHeight)
    let nextClip = CGRect(x: 0, y: 0, width: Self.narrowWidth, height: Self.boxHeight)

    layer.mask(to: firstClip)
    let firstMask = try #require(layer.mask)
    layer.mask(to: nextClip)
    let nextMask = try #require(layer.mask)
    layer.mask(to: nil)

    #expect(nextMask === firstMask)
    #expect(nextMask.frame == nextClip)
    #expect(layer.mask == nil)
  }

  /// A width a `Float` does not hold exactly.
  private static let fractionalWidth: CGFloat = 100.0 / 3
  private static let moveDistance: CGFloat = 10
  /// The padding on every side of `aPaddedSizeAnimatingTextIsAlignedAndClippedInItsContentBox`'s
  /// box.
  private static let padding: CGFloat = 7
  /// More than one line.
  private static let severalLines = 2

  fileprivate static func style(
    alignment: NativeSwiftTextAlignment = .left, isJustified: Bool = false,
    direction: NativeTextDirection = .leftToRight,
    overflow: Int = NativeSwiftTextOverflow.clip
  ) -> NativeSizeAnimatingTextStyle {
    NativeSizeAnimatingTextStyle(
      alignment: alignment, isJustified: isJustified, direction: direction, overflow: overflow,
      maximumLines: 1)
  }

  /// Whether the box shrinks or grows from its laid-out width.
  enum BoxChange: CaseIterable, Sendable {
    case shrinks
    case grows

    /// A size-animating text's box, `padding` inside the component on every side.
    func box(padding: CGFloat) -> NativeSizeAnimatingText {
      typealias Widths = NativeSizeAnimatingTextTests
      let (laidOutWidth, shownWidth) =
        switch self {
        case .shrinks: (Widths.wideWidth, Widths.narrowWidth)
        case .grows: (Widths.narrowWidth, Widths.wideWidth)
        }
      func content(width: CGFloat) -> CGRect {
        CGRect(
          x: padding, y: padding, width: width, height: NativeSizeAnimatingTextTests.boxHeight)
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
    let isJustified: Bool
    let direction: NativeTextDirection
    let edge: AlignedEdge

    var style: NativeSizeAnimatingTextStyle {
      NativeSizeAnimatingTextTests.style(
        alignment: alignment, isJustified: isJustified, direction: direction)
    }
    var testDescription: String { "\(alignment) \(direction) justified: \(isJustified)" }
  }

  /// TextLayout.java:339-353's alignments. A right-to-left start or end keeps to the edge the
  /// settled label draws it at (`NativeTextPolicy`), so the block does not jump when it settles;
  /// justified text takes the switch's default, the left edge, in either direction.
  static let alignmentCases: [AlignmentCase] = [
    AlignmentCase(alignment: .left, isJustified: false, direction: .leftToRight, edge: .left),
    AlignmentCase(alignment: .center, isJustified: false, direction: .leftToRight, edge: .center),
    AlignmentCase(alignment: .right, isJustified: false, direction: .leftToRight, edge: .right),
    AlignmentCase(alignment: .start, isJustified: false, direction: .leftToRight, edge: .left),
    AlignmentCase(alignment: .end, isJustified: false, direction: .leftToRight, edge: .right),
    AlignmentCase(alignment: .start, isJustified: false, direction: .rightToLeft, edge: .right),
    AlignmentCase(alignment: .end, isJustified: false, direction: .rightToLeft, edge: .left),
    AlignmentCase(alignment: .right, isJustified: true, direction: .leftToRight, edge: .left),
    AlignmentCase(alignment: .right, isJustified: true, direction: .rightToLeft, edge: .left),
  ]
}
