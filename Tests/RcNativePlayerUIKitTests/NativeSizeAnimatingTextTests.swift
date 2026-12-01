import CoreGraphics
import Foundation
import QuartzCore
import Testing

@testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

/// How a text whose box animates is aligned and clipped, as AndroidX TextLayout and CoreText paint
/// it in the content box they are animating through (TextLayout.java:339-378).
@Suite struct NativeSizeAnimatingTextTests {
  typealias Inputs = SizeAnimatingTextInputs

  /// A box that only moves is not resizing, though its width comes back through a `Float`.
  @Test func aTextThatOnlyMovesAtAFractionalWidthIsNotClipped() {
    let box = NativeSizeAnimatingText.onlyMovedThroughAFloat()

    let clip = box.clipOfAClippingOneWordText()

    #expect(box.shownContent.width != box.laidOutContent.width, "the width lost precision")
    #expect(clip == nil)
  }

  /// TextLayout places the block in the shown content width by its alignment (left 0, centre
  /// half, right all of the width it does not fill: TextLayout.java:339-353).
  @Test(arguments: alignmentCases, BoxChange.allCases)
  func aSizeAnimatingTextKeepsToItsAlignedEdgeOfTheShownBox(
    _ alignment: AlignmentCase, change: BoxChange
  ) {
    let box = change.box(padding: 0)

    let label = box.aligned(box.laidOutContent, style: alignment.style)

    #expect(alignment.edge.position(of: label) == alignment.edge.position(of: box.shownContent))
  }

  /// A box that only moves leaves its label where it was laid out instead of shifting it by the
  /// `Float` rounding error of its width.
  @Test func aTextThatOnlyMovesKeepsItsLabelWhereItWasLaidOut() {
    let box = NativeSizeAnimatingText.onlyMovedThroughAFloat()

    let label = box.aligned(box.laidOutContent, style: Inputs.style(alignment: .center))

    #expect(box.shownContent.width != box.laidOutContent.width, "the width lost precision")
    #expect(label == box.laidOutContent)
  }

  /// TextLayout aligns and clips inside the padding (TextLayout.java:321-323, 339-361).
  @Test(arguments: BoxChange.allCases)
  func aPaddedSizeAnimatingTextIsAlignedAndClippedInItsContentBox(change: BoxChange) {
    let box = change.box(padding: Self.padding)

    let label = box.aligned(box.laidOutContent, style: Inputs.style(alignment: .right))
    let clip = box.clipOfAClippingOneWordText()

    #expect(label.maxX == box.shownContent.maxX)
    #expect(clip == box.shownContent)
    #expect(box.shownContent.minX == Self.padding)
  }

  /// TextLayout clips to the shown content height too (TextLayout.java:357-361).
  @Test func aTextWhoseBoxOnlyChangesHeightClipsToTheShownHeight() {
    let laidOut = CGRect(x: 0, y: 0, width: Inputs.wideWidth, height: Inputs.boxHeight)
    let shown = CGRect(x: 0, y: 0, width: Inputs.wideWidth, height: Inputs.boxHeight / 2)
    let box = NativeSizeAnimatingText(laidOutContent: laidOut, shownContent: shown)

    let clip = box.clipOfAClippingOneWordText()

    #expect(clip == shown)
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

  /// Whether the box shrinks or grows from its laid-out width.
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
    let isJustified: Bool
    let direction: NativeTextDirection
    let edge: AlignedEdge

    var style: NativeSizeAnimatingTextStyle {
      Inputs.style(alignment: alignment, isJustified: isJustified, direction: direction)
    }
    var testDescription: String { "\(alignment) \(direction) justified: \(isJustified)" }
  }

  /// TextLayout.java:339-353's alignments. A right-to-left start or end keeps to the edge the
  /// settled label draws it at, so the block does not jump when it settles; justified text keeps
  /// to the left edge, the switch's default, in either direction.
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

  /// The clip of a left-aligned, clipping `oneWord` that measures `wideWidth` on one line.
  fileprivate func clipOfAClippingOneWordText() -> CGRect? {
    typealias Inputs = SizeAnimatingTextInputs
    return clip(
      Inputs.oneWord, style: Inputs.style(), ascent: Inputs.textAscent, pointsPerDocumentUnit: 1
    ) { Inputs.wideWidth }
  }

  /// A width a `Float` does not hold exactly.
  private static let fractionalWidth: CGFloat = 100.0 / 3
  private static let moveDistance: CGFloat = 10
}
