import Foundation
import Testing

@testable import RcNativePlayerCore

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
}
