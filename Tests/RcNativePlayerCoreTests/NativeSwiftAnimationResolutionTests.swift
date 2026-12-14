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
      document.animatedFloat(animatedID, .variable(sourceID), animation: animation)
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

  /// Design rule (d): a frame whose animated target is not finite keeps the animated value as it
  /// was, so the next finite target tweens from that value: 100 to 50, halfway at 75.
  @Test func aTweenAfterATargetThatIsNotFiniteStartsFromTheValueBeforeIt() throws {
    let divisorName = "divisor"
    let numerator: Float = 100
    let duration: Double = 1
    let (zeroDivisor, halvingDivisor): (Float, Float) = (0, 2)
    let linearTween = [
      Writer.literal(Float(duration)), Int(NativeSwiftFloatEasingType.cubicLinear.rawValue),
    ]
    let session = try NativeSwiftDocumentSession.open(
      data: ResolutionTestDocument.data { document in
        document.floatConstant(Self.sourceID, 1)
        document.namedVariable(
          id: Self.sourceID, type: NativeSwiftNamedVariableType.float, name: divisorName)
        document.animatedFloat(
          Self.animatedID, [.literal(numerator), .variable(Self.sourceID), .divide],
          animation: linearTween)
        document.root { $0.drawRect(widthFrom: Self.animatedID) }
      })
    _ = try Self.animated(session, at: 0)
    #expect(session.setFloat(zeroDivisor, for: divisorName))
    _ = try Self.animated(session, at: duration)
    #expect(session.setFloat(halvingDivisor, for: divisorName))
    let retargetTime = 2 * duration

    _ = try Self.animated(session, at: retargetTime)
    let halfway = try #require(try Self.animated(session, at: retargetTime + duration / 2))

    let expected = (numerator + numerator / halvingDivisor) / 2
    #expect(abs(halfway - expected) <= Self.tolerance, "\(halfway)")
  }

  // MARK: Reads at an instant no frame was taken at

  /// The particle system fed by the animated F59; any id the document leaves free.
  private static let particleSystemID = 9
  /// The float each particle carries, which the root draws; any free id.
  private static let particleValueID = 70
  /// The float list of the animated F59 the conformance lane reads; any free id.
  private static let animatedListID = 14
  /// A 1 s linear tween to 100, started by a frame at 1 s: halfway at 1.5 s reads 50.
  private static let tweenDuration: Double = 1
  private static let tweenTarget: Float = 100
  private static let tweenStartSeconds: Double = 1
  private static let linearTween = [
    Writer.literal(Float(tweenDuration)), Int(NativeSwiftFloatEasingType.cubicLinear.rawValue),
  ]

  /// The animated F59 over the named float 58 at 0, read by a particle and by a float list.
  private static let animationFeedingReadsDocument = ResolutionTestDocument.data { document in
    document.floatConstant(sourceID, 0)
    document.namedVariable(
      id: sourceID, type: NativeSwiftNamedVariableType.float, name: sourceName)
    document.animatedFloat(animatedID, .variable(sourceID), animation: linearTween)
    document.floatList(animatedListID, [.variable(animatedID)])
    document.particles(
      particleSystemID, variableID: particleValueID, initially: [.variable(animatedID)])
    document.particleLoop(
      particleSystemID, restart: [.literal(0)], update: [.variable(animatedID)])
    document.root { $0.drawRect(widthFrom: particleValueID) }
  }

  /// A session whose last frame, at `tweenStartSeconds`, started the tween to `tweenTarget`.
  private static func sessionWithATweenStarted() throws -> NativeSwiftDocumentSession {
    let session = try NativeSwiftDocumentSession.open(data: animationFeedingReadsDocument)
    _ = try session.snapshot(timeSeconds: 0)
    #expect(session.setFloat(tweenTarget, for: sourceName))
    _ = try session.snapshot(timeSeconds: tweenStartSeconds)
    return session
  }

  /// A particle query at an instant no frame was taken at reads the tween at that instant.
  @Test func aParticleQueryAtANewInstantReadsTheAnimationAtThatInstant() throws {
    let session = try Self.sessionWithATweenStarted()

    let particles = try session.particleSnapshot(
      id: Self.particleSystemID, timeSeconds: Self.tweenStartSeconds + Self.tweenDuration / 2)

    #expect(particles?.particles == [[Self.tweenTarget / 2]])
  }

  /// A conformance read at an instant no frame was taken at eases the tween to that instant.
  @Test func aConformanceReadAtANewInstantEasesTheAnimationToThatInstant() throws {
    let session = try Self.sessionWithATweenStarted()

    let list = try session.probeFloatList(
      id: Self.animatedListID, dynamic: false,
      timeSeconds: Self.tweenStartSeconds + Self.tweenDuration / 2)

    #expect(list == [Self.tweenTarget / 2])
  }

  /// `remote-m3`'s selection-control spring, from `RcFloatExpressionRuntimeTest`: stiffness 1400,
  /// critical damping, stop threshold 0.001.
  static let spring: [Int] = {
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
      #expect(samples.last == 1 && !settled.needsContinuousFrames, "\(samples.last as Any)")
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

  /// `RcFloatExpressionRuntimeTest.aSpringNaNAtStartupSettlesOnTheFirstFiniteTarget`.
  @Test func aSpringNaNAtStartupSettlesOnTheFirstFiniteTarget() throws {
    let spring = try SpringFrames(target: .nan, firstFrameSeconds: CL4474215.frameSeconds)
    for _ in 1..<CL4474215.startupNaNFrames { spring.nextFrame() }

    #expect(spring.animatedValue.isNaN, "\(spring.animatedValue)")
    #expect(!spring.requestsFrames, "a spring towards NaN asks for frames")
    spring.target = CL4474215.halfDone
    spring.expectSettlesQuietly(at: CL4474215.halfDone)
  }

  /// `RcFloatExpressionRuntimeTest.aSpring{NaN,Infinite,NegativeInfinite}MidMotion…`.
  @Test(arguments: [Float.nan, .infinity, -.infinity])
  func aSpringNonFiniteMidMotionSettlesOnTheNextFiniteTarget(nonFinite: Float) throws {
    let spring = try SpringFrames(target: 0, firstFrameSeconds: CL4474215.frameSeconds)
    spring.target = 1
    for _ in 0..<CL4474215.framesToMidMotion { spring.nextFrame() }
    let margin = CL4474215.midMotionMargin
    #expect((margin...1 - margin).contains(spring.animatedValue), "\(spring.animatedValue)")

    spring.target = nonFinite
    spring.nextFrame()

    #expect(spring.animatedValue.isNaN, "\(spring.animatedValue)")
    #expect(!spring.requestsFrames, "a spring towards \(nonFinite) asks for frames")
    spring.target = 1
    spring.expectSettlesQuietly(at: 1)
  }

  /// `RcFloatExpressionRuntimeTest.aSettledSpring{NaN,Infinite}ForTwoFrames…`; the spring is
  /// settled by a second of frames first, since this runtime starts a spring at 0.
  @Test(arguments: [Float.nan, .infinity])
  func aSettledSpringNonFiniteForTwoFramesSettlesOnTheNextFiniteTarget(nonFinite: Float) throws {
    let spring = try SpringFrames(target: 1, firstFrameSeconds: CL4474215.frameSeconds)
    spring.expectSettlesQuietly(at: 1)

    spring.target = nonFinite
    for _ in 0..<2 { spring.nextFrame() }

    #expect(spring.animatedValue.isNaN, "\(spring.animatedValue)")
    #expect(!spring.requestsFrames, "a spring towards \(nonFinite) asks for frames")
    spring.target = CL4474215.halfDone
    spring.expectSettlesQuietly(at: CL4474215.halfDone)
  }

  /// Kotlin's test of the same name, with the target written within the frame, since this runtime
  /// steps a settled spring on retarget.
  @Test func aSettledSpringTowardsNaNKeepsItsValueOnTheFirstFrameAndAsksForNoFrame() throws {
    let spring = try SpringFrames(target: 1, firstFrameSeconds: CL4474215.frameSeconds)
    spring.expectSettlesQuietly(at: 1)

    spring.target = .nan
    spring.sameFrame()

    #expect(spring.animatedValue == 1)
    #expect(!spring.requestsFrames, "a spring towards NaN asks for frames")
  }

  /// `RcFloatExpressionRuntimeTest.aSpringInfiniteAtStartupSettlesOnTheFirstFiniteTarget`.
  @Test func aSpringInfiniteAtStartupSettlesOnTheFirstFiniteTarget() throws {
    let spring = try SpringFrames(target: .infinity, firstFrameSeconds: 0)

    withKnownIssue("a spring starts at 0 rather than at its first target") {
      #expect(spring.animatedValue == .infinity, "\(spring.animatedValue)")
    }
    spring.target = CL4474215.halfDone
    spring.expectSettlesQuietly(at: CL4474215.halfDone)
  }

  /// `RcFloatExpressionRuntimeTest.aSettledSpringInfiniteForOneFrameSpringsToTheNextFiniteTarget`.
  @Test func aSettledSpringInfiniteForOneFrameSpringsToTheNextFiniteTarget() throws {
    let spring = try SpringFrames(target: 1, firstFrameSeconds: CL4474215.frameSeconds)
    spring.expectSettlesQuietly(at: 1)
    spring.target = .infinity
    spring.nextFrame()
    withKnownIssue("a spring steps a settled spring on retarget") {
      #expect(spring.animatedValue == 1, "\(spring.animatedValue)")
    }

    spring.target = CL4474215.halfDone
    spring.nextFrame()

    let midMotion = CL4474215.halfDone + CL4474215.midMotionMargin..<1
    withKnownIssue("a spring steps a settled spring on retarget") {
      #expect(midMotion.contains(spring.animatedValue), "snapped to \(spring.animatedValue)")
    }
    spring.expectSettlesQuietly(at: CL4474215.halfDone)
  }

  /// The constants of the `floatExpressionSpring_*` tests in AndroidX CL 4474215 (b/591464230),
  /// `remote-core/src/test/.../SpringStopEngineTest.java`; a target here is their `done / total`.
  private enum CL4474215 {
    /// One frame at about 60 fps.
    static let frameSeconds: Float = 0.016
    /// Frames in about one second at `frameSeconds`.
    static let framesPerSecond = 60
    /// How far a value must be from both ends of a move to count as mid-motion, not snapped.
    static let midMotionMargin: Float = 0.05
    /// How close a value must be to its target after a second of frames.
    static let settledTolerance: Float = 0.001
    /// How close a value must stay to its target while no frames are requested.
    static let quietTolerance: Float = 0.0001
    /// `done 1 / total 2`.
    static let halfDone: Float = 0.5
    /// Frames towards 1 before a move counts as mid-motion.
    static let framesToMidMotion = 5
    /// Frames of `0 / 0` at startup.
    static let startupNaNFrames = 3
  }

  /// The `spring` runtime over one host value, evaluated at `frameSeconds` steps from its first.
  private final class SpringFrames {
    var target: Float
    private(set) var seconds: Float
    private(set) var animatedValue: Float = .nan
    private var runtime: NativeSwiftFloatAnimationRuntime

    init(target: Float, firstFrameSeconds: Float) throws {
      self.target = target
      seconds = firstFrameSeconds
      runtime = try NativeSwiftFloatAnimationRuntime(
        animationWords: NativeSwiftAnimationResolutionTests.spring.map {
          UInt32(truncatingIfNeeded: $0)
        },
        offset: 0)
      sameFrame()
    }

    /// Whether the player must draw another frame: what `needsContinuousFrames` reads.
    var requestsFrames: Bool { runtime.isAnimating(at: seconds) }

    func nextFrame() {
      seconds += CL4474215.frameSeconds
      sameFrame()
    }

    /// Evaluates again at the current frame's time, as a host write within a frame does.
    func sameFrame() {
      animatedValue = runtime.evaluate(target: target, at: seconds)
    }

    /// CL 4474215's `assertSettlesQuietly`: after a second of frames the value is within
    /// `settledTolerance` of `expected`; through a further second it asks for no frame and stays
    /// within `quietTolerance`.
    func expectSettlesQuietly(
      at expected: Float, sourceLocation: SourceLocation = #_sourceLocation
    ) {
      for _ in 0..<CL4474215.framesPerSecond { nextFrame() }
      #expect(
        abs(animatedValue - expected) <= CL4474215.settledTolerance, "\(animatedValue)",
        sourceLocation: sourceLocation)
      for _ in 0..<CL4474215.framesPerSecond {
        nextFrame()
        #expect(
          !requestsFrames, "asked for a frame at t=\(seconds)", sourceLocation: sourceLocation)
        #expect(
          abs(animatedValue - expected) <= CL4474215.quietTolerance, "\(animatedValue)",
          sourceLocation: sourceLocation)
      }
    }
  }
}
