import Foundation
import Testing

@testable @_spi(Conformance) @_spi(RemoteComposeController) import RcNativePlayerCore

/// Kotlin's `RcFloatExpressionRuntimeTest` tween and spring tests, ported to the one-pass session.
@Suite struct NativeSwiftAnimationResolutionTests {
  /// The named float the animation follows, its id, and the animated value's id.
  private static let sourceName = "source"
  private static let (sourceID, animatedID) = (58, 59)
  /// How close an animated value must come to Kotlin's.
  private static let tolerance: Float = 0.01

  /// An animated F59 over the named float 58, with `animation` as its animation words.
  private static func animatedDocument(source: Float, animation: [Int]) -> Data {
    ResolutionTestDocument.data { document in
      document.floatConstant(sourceID, source)
      document.namedVariable(
        id: sourceID, type: NativeSwiftNamedVariableType.float, name: sourceName)
      document.animatedFloat(animatedID, following: sourceID, animation: animation)
      document.root { $0.drawRect(widthFrom: animatedID) }
    }
  }

  /// The F59 a frame at `time` draws.
  private static func animated(_ session: NativeSwiftDocumentSession, at time: Double) throws
    -> Float?
  {
    try session.snapshot(timeSeconds: time).drawnWidths.first
  }

  /// `RcFloatExpressionRuntimeTest.aTweenRetargetsFromItsCurrentValue`: a 1 s tween to 100,
  /// retargeted to 0 halfway, heads down from 50.
  @Test func aTweenRetargetsFromItsCurrentValue() throws {
    let (duration, target): (Double, Float) = (1, 100)
    let tweenStart = 1.0
    let halfway = tweenStart + duration / 2
    let halfwayDown = halfway + duration / 2
    let linearTween = [
      Writer.literal(Float(duration)), Int(NativeSwiftFloatEasingType.cubicLinear.rawValue),
    ]
    let session = try NativeSwiftDocumentSession.open(
      data: Self.animatedDocument(source: 0, animation: linearTween))
    #expect(try Self.animated(session, at: 0) == 0)

    #expect(session.setFloat(target, for: Self.sourceName))
    _ = try Self.animated(session, at: tweenStart)
    let middle = try #require(try Self.animated(session, at: halfway))
    #expect(abs(middle - target / 2) <= Self.tolerance, "\(middle)")
    #expect(session.setFloat(0, for: Self.sourceName))
    let retargeted = try #require(try Self.animated(session, at: halfway))
    let quarter = try #require(try Self.animated(session, at: halfwayDown))
    withKnownIssue("a tween retargeted mid-flight starts again from its previous target") {
      #expect(abs(retargeted - middle) <= Self.tolerance, "\(retargeted)")
    }
    withKnownIssue("a tween retargeted mid-flight starts again from its previous target") {
      #expect(abs(quarter - target / 4) <= Self.tolerance, "\(quarter)")
    }
    #expect(try Self.animated(session, at: halfway + duration) == 0)
  }

  /// `remote-m3`'s selection-control spring, from `RcFloatExpressionRuntimeTest`: stiffness 1400,
  /// critical damping, stop threshold 0.001.
  private static let spring: [Int] = {
    let (stiffness, criticalDamping, stopThreshold): (Float, Float, Float) = (
      1400, 74.833_15, 0.001
    )
    return [
      Writer.literal(NativeSwiftFloatAnimationMetadata.springMarker), Writer.literal(stiffness),
      Writer.literal(criticalDamping), Writer.literal(stopThreshold),
      NativeSwiftSpringBoundaryMode.none.rawValue,
    ]
  }()

  /// `RcFloatExpressionRuntimeTest.aSpringStartsSettledAtItsFirstTarget`.
  @Test func aSpringStartsSettledAtItsFirstTarget() throws {
    let muchLater = 5.0
    let session = try NativeSwiftDocumentSession.open(
      data: Self.animatedDocument(source: 1, animation: Self.spring))

    let first = try Self.animated(session, at: 0)
    let snapshot = try session.snapshot(timeSeconds: 0)
    let later = try Self.animated(session, at: muchLater)
    withKnownIssue("a spring starts at 0 rather than at its first target") {
      #expect(first == 1, "Kotlin 1; Swift \(first as Any)")
    }
    withKnownIssue("a spring that starts away from its target asks for frames") {
      #expect(!snapshot.needsContinuousFrames)
    }
    withKnownIssue("a spring integrates a long frame gap in one unstable step") {
      #expect(later == 1, "\(later as Any)")
    }
  }

  /// `RcFloatExpressionRuntimeTest.aSpringConvergesAtCoarseFrameIntervals`: from 0 to 1 over
  /// twenty 100 ms frames the spring stays within [-0.01, 1.01] and ends settled at 1.
  @Test func aSpringConvergesAtCoarseFrameIntervals() throws {
    let (frames, framesPerSecond) = (20, 10.0)
    let overshootAllowed = Self.tolerance
    let session = try NativeSwiftDocumentSession.open(
      data: Self.animatedDocument(source: 0, animation: Self.spring))
    _ = try Self.animated(session, at: 0)
    #expect(session.setFloat(1, for: Self.sourceName))

    let samples = try (1...frames).map { frame in
      try Self.animated(session, at: Double(frame) / framesPerSecond) ?? .nan
    }
    let settled = try session.snapshot(timeSeconds: Double(frames) / framesPerSecond)
    withKnownIssue("a spring integrates a long frame gap in one unstable step") {
      #expect(
        samples.allSatisfy { (-overshootAllowed...1 + overshootAllowed).contains($0) },
        "\(samples)")
    }
    withKnownIssue("a spring integrates a long frame gap in one unstable step") {
      #expect(samples.last == 1, "\(samples.last as Any)")
    }
    withKnownIssue("a spring integrates a long frame gap in one unstable step") {
      #expect(!settled.needsContinuousFrames)
    }
  }

  /// `RcFloatExpressionRuntimeTest.aRetargetAfterIdleSpringsFromNowRatherThanJumping`.
  @Test func aRetargetAfterIdleSpringsFromNow() throws {
    let (idleGap, frameInterval) = (10.0, 0.016)
    let session = try NativeSwiftDocumentSession.open(
      data: Self.animatedDocument(source: 1, animation: Self.spring))
    _ = try Self.animated(session, at: 0)
    #expect(session.setFloat(0, for: Self.sourceName))

    let retargeted = try session.snapshot(timeSeconds: idleGap)
    let first = try #require(retargeted.drawnWidths.first)
    let next = try #require(try Self.animated(session, at: idleGap + frameInterval))
    withKnownIssue("a spring integrates a long frame gap in one unstable step") {
      #expect(abs(first - 1) < Self.tolerance, "the idle gap was integrated as one step: \(first)")
    }
    withKnownIssue("a spring integrates a long frame gap in one unstable step") {
      #expect(retargeted.needsContinuousFrames, "a retargeted spring asks for frames")
    }
    withKnownIssue("a spring integrates a long frame gap in one unstable step") {
      #expect(next < first && next > 0, "\(next)")
    }
  }
}

extension Writer {
  /// An animated float expression at `valueID` reading `[sourceID]`: the animation words' count
  /// goes in the high half, the one value word in the low (`FloatExpression.java:358-359`).
  fileprivate func animatedFloat(_ valueID: Int, following sourceID: Int, animation: [Int]) {
    let valueWords = 1
    u8(NativeSwiftWireOpcode.animatedFloat).int(valueID).int((animation.count << 16) | valueWords)
      .int(Writer.nanReference(sourceID))
    for animationWord in animation { int(animationWord) }
  }
}
