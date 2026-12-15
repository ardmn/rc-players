#if canImport(UIKit)
  import Foundation
  import RcNativePlayerCore
  import RcNativePlayerTestDocuments
  import Testing
  import UIKit

  @testable import RcNativePlayerUIKit

  // Cell -> test map of the input matrix: in the pull request description.
  /// Layout motion cells the oracle tables do not cover, through the real native player.
  /// Expected values come from the `width-step100` table or AndroidX source at 2aaa8d5aa2cf.
  @MainActor @Suite struct NativeLayoutMotionEdgeTests {
    typealias Document = LayoutMotionDocument

    static let boxID = Document.boxID
    static let columnID = Document.columnID
    /// The table step: 100 ms between two motion samples.
    static let step = LayoutMotionSamples.tableStepMilliseconds
    /// The motion's duration in steps: 300 ms.
    static let motionSteps = 3
    static let motionEnd = step * Double(motionSteps)
    /// A millisecond before the motion's end.
    static let justBeforeTheEnd = motionEnd - 1
    nonisolated static let firstTarget: Float = 16
    static let secondTarget: Float = 100
    /// A box offset, in px.
    static let offset: Float = 10
    /// The tick interval when sampling a whole motion, in milliseconds.
    static let samplingStep: Double = 10

    static func shownWidth(_ driver: LayoutMotionPlayer) throws -> CGFloat {
      try driver.shownBounds(of: boxID, in: columnID).width
    }

    /// Opens `document` and starts box 10's motion to `target` at clock 0.
    static func playerMovingTheBox(
      to target: Float = firstTarget, in document: Document = Document(),
      clockOrigin: TimeInterval = LayoutMotionPlayer.defaultClockOrigin
    ) async throws -> LayoutMotionPlayer {
      let driver = try await LayoutMotionPlayer(
        data: document.documentBytes, clockOrigin: clockOrigin)
      try await driver.writeWidth(target)
      try await driver.showFrame(atMilliseconds: 0)
      return driver
    }

    // MARK: - Ticks and frames

    @Test func aMotionTickWithoutANewFrameAdvancesTheShownFrame() async throws {
      let samples = try LayoutMotionSamples.zeroToSixteen()
      let driver = try await Self.playerMovingTheBox()
      let boxView = try driver.componentView(Self.boxID)

      var widths: [CGFloat] = [try Self.shownWidth(driver)]
      for index in 1...Self.motionSteps {
        driver.setClock(milliseconds: Self.step * Double(index))
        driver.tick()
        widths.append(try Self.shownWidth(driver))
      }

      #expect(
        zip(widths, samples).allSatisfy { abs($0 - $1) <= layoutMotionTolerance }, "\(widths)")
      #expect(try driver.componentView(Self.boxID) === boxView, "the box's view was replaced")
    }

    @Test func layingOutAgainAtOneClockLeavesTheMotionUnchanged() async throws {
      let samples = try LayoutMotionSamples.zeroToSixteen()
      let driver = try await Self.playerMovingTheBox()
      try await driver.showFrame(atMilliseconds: Self.step)

      try await driver.settle()
      driver.tick()
      try await driver.showFrame(atMilliseconds: Self.step)
      let widthAfterRepeatedPasses = try Self.shownWidth(driver)
      try await driver.showFrame(atMilliseconds: Self.step * 2)

      #expect(abs(widthAfterRepeatedPasses - samples[1]) <= layoutMotionTolerance)
      #expect(abs(try Self.shownWidth(driver) - samples[2]) <= layoutMotionTolerance)
    }

    @Test func theFrameDemandFollowsTheMotion() async throws {
      let driver = try await LayoutMotionPlayer(data: Document().documentBytes)
      try await driver.showFrame(atMilliseconds: 0)
      let demandOnAnUnchangedFrame = driver.player.hasLayoutMotion

      try await driver.writeWidth(Self.firstTarget)
      try await driver.showFrame(atMilliseconds: 0)
      let demandAtTheStart = driver.player.hasLayoutMotion
      driver.setClock(milliseconds: Self.justBeforeTheEnd)
      driver.tick()
      let demandJustBeforeTheEnd = driver.player.hasLayoutMotion
      // ComponentAnimation.java:424-426: done once the elapsed time reaches the duration.
      driver.setClock(milliseconds: Self.motionEnd)
      driver.tick()

      #expect(!demandOnAnUnchangedFrame, "a frame that changes nothing asks for frames")
      #expect(demandAtTheStart && demandJustBeforeTheEnd)
      #expect(!driver.player.hasLayoutMotion, "the motion still asks for frames after its end")
    }

    @Test func aMotionOnAWallClockScaleClockFollowsTheTable() async throws {
      // Seconds since 1970 in 2027: a host passing a wall clock.
      let wallClockSeconds: TimeInterval = 1_800_000_000
      let samples = try LayoutMotionSamples.zeroToSixteen()
      let driver = try await Self.playerMovingTheBox(clockOrigin: wallClockSeconds)

      var widths: [CGFloat] = [try Self.shownWidth(driver)]
      for index in 1...Self.motionSteps {
        try await driver.showFrame(atMilliseconds: Self.step * Double(index))
        widths.append(try Self.shownWidth(driver))
      }

      #expect(
        zip(widths, samples).allSatisfy { abs($0 - $1) <= layoutMotionTolerance }, "\(widths)")
    }

    // MARK: - Non-finite clock

    @Test(arguments: [TimeInterval.nan, .infinity, -.infinity])
    func aNonFiniteClockShowsTheTargetAtOnceAndTheNextFiniteFrameIsNormal(
      _ nonFinite: TimeInterval
    ) async throws {
      let laterSamples = try LayoutMotionSamples.sixteenToHundred()
      let driver = try await Self.playerMovingTheBox()
      try await driver.showFrame(atMilliseconds: Self.step)

      driver.clock.set(nonFinite)
      driver.player.renderFrame(at: driver.seconds(atMilliseconds: Self.step))
      try await driver.settle()
      driver.tick()
      let widthOnTheNonFiniteFrame = try Self.shownWidth(driver)
      let demandAfterTheSnap = driver.player.hasLayoutMotion
      driver.setClock(milliseconds: Self.step * 2)
      try await driver.writeWidth(Self.secondTarget)
      try await driver.showFrame(atMilliseconds: Self.step * 2)
      try await driver.showFrame(atMilliseconds: Self.step * 3)

      #expect(widthOnTheNonFiniteFrame == CGFloat(Self.firstTarget))
      #expect(!demandAfterTheSnap, "a snapped motion still asks for frames")
      #expect(abs(try Self.shownWidth(driver) - laterSamples[1]) <= layoutMotionTolerance)
    }

    @Test(arguments: [TimeInterval.nan, .infinity, -.infinity])
    func aMotionTickAtANonFiniteClockShowsTheTarget(_ nonFinite: TimeInterval) async throws {
      let driver = try await Self.playerMovingTheBox()
      try await driver.showFrame(atMilliseconds: Self.step)

      driver.clock.set(nonFinite)
      driver.tick()

      #expect(try Self.shownWidth(driver) == CGFloat(Self.firstTarget))
      #expect(!driver.player.hasLayoutMotion, "a motion ended by the tick still asks for frames")
    }

    @Test(arguments: [TimeInterval.nan, .infinity, -.infinity])
    func aLayoutChangeAtANonFiniteClockShowsTheNewTarget(_ nonFinite: TimeInterval) async throws {
      let driver = try await Self.playerMovingTheBox()
      try await driver.showFrame(atMilliseconds: Self.step)

      driver.clock.set(nonFinite)
      try await driver.writeWidth(Self.secondTarget)
      driver.player.renderFrame(at: driver.seconds(atMilliseconds: Self.step))
      try await driver.settle()

      #expect(try Self.shownWidth(driver) == CGFloat(Self.secondTarget))
    }

    // MARK: - Components that never move

    /// BoxLayout.java:140 runs the compute, LayoutComputeOperation.java:274 sets `allowsAnimation`
    /// from `animateChanges`, and Component.java:1282 then shows the layout at once.
    @Test func aLayoutComputeThatDoesNotAnimateChangesShowsTheLayoutAtOnce() async throws {
      var document = Document()
      document.parentIsBox = true
      document.layoutComputeAnimates = false

      let driver = try await Self.playerMovingTheBox(in: document)

      #expect(try Self.shownWidth(driver) == CGFloat(Self.firstTarget))
      #expect(!driver.player.hasLayoutMotion)
    }

    /// Component.java:1283: a `LayoutComponentContent` never animates, while its box does.
    @Test func aContentWrapperIsShownAtItsLayoutWhileItsBoxMoves() async throws {
      var document = Document()
      document.contentPadding = 1
      document.hasFillChild = true
      let contentID = Self.boxID + Document.contentIDOffset

      let driver = try await Self.playerMovingTheBox(in: document)
      let contentMidMotion = try driver.shownBounds(of: contentID, in: Self.boxID)
      let boxMidMotion = try Self.shownWidth(driver)
      try await driver.showFrame(atMilliseconds: Self.motionEnd)

      #expect(boxMidMotion < CGFloat(Self.firstTarget), "the box itself does not move")
      #expect(contentMidMotion == (try driver.shownBounds(of: contentID, in: Self.boxID)))
    }

    // MARK: - Overshooting curves

    struct OvershootCase: Sendable, CustomTestStringConvertible {
      let easing: Int
      let from: Float
      let to: Float
      var testDescription: String { "easing \(easing): \(from) -> \(to)" }
    }

    /// CubicEasing.java:38-39: ANTICIPATE dips below its start, OVERSHOOT passes its end.
    nonisolated static let overshootCases = [
      OvershootCase(easing: Document.cubicAnticipate, from: 0, to: firstTarget),
      OvershootCase(easing: Document.cubicOvershoot, from: firstTarget, to: 0),
    ]

    @Test(arguments: overshootCases)
    func anOvershootingCurveNeverShowsANegativeSizeAndEndsOnTheTarget(_ curve: OvershootCase)
      async throws
    {
      let document = Document(initialWidth: curve.from, motionEasing: curve.easing)
      let driver = try await Self.playerMovingTheBox(to: curve.to, in: document)

      var shown: [CGRect] = []
      for milliseconds in stride(from: Self.samplingStep, to: Self.motionEnd, by: Self.samplingStep)
      {
        driver.setClock(milliseconds: milliseconds)
        driver.tick()
        shown.append(try driver.shownBounds(of: Self.boxID, in: Self.columnID))
      }
      driver.setClock(milliseconds: Self.motionEnd)
      driver.tick()

      #expect(shown.allSatisfy { $0.width >= 0 && $0.minX >= -layoutMotionTolerance }, "\(shown)")
      #expect(
        shown.contains { $0.width > 0 && $0.width < CGFloat(Self.firstTarget) }, "never moved")
      #expect(try Self.shownWidth(driver) == CGFloat(curve.to))
    }

    /// CubicEasing.java:39: OVERSHOOT passes its end before the duration is over, and the motion
    /// ends by elapsed time (ComponentAnimation.java:422-427), not when the curve first reaches 1.
    @Test func anOvershootGrowingPastItsTargetKeepsMovingUntilTheDurationEnds() async throws {
      let document = Document(motionEasing: Document.cubicOvershoot)
      let driver = try await Self.playerMovingTheBox(in: document)

      var widths: [CGFloat] = []
      for milliseconds in stride(from: Self.samplingStep, to: Self.motionEnd, by: Self.samplingStep)
      {
        driver.setClock(milliseconds: milliseconds)
        driver.tick()
        widths.append(try Self.shownWidth(driver))
      }

      let peak = try #require(widths.max())
      let peakIndex = try #require(widths.firstIndex(of: peak))

      #expect(peak > CGFloat(Self.firstTarget), "never passed the target: \(widths)")
      #expect(
        widths[(peakIndex + 1)...].contains { $0 < peak && $0 > CGFloat(Self.firstTarget) },
        "did not keep moving back towards the target: \(widths)")
    }

    // MARK: - Visibility

    @Test func goingGoneMidMotionStopsItAndVisibleAgainShowsTheLayoutAtOnce() async throws {
      let driver = try await Self.playerMovingTheBox(in: Document(hasVisibility: true))
      try await driver.showFrame(atMilliseconds: Self.step)

      try await driver.writeVisibility(NativeSwiftVisibility.gone)
      try await driver.showFrame(atMilliseconds: Self.step)
      let hiddenWhileGone = try driver.componentView(Self.boxID).isHidden
      let demandWhileGone = driver.player.hasLayoutMotion
      try await driver.writeWidth(Self.secondTarget)
      try await driver.showFrame(atMilliseconds: Self.step * 2)
      // ComponentAnimation.java:330-337: entering from GONE snaps to the new layout.
      try await driver.writeVisibility(NativeSwiftVisibility.visible)
      try await driver.showFrame(atMilliseconds: Self.step * 2)

      #expect(hiddenWhileGone && !demandWhileGone)
      #expect(try !driver.componentView(Self.boxID).isHidden)
      #expect(
        abs(try Self.shownWidth(driver) - CGFloat(Self.secondTarget)) <= layoutMotionTolerance)
      #expect(!driver.player.hasLayoutMotion, "the box moves in from its GONE bounds")
    }

    // MARK: - Offset (LayoutComponent.java:757-765 applies it at paint)

    @Test func anOffsetChangeAloneMovesTheBoxAtOnce() async throws {
      let document = Document(initialWidth: Self.firstTarget, hasOffset: true)
      let driver = try await LayoutMotionPlayer(data: document.documentBytes)

      try await driver.writeOffset(Self.offset)
      try await driver.showFrame(atMilliseconds: 0)

      let expected = CGRect(
        x: CGFloat(Self.offset), y: 0, width: CGFloat(Self.firstTarget),
        height: CGFloat(Document.boxHeight))
      #expect(shownBoundsMatch(try driver.shownBounds(of: Self.boxID, in: Self.columnID), expected))
      #expect(!driver.player.hasLayoutMotion, "an offset change started a motion")
    }

    @Test func duringAMotionTheShownFrameIsTheMotionBoundsPlusTheOffset() async throws {
      let samples = try LayoutMotionSamples.zeroToSixteen()
      let driver = try await LayoutMotionPlayer(data: Document(hasOffset: true).documentBytes)
      try await driver.writeOffset(Self.offset)
      try await driver.showFrame(atMilliseconds: 0)

      try await driver.writeWidth(Self.firstTarget)
      try await driver.showFrame(atMilliseconds: 0)
      try await driver.showFrame(atMilliseconds: Self.step)

      let expected = CGRect(
        x: CGFloat(Self.offset), y: 0, width: samples[1], height: CGFloat(Document.boxHeight))
      #expect(shownBoundsMatch(try driver.shownBounds(of: Self.boxID, in: Self.columnID), expected))
    }

    // MARK: - Children and the host size

    @Test func aFillChildOfAnAnimatingBoxMovesWithItFromTheSameFrame() async throws {
      let samples = try LayoutMotionSamples.zeroToSixteen()
      let driver = try await Self.playerMovingTheBox(in: Document(hasFillChild: true))

      var childBounds: [CGRect] = [try driver.shownBounds(of: Document.childID, in: Self.boxID)]
      for index in 1...Self.motionSteps {
        try await driver.showFrame(atMilliseconds: Self.step * Double(index))
        childBounds.append(try driver.shownBounds(of: Document.childID, in: Self.boxID))
      }

      let expected = samples.map {
        CGRect(x: 0, y: 0, width: $0, height: CGFloat(Document.boxHeight))
      }
      #expect(zip(childBounds, expected).allSatisfy { shownBoundsMatch($0, $1) }, "\(childBounds)")
    }

    @Test func aHostResizeWithWrapContentMovesAFillChildToTheNewWidth() async throws {
      // A shrink by 16 px, so the 0 -> 16 samples give the motion: 116 - sample.
      let widerSide = CGFloat(Document.side) + CGFloat(Self.firstTarget)
      let samples = try LayoutMotionSamples.zeroToSixteen()
      let driver = try await LayoutMotionPlayer(
        data: Document(boxFillsWidth: true).documentBytes, contentSizing: .wrapContent,
        size: CGSize(width: widerSide, height: CGFloat(Document.side)))
      try #require(abs(try Self.shownWidth(driver) - widerSide) <= layoutMotionTolerance)

      driver.player.frame.size.width = CGFloat(Document.side)
      driver.player.setNeedsLayout()
      var widths: [CGFloat] = []
      for index in 0...Self.motionSteps {
        try await driver.showFrame(atMilliseconds: Self.step * Double(index))
        widths.append(try Self.shownWidth(driver))
      }

      // RemoteComposeView.java:1287-1290 lays out again; ComponentAnimation.java:250-253.
      let expected = samples.map { widerSide - $0 }
      #expect(
        zip(widths, expected).allSatisfy { abs($0 - $1) <= layoutMotionTolerance }, "\(widths)")
    }

    // MARK: - Release

    @Test func aPlayerReleasedMidMotionDeallocatesWithItsComponentViews() async throws {
      weak var releasedPlayer: RemoteComposeNativePlayerView?
      weak var releasedDocumentView: NativeDocumentView?
      weak var releasedBoxView: NativeComponentView?
      do {
        let window = UIWindow(
          frame: CGRect(x: 0, y: 0, width: Document.side, height: Document.side))
        let driver = try await LayoutMotionPlayer(data: Document().documentBytes)
        window.addSubview(driver.player)
        window.isHidden = false
        try await driver.writeWidth(Self.firstTarget)
        try await driver.showFrame(atMilliseconds: 0)
        try #require(driver.player.hasLayoutMotion, "the box is not moving")
        releasedPlayer = driver.player
        releasedDocumentView = try driver.documentView()
        releasedBoxView = try driver.componentView(Self.boxID)
        driver.player.removeFromSuperview()
        window.isHidden = true
      }

      try await waitUntil("the player and its views deallocate") {
        releasedPlayer == nil && releasedDocumentView == nil && releasedBoxView == nil
      }
    }
  }
#endif
