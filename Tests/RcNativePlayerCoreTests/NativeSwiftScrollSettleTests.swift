import Foundation
import Testing

@testable import RcNativePlayerCore

/// How a release settles on even notches, against AndroidX's `TouchExpression` and `VelocityEasing`.
@Suite struct NativeSwiftScrollSettleTests {
  /// `velocity-easing.reference.json`: AndroidX's own `VelocityEasing` run on the JVM by
  /// `velocity-easing.reference.java.txt`.
  private struct EasingReference: Decodable {
    struct Release: Decodable {
      let name: String
      let releasePosition: Float
      let destination: Float
      let slope: Float
      /// Set for a case that calls `VelocityEasing.config` with these limits directly, rather than
      /// as `TouchExpression.touchUp` does with its defaults.
      let maximumTime: Float?
      let maximumAcceleration: Float?
      let maximumVelocity: Float?
      let duration: Float
      let samples: [Sample]

      var easing: NativeSwiftVelocityEasing {
        if let maximumTime, let maximumAcceleration, let maximumVelocity {
          NativeSwiftVelocityEasing(
            from: releasePosition, to: destination, velocity: slope, maximumTime: maximumTime,
            maximumAcceleration: maximumAcceleration, maximumVelocity: maximumVelocity)
        } else {
          NativeSwiftVelocityEasing(
            from: releasePosition, to: destination, velocity: slope,
            limits: .touchExpressionDefaults)
        }
      }
    }
    /// AndroidX's position `seconds` after the release.
    struct Sample: Decodable {
      let seconds: Float
      let position: Float
    }
    let cases: [Release]
  }

  /// The fixture's case names this suite reads one by one.
  private enum ReferenceCaseName {
    static let overshootPastTheMaximum = "overshootPastTheMaximum"
    static let releaseAtRestBack = "releaseAtRestBack"
    static let releaseAtRestForward = "releaseAtRestForward"
  }

  private func easingReference() throws -> EasingReference {
    try JSONDecoder().decode(
      EasingReference.self, from: NativeTestFixtures.data("velocity-easing.reference.json"))
  }

  private func referenceRelease(named name: String) throws -> EasingReference.Release {
    try #require(try easingReference().cases.first { $0.name == name })
  }

  /// The expression word of the constant `value`.
  private static func constantWord(_ value: Float) -> UInt32 {
    value.bitPattern
  }

  /// `count` even notches over `[0, notchMaximum]` with a range of `[0, maximum]`, by default the
  /// suite's notches; released at rest unless a slope is given.
  private func stopPosition(
    from position: Float, slope: Float = 0, count: Float = notchCount,
    notchMaximum: Float = notchedLength, maximum: Float = notchedLength
  ) -> Float? {
    NativeSwiftEvenNotches.stopPosition(
      from: position, slope: slope, minimum: 0, maximum: maximum, count: count,
      notchMaximum: notchMaximum)
  }

  /// Bit for bit: the port keeps AndroidX's single-precision operation order.
  @Test func theSettleCurveIsAndroidXsVelocityEasing() throws {
    let reference = try easingReference()

    #expect(!reference.cases.isEmpty)
    for release in reference.cases {
      let easing = release.easing
      #expect(easing.duration == release.duration, "\(release.name)")
      for sample in release.samples {
        let position = easing.position(at: sample.seconds)
        #expect(
          position == sample.position,
          "\(release.name) at \(sample.seconds) s: \(position), AndroidX \(sample.position)")
      }
    }
  }

  /// Four notches over a 160-long range, 40 apart: round numbers, any count and range would do.
  private static let notchCount: Float = 4
  private static let notchedLength: Float = 160
  private static let notchSpacing = notchedLength / notchCount
  /// A 480-pixel page: 240 points at display scale 2.
  private static let page: Float = 480
  /// Short of half a notch, so rounding to the nearest notch goes back.
  private static let shortOfHalfANotch = 0.4 * notchSpacing
  /// A quarter of a notch: rounding to the nearest notch goes back from a quarter past one and on
  /// from a quarter short of the next.
  private static let quarterOfANotch = notchSpacing / 4
  private static let secondNotch = 2 * notchSpacing
  /// `getStopPosition` aims at half the slope further (TouchExpression.java:271), so a slope this
  /// many times a distance aims that far.
  private static let slopePerAimedDistance: Float = 2

  /// `getStopPosition`: a release at rest rounds to the nearest notch,
  /// `(int)(0.5 + position / spacing)` notches along.
  @Test func aReleaseAtRestSettlesOnTheNearestNotch() {
    let quarterPastTheFirstNotch = Self.notchSpacing + Self.quarterOfANotch
    let quarterShortOfTheSecondNotch = Self.secondNotch - Self.quarterOfANotch

    #expect(stopPosition(from: quarterPastTheFirstNotch) == Self.notchSpacing)
    #expect(stopPosition(from: quarterShortOfTheSecondNotch) == Self.secondNotch)
    #expect(stopPosition(from: Self.shortOfHalfANotch) == 0)
  }

  /// `getStopPosition` aims half the slope further and clamps the aim to the range first, then
  /// rounds it to the nearest notch.
  @Test func aFlingAimsHalfItsSlopeFurther() {
    let length = Self.notchedLength
    let released = Self.shortOfHalfANotch
    // Aims past the whole length, and just past half the first notch from the start, which a
    // smaller share of the slope would not reach.
    let flingPastTheRange = Self.slopePerAimedDistance * length
    let flingJustPastHalfTheFirstNotch =
      Self.slopePerAimedDistance * (Self.notchSpacing - Self.shortOfHalfANotch)

    #expect(stopPosition(from: released, slope: flingPastTheRange) == length)
    #expect(stopPosition(from: 0, slope: flingJustPastHalfTheFirstNotch) == Self.notchSpacing)
    #expect(stopPosition(from: length - released, slope: -flingPastTheRange) == 0)
  }

  /// The notches span the content while the travel stops at the maximum offset: four pages travel
  /// three, and a release short of the last page's start, nearer the fourth notch, stops at it.
  @Test func notchesOverTheContentStopAtTheMaximumOffset() {
    let content = Self.notchCount * Self.page
    let travel = content - Self.page
    let shortOfTheLastPage = Self.page / 4

    let onTheLastPage = travel - shortOfTheLastPage
    let flingFarPastTheEnd = Self.slopePerAimedDistance * content

    #expect(
      stopPosition(
        from: onTheLastPage, count: Self.notchCount, notchMaximum: content,
        maximum: travel) == travel)
    #expect(
      stopPosition(
        from: onTheLastPage, slope: flingFarPastTheEnd, count: Self.notchCount,
        notchMaximum: content, maximum: travel) == travel)
  }

  /// AndroidX's `(int)` count of 0 divides by zero and loads a NaN; this player does not settle.
  @Test func aCountThatTruncatesToZeroDoesNotSettle() {
    let countsThatTruncateToZero: [Float] = [0, 0.5, -0.5, .nan]

    for count in countsThatTruncateToZero {
      #expect(stopPosition(from: Self.notchSpacing, count: count) == nil)
    }
  }

  /// A negative step follows AndroidX's arithmetic: two notches counted backwards over the range
  /// step by `-range / 2`, and `(int)(0.5 + released / step)` is -1, so the notch is `range / 2`.
  @Test func aNegativeStepRoundsAsAndroidXDoes() {
    let backwardsCount: Float = -2
    let released = Self.notchedLength - Self.quarterOfANotch

    #expect(
      stopPosition(from: released, count: backwardsCount) == Self.notchedLength / -backwardsCount)
  }

  /// A slope that overflows is refused, where AndroidX eases to an infinity: both positions of
  /// `touchX · steepFactor` are finite, their difference over the slope's step is not.
  @Test func aReleaseWhoseSlopeOverflowsDoesNotSettle() {
    // Under the largest float (about 3.4e38) at the finger's position, and over it per second.
    let steepFactor: Float = 3e38
    let fingerX: Float = 0.5
    let fingerVelocity: Float = 2
    let expression = [
      NativeSwiftFloatExpression.referenceWord(forVariable: NativeSwiftSystemVariables.touchX),
      Self.constantWord(steepFactor),
      NativeSwiftFloatExpression.operatorWord(NativeSwiftFloatOperator.mul),
    ]
    let touchExpression = NativeSwiftScrollTouchExpression(
      positionID: Self.positionID, stopMode: NativeSwiftTouchStopMode.notchesEven,
      unresolvedExpression: expression, unresolvedMinimum: Self.constantWord(0),
      unresolvedMaximum: Self.constantWord(Self.notchedLength),
      unresolvedStopSpec: [Self.constantWord(Self.notchCount)],
      limits: .touchExpressionDefaults)
    let release = NativeSwiftPointerSample(
      x: fingerX, y: 0, velocityX: fingerVelocity, velocityY: 0)

    #expect(touchExpression.settle(releasedWith: release, values: [:], at: 0) == nil)
  }

  /// Only `STOP_NOTCHES_EVEN` settles here, even when another mode carries a notch spec.
  @Test func onlyEvenNotchesSettle() {
    let otherModes = [
      NativeSwiftTouchStopMode.gently, NativeSwiftTouchStopMode.instantly,
      NativeSwiftTouchStopMode.ends, NativeSwiftTouchStopMode.notchesPercents,
      NativeSwiftTouchStopMode.notchesAbsolute, NativeSwiftTouchStopMode.absolutePosition,
      NativeSwiftTouchStopMode.notchesSingleEven,
    ]

    #expect(
      Self.touchExpression(stopMode: NativeSwiftTouchStopMode.notchesEven).settlesOnEvenNotches)
    for mode in otherModes {
      #expect(!Self.touchExpression(stopMode: mode).settlesOnEvenNotches, "mode \(mode)")
    }
  }

  /// A count past 32 bits saturates as Java's `(int)` cast does, rather than trapping, which
  /// leaves notches so fine the release settles where it is.
  @Test func anEnormousCountSettlesWhereTheReleaseIs() throws {
    let released = Self.notchSpacing + Self.quarterOfANotch
    let withinAPixel: Float = 1
    let pastInt32 = Float(Int32.max) * 2

    for count: Float in [pastInt32, .infinity] {
      let settled = try #require(stopPosition(from: released, count: count))
      #expect(abs(settled - released) < withinAPixel, "count \(count)")
    }
  }

  /// `getStopPosition` clamps to the maximum first, so a minimum above the maximum (a maximum not
  /// laid out yet) wins.
  @Test func aMinimumAboveTheMaximumWins() {
    let minimum = Self.notchSpacing
    let unsetMaximum: Float = 0

    let settled = NativeSwiftEvenNotches.stopPosition(
      from: 0, slope: 0, minimum: minimum, maximum: unsetMaximum, count: Self.notchCount,
      notchMaximum: Self.notchedLength)

    #expect(settled == minimum)
  }

  /// A range with no length has one stop, its minimum.
  @Test func aRangeWithNoLengthSettlesOnItsMinimum() {
    #expect(stopPosition(from: 0, notchMaximum: 0, maximum: 0) == 0)
  }

  /// `apply` clamps each eased value to the range: `overshootPastTheMaximum` moves on before it
  /// turns back, and a maximum just past the release holds it there.
  @Test func theSettleIsHeldInsideTheRange() throws {
    let overshoot = try referenceRelease(named: ReferenceCaseName.overshootPastTheMaximum)
    let furthestPosition = try #require(overshoot.samples.map(\.position).max())
    // Halfway between the release and the curve's furthest point, so the curve passes it.
    let maximum = (overshoot.releasePosition + furthestPosition) / 2
    let settle = Self.settle(along: overshoot.easing, maximum: maximum)
    let pastTheMaximum = try #require(overshoot.samples.first { $0.position > maximum })

    #expect(
      settle.position(at: TimeInterval(pastTheMaximum.seconds), minimum: 0, maximum: maximum)
        == maximum)
  }

  /// Settling scrolls are equal when the same settles run: the positions a frame advanced to are
  /// storage, so an advanced copy still equals the one it came from.
  @Test func settlingScrollsAdvancedWithoutEndingASettleStayEqual() throws {
    let anyPositionID = 7
    let overshoot = try referenceRelease(named: ReferenceCaseName.overshootPastTheMaximum)
    let maximum = try #require(overshoot.samples.map(\.position).max())
    var settling = NativeSwiftSettlingScrolls()
    settling.start(
      settle: Self.settle(along: overshoot.easing, maximum: maximum), of: anyPositionID)
    var advanced = settling

    _ = advanced.advance(to: 0, resolveRangeBound: { _ in nil })

    #expect(advanced == settling)
  }

  /// A range word the session keeps is read each frame; one only a frame computes (an
  /// expression's output) holds the value it had at the release rather than clamping to zero.
  @Test func theRangeHoldsTheReleasesValueForAWordTheSessionDoesNotKeep() throws {
    let releaseAtRestBack = try referenceRelease(named: ReferenceCaseName.releaseAtRestBack)
    let midway = try #require(
      releaseAtRestBack.samples.first {
        $0.position > 0 && $0.position < releaseAtRestBack.releasePosition
      })
    let (seconds, referencePosition) = (TimeInterval(midway.seconds), midway.position)
    // A minimum above the curve's position then, so holding it shows.
    let range = NativeSwiftScrollSettle.PositionRange(
      unresolvedMinimum: Self.constantWord(0), unresolvedMaximum: Self.constantWord(0),
      minimumAtRelease: (referencePosition + releaseAtRestBack.releasePosition) / 2,
      maximumAtRelease: releaseAtRestBack.releasePosition)
    let settle = NativeSwiftScrollSettle(
      easing: releaseAtRestBack.easing, touchUpTime: 0, range: range)

    let unknownToTheSession = settle.position(at: seconds) { _ in nil }
    let keptByTheSession = settle.position(at: seconds) { _ in referencePosition }

    #expect(unknownToTheSession == range.minimumAtRelease)
    #expect(keptByTheSession == referencePosition)
  }

  /// `apply` ends the settle on the first frame past its duration, not on the frame at it.
  @Test func theSettleEndsOnlyPastItsDuration() throws {
    let releaseAtRestForward = try referenceRelease(
      named: ReferenceCaseName.releaseAtRestForward)
    let settle = Self.settle(
      along: releaseAtRestForward.easing, maximum: releaseAtRestForward.destination)
    // The next float past the duration: the session's clock is read in single precision.
    let justPast = TimeInterval(releaseAtRestForward.duration.nextUp)

    #expect(!settle.isFinished(at: TimeInterval(releaseAtRestForward.duration)))
    #expect(settle.isFinished(at: justPast))
  }

  /// A NaN minimum naming variable 0 is AndroidX's wrap mode, which this player does not settle.
  @Test func aWrapModeMinimumDoesNotSettle() {
    // The quiet NaN: its id bits, which `Utils.idFromNan` reads, are all zero.
    let wrapModeMinimum = Float.nan.bitPattern

    let touchExpression = Self.touchExpression(
      stopMode: NativeSwiftTouchStopMode.notchesEven, unresolvedMinimum: wrapModeMinimum)

    #expect(!touchExpression.settlesOnEvenNotches)
  }

  /// A notch maximum that is not finite makes the stop a NaN, which this player refuses rather than
  /// writing it as the scroll's position.
  @Test func aStopThatIsNotFiniteDoesNotSettle() {
    let followsTouchX = [
      NativeSwiftFloatExpression.referenceWord(forVariable: NativeSwiftSystemVariables.touchX)
    ]
    let touchExpression = Self.touchExpression(
      stopMode: NativeSwiftTouchStopMode.notchesEven, unresolvedExpression: followsTouchX,
      notchMaximum: .infinity)
    let releaseAtRest = NativeSwiftPointerSample(x: 0, y: 0, velocityX: 0, velocityY: 0)

    #expect(touchExpression.settle(releasedWith: releaseAtRest, values: [:], at: 0) == nil)
  }

  /// `touchUp` measures the slope over its own small step: at the bottom of `touchX²` the slope is
  /// `velocity² · step`, which for this release is a fraction of a pixel, so it settles where it is.
  @Test func theSlopeIsMeasuredOverTouchUpsStep() throws {
    let squareOfTouchX = [
      NativeSwiftFloatExpression.referenceWord(forVariable: NativeSwiftSystemVariables.touchX),
      NativeSwiftFloatExpression.referenceWord(forVariable: NativeSwiftSystemVariables.touchX),
      NativeSwiftFloatExpression.operatorWord(NativeSwiftFloatOperator.mul),
    ]
    let touchExpression = Self.touchExpression(
      stopMode: NativeSwiftTouchStopMode.notchesEven, unresolvedExpression: squareOfTouchX)
    // Slope 1 over AndroidX's 0.0001 s step, which a step of a second would make 10,000.
    let fingerVelocity: Float = 100
    let release = NativeSwiftPointerSample(x: 0, y: 0, velocityX: fingerVelocity, velocityY: 0)

    let settle = try #require(touchExpression.settle(releasedWith: release, values: [:], at: 0))

    #expect(settle.easing.destination == 0)
  }

  /// `TouchExpression`'s constructor reads the easing spec's limits only behind a zero tag and
  /// with at least four values.
  @Test func theEasingSpecSetsTheLimitsOnlyBehindAZeroTag() {
    let defaults = NativeSwiftSettleLimits.touchExpressionDefaults
    // Twice each default, so a limit read from the wrong place shows.
    let doubled = NativeSwiftSettleLimits(
      maximumTime: 2 * defaults.maximumTime,
      maximumAcceleration: 2 * defaults.maximumAcceleration,
      maximumVelocity: 2 * defaults.maximumVelocity)
    let tagged = Self.easingSpec(tag: Self.limitsTag, limits: doubled)
    let otherTag = Self.easingSpec(tag: Self.limitsTag + 1, limits: doubled)
    let withoutTheLastLimit = Array(tagged.dropLast())

    #expect(NativeSwiftSettleLimits(easingSpec: tagged) == doubled)
    #expect(NativeSwiftSettleLimits(easingSpec: otherTag) == defaults)
    #expect(NativeSwiftSettleLimits(easingSpec: withoutTheLastLimit) == defaults)
  }

  /// A NaN time limit (a NaN limit, or limits near the float maximum making it `∞/∞`) stays NaN,
  /// as `Math.min(2, …)` passes it on; every AndroidX stage then ends at once, so `getPos` returns
  /// the stop from the release on.
  @Test func aTimeLimitThatIsNotANumberSnapsToTheStop() {
    let huge = Float.greatestFiniteMagnitude
    let limitsNearTheMaximum = NativeSwiftSettleLimits(
      maximumTime: huge, maximumAcceleration: huge, maximumVelocity: huge)

    let easing = NativeSwiftVelocityEasing(
      from: Self.shortOfHalfANotch, to: 0, velocity: 0,
      limits: Self.limits(maximumVelocity: .nan))

    #expect(limitsNearTheMaximum.touchUpTimeLimit(forDistance: huge).isNaN)
    #expect(easing.position(at: 0) == 0)
  }

  /// A zero acceleration makes AndroidX's ramp duration a NaN, which its `>` test accepts, so
  /// `getPos` returns the stop from the release on.
  @Test func aZeroAccelerationSnapsToTheStop() {
    let easing = NativeSwiftVelocityEasing(
      from: Self.shortOfHalfANotch, to: 0, velocity: 0,
      limits: Self.limits(maximumAcceleration: 0))

    #expect(easing.position(at: 0) == 0)
  }

  /// AndroidX takes a tagged easing spec's limits as they are, whatever their values
  /// (TouchExpression.java:168-172).
  @Test func theEasingSpecsLimitsAreTakenAsTheyAre() {
    let defaults = NativeSwiftSettleLimits.touchExpressionDefaults
    for maximumTime: Float in [0, -defaults.maximumTime, .infinity, .nan] {
      let limits = NativeSwiftSettleLimits(
        maximumTime: maximumTime, maximumAcceleration: defaults.maximumAcceleration,
        maximumVelocity: defaults.maximumVelocity)

      let taken = NativeSwiftSettleLimits(
        easingSpec: Self.easingSpec(tag: Self.limitsTag, limits: limits))

      #expect(taken.maximumTime.bitPattern == maximumTime.bitPattern, "maximum time \(maximumTime)")
    }
  }

  /// A time limit that is not positive makes AndroidX's stages all end before the release, so
  /// `getPos` returns the stop from the release on: a zero or negative time, or rates that make
  /// `touchUp`'s limit zero or negative.
  @Test func aTimeLimitThatIsNotPositiveSnapsToTheStop() {
    let defaults = NativeSwiftSettleLimits.touchExpressionDefaults
    let limitsThatSnap = [
      Self.limits(maximumTime: 0), Self.limits(maximumTime: -defaults.maximumTime),
      Self.limits(maximumTime: -.infinity), Self.limits(maximumVelocity: -defaults.maximumVelocity),
      Self.limits(maximumVelocity: .infinity),
    ]

    for limits in limitsThatSnap {
      let taken = NativeSwiftSettleLimits(
        easingSpec: Self.easingSpec(tag: Self.limitsTag, limits: limits))

      let easing = NativeSwiftVelocityEasing(
        from: Self.shortOfHalfANotch, to: 0, velocity: 0, limits: taken)

      #expect(easing.position(at: 0) == 0, "\(limits)")
      #expect(easing.duration <= 0, "\(limits)")
    }
  }

  /// An infinite time limit is capped at `touchUp`'s longest settle, as `Math.min` caps it.
  @Test func anInfiniteTimeLimitIsCappedAtTheLongestSettle() {
    let easing = NativeSwiftVelocityEasing(
      from: Self.shortOfHalfANotch, to: 0, velocity: 0,
      limits: Self.limits(maximumTime: .infinity))

    #expect(easing.duration == Self.longestSettle)
  }

  /// A subnormal time limit makes AndroidX's cruise velocity overflow, so its curve writes a NaN
  /// at the release; this player snaps to the stop instead.
  @Test func limitsThatGiveNoFiniteCurveSnapToTheStop() {
    let subnormalTimeLimit = NativeSwiftSettleLimits(
      easingSpec: Self.easingSpec(
        tag: Self.limitsTag, limits: Self.limits(maximumTime: .leastNonzeroMagnitude)))

    let easing = NativeSwiftVelocityEasing(
      from: Self.shortOfHalfANotch, to: 0, velocity: 0, limits: subnormalTimeLimit)

    #expect(easing.position(at: 0) == 0)
    #expect(easing.duration == 0)
  }

  /// A scroll stored at an infinite position does not settle, where AndroidX writes a NaN.
  @Test func aReleaseFromAnInfinitePositionDoesNotSettle() {
    let followsTouchX = [
      NativeSwiftFloatExpression.referenceWord(forVariable: NativeSwiftSystemVariables.touchX)
    ]
    let touchExpression = Self.touchExpression(
      stopMode: NativeSwiftTouchStopMode.notchesEven, unresolvedExpression: followsTouchX)
    let releaseAtRest = NativeSwiftPointerSample(x: 0, y: 0, velocityX: 0, velocityY: 0)

    let settle = touchExpression.settle(
      releasedWith: releaseAtRest, values: [Self.positionID: .infinity], at: 0)

    #expect(settle == nil)
  }

  /// The default limits with one of them replaced.
  private static func limits(
    maximumTime: Float = NativeSwiftSettleLimits.touchExpressionDefaults.maximumTime,
    maximumAcceleration: Float = NativeSwiftSettleLimits.touchExpressionDefaults
      .maximumAcceleration,
    maximumVelocity: Float = NativeSwiftSettleLimits.touchExpressionDefaults.maximumVelocity
  ) -> NativeSwiftSettleLimits {
    NativeSwiftSettleLimits(
      maximumTime: maximumTime, maximumAcceleration: maximumAcceleration,
      maximumVelocity: maximumVelocity)
  }

  /// AndroidX's `touchUp` caps every settle at two seconds (TouchExpression.java:571).
  private static let longestSettle: Float = 2
  /// The tag of an easing spec that carries limits (TouchExpression.java:169).
  private static let limitsTag: Float = 0
  /// Any position variable: these touch expressions are not in a document.
  private static let positionID = 0

  /// An easing spec as the wire carries it: a tag, then the three limits.
  private static func easingSpec(tag: Float, limits: NativeSwiftSettleLimits) -> [UInt32] {
    [tag, limits.maximumTime, limits.maximumAcceleration, limits.maximumVelocity].map(constantWord)
  }

  /// A touch expression over `[0, notchedLength]` with `notchCount` notches, in `stopMode`.
  private static func touchExpression(
    stopMode: Int, unresolvedMinimum: UInt32 = constantWord(0),
    unresolvedExpression: [UInt32] = [], notchMaximum: Float = notchedLength
  ) -> NativeSwiftScrollTouchExpression {
    NativeSwiftScrollTouchExpression(
      positionID: positionID, stopMode: stopMode, unresolvedExpression: unresolvedExpression,
      unresolvedMinimum: unresolvedMinimum, unresolvedMaximum: constantWord(notchedLength),
      unresolvedStopSpec: [constantWord(notchCount), constantWord(notchMaximum)],
      limits: .touchExpressionDefaults)
  }

  /// A settle along `easing`, released at zero, inside `[0, maximum]`.
  private static func settle(along easing: NativeSwiftVelocityEasing, maximum: Float)
    -> NativeSwiftScrollSettle
  {
    NativeSwiftScrollSettle(
      easing: easing, touchUpTime: 0,
      range: NativeSwiftScrollSettle.PositionRange(
        unresolvedMinimum: constantWord(0), unresolvedMaximum: constantWord(maximum),
        minimumAtRelease: 0, maximumAtRelease: maximum))
  }
}
