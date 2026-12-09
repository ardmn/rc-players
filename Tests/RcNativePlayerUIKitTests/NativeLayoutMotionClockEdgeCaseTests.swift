import CoreGraphics
import Foundation
import Testing

@_spi(LayoutAnimation) @testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

/// How fast a box's size motion runs when the host's document clock moves, freezes, goes back, is
/// far from zero or is not a number, and the system clock moves on. AndroidX times motions on the
/// view's own clock (`currentTime = mClock.millis()`, RemoteComposeView.java:1351@4cd983e99fe1),
/// which this player follows while the document clock stands still (design decision 4); every
/// expected width is `width-step100`'s at that motion time.
@MainActor @Suite struct NativeLayoutMotionClockEdgeCaseTests {
  /// A document time well after 0, so a jump back goes back a long way.
  nonisolated private static let laterDocumentSeconds: TimeInterval = 10
  /// A document time so far from 0 that one `Double` ulp (16 s) is longer than a whole motion.
  nonisolated private static let farFromZeroDocumentSeconds: TimeInterval = 1e17
  /// A host clock counting seconds since 1970, as an epoch clock does.
  private static let epochDocumentSeconds: TimeInterval = 1.7e9
  /// Any rate other than 1, so system time added to a moving document clock would show.
  private static let systemSecondsPerDocumentSecond: TimeInterval = 3
  /// A document time many motions after any the test shows before it.
  private static let manyMotionsLaterSeconds: TimeInterval = 10

  /// A moving document clock alone times motions: system time between its frames is not added.
  @Test func aMovingDocumentClockAloneTimesMotions() throws {
    let move = try SizeAnimationOracleMove.ofWidthOracle(SizeAnimationOracleMove.firstMove)
    let tree = MotionClockTree(width: move.origin)

    let widths = tree.showMotion(to: move.target, steps: move.widths.indices) { step in
      let documentSeconds = move.seconds(ofStep: step)
      return (documentSeconds, documentSeconds * Self.systemSecondsPerDocumentSecond)
    }

    #expect(Self.widths(widths, match: move.widths), "\(widths)")
  }

  /// A document clock frozen on every frame, near zero or so far from it that its steps round
  /// away, moves motions by the system time that passed, so they end.
  @Test(arguments: [laterDocumentSeconds, farFromZeroDocumentSeconds])
  func aFrozenDocumentClockMovesMotionsOnTheSystemClock(frozenSeconds: TimeInterval) throws {
    let move = try SizeAnimationOracleMove.ofWidthOracle(SizeAnimationOracleMove.firstMove)
    let tree = MotionClockTree(width: move.origin, firstDocumentSeconds: frozenSeconds)

    let widths = tree.showMotion(to: move.target, steps: move.widths.indices) { step in
      (frozenSeconds, move.seconds(ofStep: step))
    }

    #expect(Self.widths(widths, match: move.widths), "\(widths)")
  }

  /// A document time repeated by a frame between display frames (an input) moves on the system
  /// clock, and the next document step does not count that time again.
  @Test func aRepeatedDocumentTimeIsNotCountedTwice() throws {
    let move = try SizeAnimationOracleMove.ofWidthOracle(SizeAnimationOracleMove.firstMove)
    let tree = MotionClockTree(width: move.origin)
    let inputSeconds = move.stepSeconds / 2
    tree.showMotion(to: move.target, steps: [0]) { _ in (0, 0) }
    tree.show(documentSeconds: 0, systemSeconds: inputSeconds)

    let widths = [1, 2].map { step in
      tree.show(documentSeconds: move.seconds(ofStep: step), systemSeconds: move.seconds(ofStep: step))
    }

    #expect(Self.widths(widths, match: [move.widths[1], move.widths[2]]), "\(widths)")
  }

  /// A document clock that is not a number and then turns finite far from zero carries the motion
  /// on from the system clock, as AndroidX's view clock does, instead of jumping to its end.
  @Test func aDocumentClockThatTurnsFiniteCarriesTheMotionOn() throws {
    let move = try SizeAnimationOracleMove.ofWidthOracle(SizeAnimationOracleMove.firstMove)
    let tree = MotionClockTree(width: move.origin, firstDocumentSeconds: .nan)

    let widths = tree.showMotion(to: move.target, steps: [1, 2, 3]) { step in
      let documentSeconds =
        step == 1 ? TimeInterval.nan : Self.manyMotionsLaterSeconds + move.seconds(ofStep: step)
      return (documentSeconds, move.seconds(ofStep: step))
    }

    #expect(Self.widths(widths, match: Array(move.widths.prefix(widths.count))), "\(widths)")
  }

  /// A document clock that goes back takes a running motion back with it, then moves on: AndroidX
  /// times a motion from its start (AnimateMeasure.java:284), as the `clock-back-mid` oracle shows.
  @Test func theDocumentClockGoingBackTakesTheMotionBackWithIt() throws {
    let move = try SizeAnimationOracleMove.ofWidthOracle(SizeAnimationOracleMove.firstMove)
    let tree = MotionClockTree(width: move.origin, firstDocumentSeconds: Self.laterDocumentSeconds)
    // Two steps in, one back, then on to the end; the system clock only moves forward.
    let documentSteps = [0, 1, 2, 1, 2, 3]

    let widths = tree.showMotion(to: move.target, steps: documentSteps.indices) { frame in
      (
        move.seconds(ofStep: documentSteps[frame], after: Self.laterDocumentSeconds),
        move.seconds(ofStep: frame)
      )
    }

    #expect(Self.widths(widths, match: documentSteps.map { move.widths[$0] }), "\(widths)")
  }

  /// A document clock far from zero, as an epoch clock, times motions by its steps.
  @Test func anEpochDocumentClockTimesMotionsByItsSteps() throws {
    let move = try SizeAnimationOracleMove.ofWidthOracle(SizeAnimationOracleMove.firstMove)
    let tree = MotionClockTree(width: move.origin, firstDocumentSeconds: Self.epochDocumentSeconds)

    let widths = tree.showMotion(to: move.target, steps: move.widths.indices) { step in
      (move.seconds(ofStep: step, after: Self.epochDocumentSeconds), move.seconds(ofStep: step))
    }

    #expect(Self.widths(widths, match: move.widths), "\(widths)")
  }

  /// A document clock that jumps so far that motion time loses its millisecond precision lands a
  /// running motion, as a jump past its end does (`clock-jump-mid` oracle); later motions run on
  /// the system clock while the document clock stays there.
  @Test(arguments: [0, -TimeInterval.greatestFiniteMagnitude])
  func aClockJumpPastMillisecondPrecisionLandsTheMotion(initialSeconds: TimeInterval) throws {
    let firstMove = try SizeAnimationOracleMove.ofWidthOracle(SizeAnimationOracleMove.firstMove)
    let secondMove = try SizeAnimationOracleMove.ofWidthOracle(SizeAnimationOracleMove.secondMove)
    let jumpSeconds = TimeInterval.greatestFiniteMagnitude
    let tree = MotionClockTree(width: firstMove.origin, firstDocumentSeconds: initialSeconds)
    tree.showMotion(to: firstMove.target, steps: [0]) { _ in (initialSeconds, 0) }

    let landedWidth = tree.show(
      documentSeconds: jumpSeconds, systemSeconds: firstMove.seconds(ofStep: 1))
    let nextWidths = tree.showMotion(to: secondMove.target, steps: secondMove.widths.indices) {
      step in
      (jumpSeconds, secondMove.seconds(ofStep: step, after: firstMove.seconds(ofStep: 2)))
    }

    #expect(landedWidth == firstMove.target)
    #expect(Self.widths(nextWidths, match: secondMove.widths), "\(nextWidths)")
  }

  /// A document clock that is not a number or infinite after a finite frame moves motions by the
  /// system time that passed and never shows a size that is not a number.
  @Test(arguments: [TimeInterval.nan, .infinity, -.infinity])
  func aNonFiniteDocumentClockMovesMotionsOnTheSystemClock(documentSeconds: TimeInterval) throws {
    let move = try SizeAnimationOracleMove.ofWidthOracle(SizeAnimationOracleMove.firstMove)
    let tree = MotionClockTree(width: move.origin)

    let widths = tree.showMotion(to: move.target, steps: move.widths.indices) { step in
      (documentSeconds, move.seconds(ofStep: step))
    }

    #expect(Self.widths(widths, match: move.widths), "\(widths)")
  }

  /// Whether `shown` is `expected`, width for width, to the oracles' rounding.
  private static func widths(_ shown: [CGFloat], match expected: [CGFloat]) -> Bool {
    shown.count == expected.count
      && zip(shown, expected).allSatisfy { abs($0 - $1) <= sizeAnimationBoundsTolerance }
  }
}

/// A root holding one box whose width a test changes, laid out through the size animations on a
/// document clock and a system clock the test sets per frame.
@MainActor private final class MotionClockTree {
  private var systemSeconds: TimeInterval = 0
  private lazy var layoutAnimations = NativeLayoutAnimations(systemSeconds: { [unowned self] in
    self.systemSeconds
  })
  private let box: NativeSizeAnimationLayoutItem
  private let root: NativeSizeAnimationLayoutItem

  private static let rootID = 1
  private static let boxID = 2
  /// Any height: the motions change only the width.
  private static let boxHeight: CGFloat = 10

  /// A box `width` wide, laid out first at `firstDocumentSeconds` and system time 0.
  init(width: CGFloat, firstDocumentSeconds: TimeInterval = 0) {
    var boxNode = NativeLayoutNode(kind: .box, componentID: Self.boxID)
    boxNode.widthType = NativeSwiftDimensionType.exact
    boxNode.widthValue = width
    boxNode.heightType = NativeSwiftDimensionType.exact
    boxNode.heightValue = Self.boxHeight
    box = NativeSizeAnimationLayoutItem(node: boxNode)
    root = NativeSizeAnimationLayoutItem(
      node: NativeLayoutNode(kind: .box, componentID: Self.rootID), children: [box])
    show(documentSeconds: firstDocumentSeconds, systemSeconds: 0)
  }

  /// Changes the box to `width`, then shows a frame per element of `steps` at the clocks
  /// `clocks(step)` gives; returns the box's width on each.
  @discardableResult
  func showMotion<Steps: Sequence<Int>>(
    to width: CGFloat, steps: Steps,
    clocks: (Int) -> (documentSeconds: TimeInterval, systemSeconds: TimeInterval)
  ) -> [CGFloat] {
    box.layoutNode.widthValue = width
    return steps.map { step in
      let (documentSeconds, systemSeconds) = clocks(step)
      return show(documentSeconds: documentSeconds, systemSeconds: systemSeconds)
    }
  }

  /// Shows a frame at document time `documentSeconds`, the system clock reading `systemSeconds`;
  /// returns the box's width.
  @discardableResult
  func show(documentSeconds: TimeInterval, systemSeconds: TimeInterval) -> CGFloat {
    self.systemSeconds = systemSeconds
    layoutAnimations.beginFrame(at: documentSeconds)
    root.frame = CGRect(origin: .zero, size: sizeAnimationDocumentSize)
    root.layoutAnimations = layoutAnimations
    for item in [root, box] { item.layoutCache.removeAll() }
    root.layOutTree(engine: NativeLayoutEngine())
    return box.frame.width
  }
}
