import Foundation
import Testing

@testable import RcNativePlayerCore

/// What the tests of springs share: how a spring is described and how its frames are compared.
extension NativeSwiftAnimationResolutionTests {
  /// A spring's description, and a runtime evaluated with it.
  struct SpringDescription {
    var stiffness: Float = 1400
    var damping: Float = 74.833_145
    var stopThreshold: Float = 0.001
    var boundaryMode = NativeSwiftSpringBoundaryMode.none

    /// Damping for `ratio` of critical at mass 1.
    static func damping(stiffness: Float, ratio: Float) -> Float {
      ratio * 2 * stiffness.squareRoot()
    }

    /// A runtime at rest at `start` at 0 s and, given `target`, retargeted there at 0 s.
    func runtime(startingAt start: Float, target: Float? = nil) throws
      -> NativeSwiftFloatAnimationRuntime
    {
      let runtime = try self.runtime()
      _ = runtime.evaluate(target: start, at: 0)
      if let target { _ = runtime.evaluate(target: target, at: 0) }
      return runtime
    }

    /// A runtime that has read no target yet.
    func runtime() throws -> NativeSwiftFloatAnimationRuntime {
      let words = [
        NativeSwiftFloatAnimationMetadata.springMarker, stiffness, damping, stopThreshold,
      ].map(\.bitPattern)
      return try NativeSwiftFloatAnimationRuntime(
        animationWords: words + [UInt32(boundaryMode.rawValue)], offset: 0)
    }
  }

  /// One evaluation: the target a frame at `seconds` reads, and the value there.
  struct SpringFrame {
    let seconds: Float
    let target: Float
    let expected: Float

    init(_ seconds: Float, target: Float, _ expected: Float) {
      (self.seconds, self.target, self.expected) = (seconds, target, expected)
    }
  }

  /// The expected values have six decimals.
  static let printedTolerance: Float = 0.000_01

  static func expect(
    _ runtime: NativeSwiftFloatAnimationRuntime, follows frames: [SpringFrame],
    tolerance: Float = printedTolerance, sourceLocation: SourceLocation = #_sourceLocation
  ) {
    for frame in frames {
      let position = runtime.evaluate(target: frame.target, at: frame.seconds)
      #expect(
        abs(position - frame.expected) <= tolerance,
        "at \(frame.seconds) s: \(position), expected \(frame.expected)",
        sourceLocation: sourceLocation)
    }
  }

  /// Frames at one interval towards one target, which the first of them reads.
  struct SpringLeg: Sendable {
    let target: Float
    let frameSeconds: Float
    /// The values in the frames after which the spring needs another one.
    let moving: [Float]
    /// The frames after those: the spring is on the target. Only the one that brings it there needs
    /// another frame, which uses up what is left of the velocity.
    let restingFrames: Int

    init(
      target: Float, every frameSeconds: Float, moving: [Float] = [], restingFrames: Int = 0
    ) {
      (self.target, self.frameSeconds) = (target, frameSeconds)
      (self.moving, self.restingFrames) = (moving, restingFrames)
    }
  }

  struct RetargetedSpring: Sendable {
    let stiffness: Float
    let damping: Float
    let stopThreshold: Float
    let boundaryMode: NativeSwiftSpringBoundaryMode
    /// The first target, where the spring rests at 0 s.
    let start: Float
    let legs: [SpringLeg]
  }

  /// Expects the spring at `tolerance` from its frames' values, and at rest within its boundaries.
  static func expectFrames(
    of spring: RetargetedSpring, within tolerance: Float = printedTolerance,
    sourceLocation: SourceLocation = #_sourceLocation
  ) throws {
    let runtime = try SpringDescription(
      stiffness: spring.stiffness, damping: spring.damping, stopThreshold: spring.stopThreshold,
      boundaryMode: spring.boundaryMode
    ).runtime(startingAt: spring.start)
    var legStartSeconds: Float = 0
    var lastExpected = spring.start

    for leg in spring.legs {
      let lowest: Float = spring.boundaryMode.includesLower ? 0 : -.infinity
      let highest: Float = spring.boundaryMode.includesUpper ? 1 : .infinity
      let rest = min(max(leg.target, lowest), highest)
      let frames = leg.moving.count + leg.restingFrames
      for frame in 1...frames {
        let seconds = legStartSeconds + Float(frame) * leg.frameSeconds
        let isMoving = frame <= leg.moving.count
        let expected = isMoving ? leg.moving[frame - 1] : rest
        let isLanding = !isMoving && expected != lastExpected
        lastExpected = expected

        expect(
          runtime, follows: [SpringFrame(seconds, target: leg.target, expected)],
          tolerance: tolerance, sourceLocation: sourceLocation)
        #expect(
          runtime.isAnimating(at: seconds) == (isMoving || isLanding),
          "another frame after \(seconds) s, towards \(leg.target)",
          sourceLocation: sourceLocation)
      }
      legStartSeconds += Float(frames) * leg.frameSeconds
    }
  }

  /// How far the sub-steps may leave the exact solution.
  static let exactSolutionTolerance = 0.002

  /// Where a spring of mass 1 that goes from 0 to 1 is, by the solution of its equation.
  static func exactPosition(
    at seconds: Double, frequency: Double, dampingRatio: Double
  ) -> Double {
    if dampingRatio == 1 { return 1 - exp(-frequency * seconds) * (1 + frequency * seconds) }
    let root = abs(dampingRatio * dampingRatio - 1).squareRoot()
    if dampingRatio < 1 {
      let phase = frequency * root * seconds
      return 1 - exp(-dampingRatio * frequency * seconds)
        * (cos(phase) + dampingRatio / root * sin(phase))
    }
    // `dampingRatio - root` would lose a large damping's slow part.
    let (slow, fast) = (-frequency / (dampingRatio + root), -frequency * (dampingRatio + root))
    return 1 - (slow * exp(fast * seconds) - fast * exp(slow * seconds)) / (slow - fast)
  }
}
