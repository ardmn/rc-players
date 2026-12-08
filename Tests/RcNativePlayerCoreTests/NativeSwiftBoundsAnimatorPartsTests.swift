import Foundation
import Testing

@_spi(LayoutAnimation) @testable import RcNativePlayerCore

/// The contracts of the animator's parts: the frame clock, the host's landing request, and the
/// table of component states with its moving set.
@Suite struct NativeSwiftBoundsAnimatorPartsTests {
  private typealias Animator = NativeSwiftBoundsAnimator
  private typealias Bounds = AnimatorTestBounds
  private typealias Clock = AnimatorTestClock

  private static let componentID = AnimatingHost.componentID

  @Test func aLaterFrameTimeAdvancesTheClockForward() {
    let frame = Animator.Frame.initial.next(at: Clock.laterMotionStartSeconds)

    let following = frame.next(at: Clock.laterMotionStartSeconds + Clock.oracleStepSeconds)

    #expect(following.number == frame.number + 1)
    #expect(following.timeSeconds == Clock.laterMotionStartSeconds + Clock.oracleStepSeconds)
    #expect(!following.clockWentBack)
  }

  @Test func anEarlierFrameTimeSaysTheClockWentBack() {
    let frame = Animator.Frame.initial.next(at: Clock.laterMotionStartSeconds)

    let following = frame.next(at: 0)

    #expect(following.timeSeconds == 0)
    #expect(following.clockWentBack)
  }

  @Test(arguments: [TimeInterval.nan, .infinity, -.infinity])
  func aNonFiniteFrameTimeKeepsTheLastFiniteTime(nonFiniteSeconds: TimeInterval) {
    let frame = Animator.Frame.initial.next(at: Clock.laterMotionStartSeconds)

    let following = frame.next(at: nonFiniteSeconds)

    #expect(following.number == frame.number + 1)
    #expect(following.timeSeconds == Clock.laterMotionStartSeconds)
    #expect(!following.clockWentBack)
  }

  @Test func aLandingRequestHoldsUntilTheFrameAfterALayoutPass() {
    let requested = Animator.Landing.requested
    let afterFrameWithoutLayout = requested.afterFrame
    let afterLayout = requested.afterLayout

    #expect(afterFrameWithoutLayout == .requested)
    #expect(afterLayout == .landedCurrentFrame && afterLayout.afterLayout == .landedCurrentFrame)
    #expect(afterLayout.afterFrame == .none)
    #expect(Animator.Landing.none.afterLayout == .none)
  }

  @Test func aComponentWithAMotionCountsAsMovingUntilItsTimeIsOver() {
    var table = Self.tableMovingComponent(from: Bounds.narrow, to: Bounds.wide)
    #expect(table.hasMovingComponent && table.isMoving(componentID: Self.componentID))

    table.endMotionsDone(at: Clock.motionEndSeconds - Clock.oracleStepSeconds)
    #expect(table.isMoving(componentID: Self.componentID))

    table.endMotionsDone(at: Clock.motionEndSeconds)
    #expect(!table.hasMovingComponent && !table.isMoving(componentID: Self.componentID))
  }

  @Test func aMotionWhoseTimeIsOverLeavesTheTrackAtItsTarget() {
    var table = Self.tableMovingComponent(from: Bounds.narrow, to: Bounds.wide)

    table.endMotionsDone(at: Clock.motionEndSeconds)

    #expect(table[Self.componentID]?.track.motion == nil)
    #expect(table[Self.componentID]?.track.shownBounds == Bounds.wide)
  }

  @Test func aComponentWhoseStateEndsItsMotionStopsMoving() {
    var table = Self.tableMovingComponent(from: Bounds.narrow, to: Bounds.wide)

    table.update(componentID: Self.componentID) { state in state?.hide(in: Self.frame(at: 0)) }

    #expect(!table.hasMovingComponent)
    #expect(table[Self.componentID]?.track.isHidden == true)
  }

  @Test func aForgottenComponentStopsMoving() {
    var table = Self.tableMovingComponent(from: Bounds.narrow, to: Bounds.wide)

    table.update(componentID: Self.componentID) { state in state = nil }

    #expect(!table.hasMovingComponent)
    #expect(table[Self.componentID] == nil)
  }

  @Test func anotherComponentsUpdateLeavesAMovingOneMoving() {
    var table = Self.tableMovingComponent(from: Bounds.narrow, to: Bounds.wide)

    table.update(componentID: Self.componentID + 1) { state in state = nil }

    #expect(table.isMoving(componentID: Self.componentID))
  }

  @Test(arguments: [Float.nan, .infinity, -.infinity])
  func aNonFiniteLayoutForgetsTheComponentsState(nonFiniteWidth: Float) {
    var table = Self.tableMovingComponent(from: Bounds.narrow, to: Bounds.wide)
    let frame = Self.frame(at: 0).next(at: Clock.oracleStepSeconds)

    let shown = table.update(componentID: Self.componentID) { state in
      Animator.ComponentState.layOut(
        Self.laidOutComponent(at: Bounds.bounds(width: nonFiniteWidth)), updating: &state,
        in: frame, landsAtOnce: false, startsMotion: true)
    }

    #expect(shown.width.isNaN || shown.width.isInfinite)
    #expect(table[Self.componentID] == nil)
    #expect(!table.hasMovingComponent)
  }

  /// "Shown at once" holds only for the frame that showed it, so a later frame's children of a
  /// container laid out at once before still animate.
  @Test func aComponentShownAtOnceIsNotShownAtOnceInTheNextFrame() {
    var host = AnimatingHost()
    host.frame(at: 0, layingOut: Bounds.narrow)
    #expect(host.animator.isShownAtOnce(componentID: Self.componentID))

    host.animator.beginFrame(at: Clock.oracleStepSeconds)

    #expect(!host.animator.isShownAtOnce(componentID: Self.componentID))
  }

  /// Every pass of a component's first frame shows it at once, so its children land with it.
  @Test func aComponentLaidOutAgainInItsFirstFrameIsStillShownAtOnce() {
    var host = AnimatingHost()
    host.frame(at: 0, layingOut: Bounds.narrow)

    host.layOutAgain(bounds: Bounds.wide)

    #expect(host.animator.isShownAtOnce(componentID: Self.componentID))
  }

  /// A frame of number 1 at `timeSeconds`.
  private static func frame(at timeSeconds: TimeInterval) -> Animator.Frame {
    Animator.Frame.initial.next(at: timeSeconds)
  }

  /// A table whose component was laid out at `origin` and then, a frame later at time 0, at
  /// `target` over the default spec.
  private static func tableMovingComponent(
    from origin: NativeSwiftComponentBounds, to target: NativeSwiftComponentBounds
  ) -> Animator.ComponentTable {
    var table = Animator.ComponentTable()
    let first = frame(at: 0)
    for (frame, bounds) in [(first, origin), (first.next(at: 0), target)] {
      _ = table.update(componentID: componentID) { state in
        Animator.ComponentState.layOut(
          laidOutComponent(at: bounds), updating: &state, in: frame, landsAtOnce: false,
          startsMotion: true)
      }
    }
    return table
  }

  private static func laidOutComponent(at bounds: NativeSwiftComponentBounds)
    -> NativeSwiftLaidOutComponent
  {
    NativeSwiftLaidOutComponent(
      componentID: componentID, bounds: bounds, isHidden: false, animationSpecID: nil,
      animationSpec: nil)
  }
}
