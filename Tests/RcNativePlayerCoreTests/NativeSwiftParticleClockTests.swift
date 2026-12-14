import Foundation
import Testing

@testable @_spi(Conformance) import RcNativePlayerCore

/// The particle stepping rule: the systems step once per new frame, and once per instant for a
/// probe or a particle query, whose step a frame at that instant takes as its own.
@Suite struct NativeSwiftParticleClockTests {
  typealias Clock = NativeSwiftDocumentSession.ParticleClock

  static let instant: TimeInterval = 1
  static let laterInstant: TimeInterval = 2

  /// Whether the systems step for each advance of `advances` in turn, from a new clock.
  static func steps(_ advances: [(timeSeconds: TimeInterval, byAFrame: Bool)]) -> [Bool] {
    var clock = Clock()
    return advances.map { clock.recordStep(to: $0.timeSeconds, byAFrame: $0.byAFrame) }
  }

  @Test func eachFrameStepsTheSystemsEvenAtTheSameInstant() {
    let frames = [(Self.instant, true), (Self.instant, true), (Self.laterInstant, true)]

    #expect(Self.steps(frames) == [true, true, true])
  }

  @Test func probesStepTheSystemsOncePerInstant() {
    let probes = [(Self.instant, false), (Self.instant, false), (Self.laterInstant, false)]

    #expect(Self.steps(probes) == [true, false, true])
  }

  @Test func aFrameTakesAProbesStepAtItsInstantAsItsOwn() {
    let probeThenFrames = [(Self.instant, false), (Self.instant, true), (Self.instant, true)]

    #expect(Self.steps(probeThenFrames) == [true, false, true])
  }

  @Test func aProbeAtAFramesInstantDoesNotStepTheSystems() {
    let frameThenProbe = [(Self.instant, true), (Self.instant, false)]

    #expect(Self.steps(frameThenProbe) == [true, false])
  }

  // MARK: A frame's own step

  typealias Boundary = NativeSwiftFrameBoundaryTests

  /// A moving particle and a root running `counter := counter + step`.
  static let particleAndCounterDocument = ResolutionTestDocument.data { document in
    FrameBoundaryMatrix.declareMovingParticle(document)
    document.floatConstant(Boundary.counterID, Boundary.counterStart)
    document.floatExpression(
      Boundary.counterPlusStepID,
      [.variable(Boundary.counterID), .literal(Boundary.counterStep), .add])
    document.root { root in
      root.runAction { $0.setFloat(Boundary.counterID, toExpression: Boundary.counterPlusStepID) }
    }
  }

  /// A frame's own particle step is part of that frame, no change (AndroidX `ParticlesLoop`
  /// eea249910d72 :400-449 steps once per paint): a second request at its instant is the same
  /// frame, the particle stays and the action does not run again.
  @Test func aRequestAtAParticleFramesInstantIsTheSameFrame() throws {
    let session = try NativeSwiftDocumentSession.open(data: Self.particleAndCounterDocument)
    _ = try session.snapshot(timeSeconds: Self.instant)
    let particleAfterTheFrame = session.currentValues().floats[Boundary.particlePositionID]

    _ = try session.snapshot(timeSeconds: Self.instant)

    #expect(session.currentValues().floats[Boundary.particlePositionID] == particleAfterTheFrame)
    #expect(
      session.currentValues().floats[Boundary.counterID]
        == Boundary.counterStart + Boundary.counterStep)
  }
}
