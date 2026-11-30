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
      /// Pairs of seconds after the release and AndroidX's position then.
      let samples: [[Float]]

      private enum CodingKeys: String, CodingKey {
        case name, destination, slope, maximumTime, maximumAcceleration, maximumVelocity, duration
        case samples
        case releasePosition = "value"
      }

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
    let cases: [Release]
  }

  /// Float arithmetic in a different order than the JVM's rounds differently in the last place.
  private static let easingTolerance: Float = 0.001

  private func easingReference() throws -> EasingReference {
    try JSONDecoder().decode(
      EasingReference.self, from: NativeTestFixtures.data("velocity-easing.reference.json"))
  }

  /// Even notches over `[0, notchMaximum]` with a range of `[0, maximum]`, released at rest unless
  /// a slope is given.
  private func stopPosition(
    from position: Float, slope: Float = 0, count: Float, notchMaximum: Float, maximum: Float
  ) -> Float? {
    NativeSwiftEvenNotches.stopPosition(
      from: position, slope: slope, minimum: 0, maximum: maximum, count: count,
      notchMaximum: notchMaximum)
  }

  @Test func theSettleCurveIsAndroidXsVelocityEasing() throws {
    let reference = try easingReference()

    #expect(!reference.cases.isEmpty)
    for release in reference.cases {
      let easing = release.easing
      #expect(abs(easing.duration - release.duration) <= Self.easingTolerance, "\(release.name)")
      for sample in release.samples {
        let (seconds, androidXPosition) = (sample[0], sample[1])
        let position = easing.position(at: seconds)
        #expect(
          abs(position - androidXPosition) <= Self.easingTolerance,
          "\(release.name) at \(seconds) s: \(position), AndroidX \(androidXPosition)")
      }
    }
  }

  /// Four notches over a 160-long range, 40 apart: round numbers, any count and range would do.
  private static let notchCount: Float = 4
  private static let range: Float = 160
  private static let spacing = range / notchCount
  /// A 480-pixel page: 240 points at display scale 2.
  private static let page: Float = 480
  /// Short of half a notch, so rounding to the nearest notch goes back.
  private static let shortOfHalfANotch = 0.4 * spacing
  /// A quarter of a notch: rounding to the nearest notch goes back from a quarter past one and on
  /// from a quarter short of the next.
  private static let quarterOfANotch = spacing / 4

  /// `getStopPosition`: a release at rest rounds to the nearest notch,
  /// `(int)(0.5 + position / spacing)` notches along.
  @Test func aReleaseAtRestSettlesOnTheNearestNotch() {
    let (count, range, spacing) = (Self.notchCount, Self.range, Self.spacing)
    let quarterPastTheFirstNotch = spacing + Self.quarterOfANotch
    let quarterShortOfTheSecondNotch = 2 * spacing - Self.quarterOfANotch

    #expect(
      stopPosition(
        from: quarterPastTheFirstNotch, count: count, notchMaximum: range, maximum: range)
        == spacing)
    #expect(
      stopPosition(
        from: quarterShortOfTheSecondNotch, count: count, notchMaximum: range, maximum: range)
        == 2 * spacing)
    #expect(
      stopPosition(from: Self.shortOfHalfANotch, count: count, notchMaximum: range, maximum: range)
        == 0)
  }

  /// `getStopPosition` aims half the slope further and clamps the aim to the range first: an aim
  /// past the end settles on the end, a small one rounds to the nearest notch, and one before the
  /// start settles on the start.
  @Test func aFlingAimsHalfItsSlopeFurther() {
    let (count, range, spacing) = (Self.notchCount, Self.range, Self.spacing)
    let released = Self.shortOfHalfANotch
    // Half of each slope: past the whole range, and three quarters of a notch, which carries the
    // release past half the first notch.
    let flingPastTheRange = 2 * range
    let flingPastHalfTheFirstNotch = 2 * (3 * Self.quarterOfANotch)

    #expect(
      stopPosition(
        from: released, slope: flingPastTheRange, count: count, notchMaximum: range,
        maximum: range) == range)
    #expect(
      stopPosition(
        from: released, slope: flingPastHalfTheFirstNotch, count: count, notchMaximum: range,
        maximum: range) == spacing)
    #expect(
      stopPosition(
        from: range - released, slope: -flingPastTheRange, count: count, notchMaximum: range,
        maximum: range) == 0)
  }

  /// The notches span the content while the travel stops at the maximum offset: four pages travel
  /// three, and a release short of the last page's start, nearer the fourth notch, stops at it.
  @Test func notchesOverTheContentStopAtTheMaximumOffset() {
    let content = Self.notchCount * Self.page
    let travel = content - Self.page
    let shortOfTheLastPage = Self.page / 4

    let onTheLastPage = travel - shortOfTheLastPage
    let flingFarPastTheEnd = 2 * content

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
    for count: Float in [0, 0.5, -0.5, .nan] {
      #expect(
        stopPosition(
          from: Self.spacing, count: count, notchMaximum: Self.range,
          maximum: Self.range) == nil)
    }
  }

  /// A negative step follows AndroidX's arithmetic: two notches counted backwards over the range
  /// step by `-range / 2`, and `(int)(0.5 + released / step)` is -1, so the notch is `range / 2`.
  @Test func aNegativeStepRoundsAsAndroidXDoes() {
    let backwardsCount: Float = -2
    let released = Self.range - Self.quarterOfANotch

    #expect(
      stopPosition(
        from: released, count: backwardsCount, notchMaximum: Self.range,
        maximum: Self.range) == Self.range / 2)
  }

  /// A slope that overflows a float is refused, where AndroidX would ease to an infinity: both
  /// positions of `touchX · steepFactor` are finite, but their difference over the slope's step
  /// is not.
  @Test func aReleaseWhoseSlopeOverflowsDoesNotSettle() {
    // Under the largest float (about 3.4e38) at the finger's position, and over it per second.
    let steepFactor: Float = 3e38
    let fingerX: Float = 0.5
    let fingerVelocity: Float = 2
    let expression = [
      NativeSwiftFloatExpression.referenceWord(NativeSwiftSystemVariables.touchX),
      steepFactor.bitPattern, NativeSwiftFloatExpression.operatorWord(NativeSwiftFloatOperator.mul),
    ]
    let touchExpression = NativeSwiftScrollTouchExpression(
      positionID: 0, stopMode: NativeSwiftTouchStopMode.notchesEven,
      unresolvedExpression: expression, unresolvedMinimum: Float(0).bitPattern,
      unresolvedMaximum: Self.range.bitPattern, unresolvedStopSpec: [Self.notchCount.bitPattern],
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
    let released = Self.spacing + Self.quarterOfANotch
    let withinAPixel: Float = 1
    let pastInt32 = Float(Int32.max) * 2

    for count: Float in [pastInt32, .infinity] {
      let settled = try #require(
        stopPosition(from: released, count: count, notchMaximum: Self.range, maximum: Self.range))
      #expect(abs(settled - released) < withinAPixel, "count \(count)")
    }
  }

  /// `getStopPosition` clamps to the maximum first, so a minimum above the maximum (a maximum not
  /// laid out yet) wins.
  @Test func aMinimumAboveTheMaximumWins() {
    let minimum = Self.spacing
    let unsetMaximum: Float = 0

    let settled = NativeSwiftEvenNotches.stopPosition(
      from: 0, slope: 0, minimum: minimum, maximum: unsetMaximum, count: Self.notchCount,
      notchMaximum: Self.range)

    #expect(settled == minimum)
  }

  /// A range with no length has one stop, its minimum.
  @Test func aRangeWithNoLengthSettlesOnItsMinimum() {
    #expect(stopPosition(from: 0, count: Self.notchCount, notchMaximum: 0, maximum: 0) == 0)
  }

  /// `apply` clamps each eased value to the range. AndroidX's `overshootPastTheMaximum` release
  /// still moves on before it turns back to its notch; with the maximum just past the release, the
  /// clamp holds the curve there.
  @Test func theSettleIsHeldInsideTheRange() throws {
    let overshoot = try #require(
      try easingReference().cases.first { $0.name == "overshootPastTheMaximum" })
    let justPastTheRelease: Float = 5
    let maximum = overshoot.releasePosition + justPastTheRelease
    let settle = Self.settle(overshoot.easing, maximum: maximum)
    let pastTheMaximum = try #require(overshoot.samples.first { $0[1] > maximum })

    #expect(
      settle.position(at: TimeInterval(pastTheMaximum[0]), minimum: 0, maximum: maximum)
        == maximum)
  }

  /// A range word the session keeps is read each frame; one only a frame computes (an
  /// expression's output) holds the value it had at the release rather than clamping to zero.
  @Test func theRangeHoldsTheReleasesValueForAWordTheSessionDoesNotKeep() throws {
    let back = try #require(try easingReference().cases.first { $0.name == "releaseAtRestBack" })
    let (seconds, androidXPosition) = try #require(
      back.samples.first { $0[1] > 0 && $0[1] < back.releasePosition }
        .map { (TimeInterval($0[0]), $0[1]) })
    let range = NativeSwiftScrollSettle.PositionRange(
      unresolvedMinimum: Float(0).bitPattern, unresolvedMaximum: Float(0).bitPattern,
      minimumAtRelease: (androidXPosition + back.releasePosition) / 2,
      maximumAtRelease: back.releasePosition)
    let settle = NativeSwiftScrollSettle(easing: back.easing, touchUpTime: 0, range: range)

    let unknownToTheSession = settle.position(at: seconds) { _ in nil }
    let keptByTheSession = settle.position(at: seconds) { _ in androidXPosition }


    #expect(unknownToTheSession == range.minimumAtRelease)
    #expect(keptByTheSession == androidXPosition)
  }

  /// `apply` ends the settle on the first frame past its duration, not on the frame at it.
  @Test func theSettleEndsOnlyPastItsDuration() throws {
    let forward = try #require(
      try easingReference().cases.first { $0.name == "releaseAtRestForward" })
    let settle = Self.settle(forward.easing, maximum: forward.destination)
    // The next float past the duration: the session's clock is read in single precision.
    let justPast = TimeInterval(forward.duration.nextUp)

    #expect(!settle.isFinished(at: TimeInterval(forward.duration)))
    #expect(settle.isFinished(at: justPast))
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
    let withoutTheLastLimit = Array(Self.easingSpec(tag: 0, doubled).dropLast())

    #expect(NativeSwiftSettleLimits(easingSpec: Self.easingSpec(tag: 0, doubled)) == doubled)
    #expect(NativeSwiftSettleLimits(easingSpec: Self.easingSpec(tag: 1, doubled)) == defaults)
    #expect(NativeSwiftSettleLimits(easingSpec: withoutTheLastLimit) == defaults)
  }

  /// Limits that would ease backwards or to a NaN are not taken: the defaults stand.
  @Test func limitsThatAreNotFinitePositiveNumbersAreNotTaken() {
    let defaults = NativeSwiftSettleLimits.touchExpressionDefaults
    for maximumVelocity: Float in [0, -defaults.maximumVelocity, .nan, .infinity] {
      let limits = NativeSwiftSettleLimits(
        maximumTime: defaults.maximumTime, maximumAcceleration: defaults.maximumAcceleration,
        maximumVelocity: maximumVelocity)

      #expect(
        NativeSwiftSettleLimits(easingSpec: Self.easingSpec(tag: 0, limits)) == defaults,
        "maximum velocity \(maximumVelocity)")
    }
  }

  /// An easing spec as the wire carries it: a tag, then the three limits.
  private static func easingSpec(tag: Float, _ limits: NativeSwiftSettleLimits) -> [UInt32] {
    [tag, limits.maximumTime, limits.maximumAcceleration, limits.maximumVelocity].map(\.bitPattern)
  }

  /// A touch expression over `[0, range]` with `notchCount` notches, in `stopMode`.
  private static func touchExpression(stopMode: Int) -> NativeSwiftScrollTouchExpression {
    NativeSwiftScrollTouchExpression(
      positionID: 0, stopMode: stopMode, unresolvedExpression: [],
      unresolvedMinimum: Float(0).bitPattern, unresolvedMaximum: range.bitPattern,
      unresolvedStopSpec: [notchCount.bitPattern, range.bitPattern],
      limits: .touchExpressionDefaults)
  }

  /// A settle along `easing`, released at zero, inside `[0, maximum]`.
  private static func settle(_ easing: NativeSwiftVelocityEasing, maximum: Float)
    -> NativeSwiftScrollSettle
  {
    NativeSwiftScrollSettle(
      easing: easing, touchUpTime: 0,
      range: NativeSwiftScrollSettle.PositionRange(
        unresolvedMinimum: Float(0).bitPattern, unresolvedMaximum: maximum.bitPattern,
        minimumAtRelease: 0, maximumAtRelease: maximum))
  }
}
