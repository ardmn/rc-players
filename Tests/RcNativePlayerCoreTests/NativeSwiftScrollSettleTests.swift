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
      let value: Float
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

      var easing: NativeSwiftVelocityEasing {
        if let maximumTime, let maximumAcceleration, let maximumVelocity {
          NativeSwiftVelocityEasing(
            from: value, to: destination, velocity: slope, maximumTime: maximumTime,
            maximumAcceleration: maximumAcceleration, maximumVelocity: maximumVelocity)
        } else {
          NativeSwiftVelocityEasing(
            from: value, to: destination, velocity: slope, limits: .androidXDefault)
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
  private func destination(
    from position: Float, slope: Float = 0, count: Float, notchMaximum: Float, maximum: Float
  ) -> Float? {
    NativeSwiftEvenNotches.destination(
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

  /// `getStopPosition`: four notches over 0...160 are 40 apart; a release at rest rounds to the
  /// nearest one, `(int)(0.5 + position / 40)` notches along.
  @Test func aReleaseAtRestSettlesOnTheNearestNotch() {
    #expect(destination(from: 50, count: 4, notchMaximum: 160, maximum: 160) == 40)
    #expect(destination(from: 70, count: 4, notchMaximum: 160, maximum: 160) == 80)
    #expect(destination(from: 15, count: 4, notchMaximum: 160, maximum: 160) == 0)
  }

  /// `getStopPosition` aims half the slope further and clamps the aim to the range first:
  /// 15 + 700 / 2 is past 160, 15 + 60 / 2 rounds to 40, and 150 - 300 / 2 is 0.
  @Test func aFlingAimsHalfItsSlopeFurther() {
    #expect(destination(from: 15, slope: 700, count: 4, notchMaximum: 160, maximum: 160) == 160)
    #expect(destination(from: 15, slope: 60, count: 4, notchMaximum: 160, maximum: 160) == 40)
    #expect(destination(from: 150, slope: -300, count: 4, notchMaximum: 160, maximum: 160) == 0)
  }

  /// The notches span the content while the travel stops at the maximum offset: four 480-pixel
  /// pages are 1920 long, a 480 viewport travels 1440, and no notch lies past that.
  @Test func notchesOverTheContentStopAtTheMaximumOffset() {
    let content: Float = 1920
    let travel: Float = 1440

    #expect(destination(from: 1300, count: 4, notchMaximum: content, maximum: travel) == travel)
    #expect(
      destination(from: 1300, slope: 4000, count: 4, notchMaximum: content, maximum: travel)
        == travel)
  }

  /// AndroidX's `(int)` count of 0 divides by zero and loads a NaN; this player does not settle.
  @Test func aCountThatTruncatesToZeroDoesNotSettle() {
    for count: Float in [0, 0.5, -0.5, .nan] {
      #expect(destination(from: 50, count: count, notchMaximum: 160, maximum: 160) == nil)
    }
  }

  /// A negative step follows AndroidX's arithmetic: `160 / -2 = -80`, and
  /// `0 + -80 · (int)(0.5 + 150 / -80)` is `-80 · -1 = 80`.
  @Test func aNegativeStepRoundsAsAndroidXDoes() {
    #expect(destination(from: 150, count: -2, notchMaximum: 160, maximum: 160) == 80)
  }

  /// A count past 32 bits saturates as Java's `(int)` cast does, rather than trapping, which
  /// leaves notches so fine the release settles where it is.
  @Test func anEnormousCountSettlesWhereTheReleaseIs() throws {
    let released: Float = 50
    let oneNotch: Float = 1

    for count: Float in [1e30, .infinity] {
      let settled = try #require(
        destination(from: released, count: count, notchMaximum: 160, maximum: 160))
      #expect(abs(settled - released) < oneNotch, "count \(count)")
    }
  }

  /// A range with no length has one stop, its minimum.
  @Test func aRangeWithNoLengthSettlesOnItsMinimum() {
    #expect(destination(from: 0, count: 4, notchMaximum: 0, maximum: 0) == 0)
  }

  /// `apply` clamps each eased value to the range. Released at 1095 still moving on at 100 per
  /// second, a scroll with an 1100 maximum settles back on the 960 notch, and AndroidX's curve
  /// first carries it past 1100, which the clamp holds at 1100.
  @Test func theSettleIsHeldInsideTheRange() throws {
    let overshoot = try #require(
      try easingReference().cases.first { $0.name == "overshootPastTheMaximum" })
    let maximum: Float = 1100
    let settle = NativeSwiftScrollSettle(
      easing: overshoot.easing, releasedAt: 0, minimumWord: 0, maximumWord: maximum.bitPattern)
    let pastTheMaximum = try #require(overshoot.samples.first { $0[1] > maximum })

    #expect(
      settle.position(at: TimeInterval(pastTheMaximum[0]), minimum: 0, maximum: maximum)
        == maximum)
  }

  /// `apply` ends the settle on the first frame past its duration, not on the frame at it.
  @Test func theSettleEndsOnlyPastItsDuration() throws {
    let forward = try #require(
      try easingReference().cases.first { $0.name == "releaseAtRestForward" })
    let settle = NativeSwiftScrollSettle(
      easing: forward.easing, releasedAt: 0, minimumWord: 0, maximumWord: 0)
    // The next float past the duration: the session's clock is read in single precision.
    let justPast = TimeInterval(forward.duration.nextUp)

    #expect(!settle.isFinished(at: TimeInterval(forward.duration)))
    #expect(settle.isFinished(at: justPast))
  }

  /// `TouchExpression`'s constructor reads the easing spec's limits only behind a zero tag and
  /// with at least four values.
  @Test func theEasingSpecSetsTheLimitsOnlyBehindAZeroTag() {
    let limits: [Float] = [2, 9, 11]
    let zeroTag: Float = 0
    let otherTag: Float = 1
    func spec(_ values: [Float]) -> [UInt32] { values.map(\.bitPattern) }

    #expect(
      NativeSwiftSettleLimits(easingSpec: spec([zeroTag] + limits))
        == NativeSwiftSettleLimits(maximumTime: 2, maximumAcceleration: 9, maximumVelocity: 11))
    #expect(NativeSwiftSettleLimits(easingSpec: spec([otherTag] + limits)) == .androidXDefault)
    #expect(NativeSwiftSettleLimits(easingSpec: spec([zeroTag, 2])) == .androidXDefault)
  }
}
