import Foundation
import Testing

@testable @_spi(Conformance) @_spi(RemoteComposeController) import RcNativePlayerCore

/// A motion that a refused write interrupts goes on as if nobody had written, at every frame of it.
@Suite struct FloatWriteUndoMotionTests {
  enum Motion: CaseIterable, Sendable {
    case tween, spring, springAboveALowerBoundary, springBelowAnUpperBoundary
    case springBetweenBoundaries

    /// Bounces: its damping is two fifths of critical.
    fileprivate func write(in document: Writer) {
      let (stiffness, damping): (Float, Float) = (400, 16)
      func spring(_ boundary: NativeSwiftSpringBoundaryMode) {
        document.spring(
          FloatWriteUndoMotionTests.shownID, to: FloatWriteUndoMotionTests.targetID,
          stiffness: stiffness, damping: damping, boundary: boundary)
      }
      switch self {
      case .tween:
        document.tween(FloatWriteUndoMotionTests.shownID, to: FloatWriteUndoMotionTests.targetID)
      case .spring: spring(.none)
      case .springAboveALowerBoundary: spring(.lower)
      case .springBelowAnUpperBoundary: spring(.upper)
      case .springBetweenBoundaries: spring(.lowerAndUpper)
      }
    }
  }

  /// What the host refuses.
  enum RefusedTarget: CaseIterable, Sendable {
    case same, other, start

    fileprivate func number(from start: Float, to target: Float) -> Float {
      switch self {
      case .same: target
      case .other: (start + target) / 4
      case .start: start
      }
    }
  }

  private struct Frame: Equatable {
    let shownWidths: [Float]
    let needsContinuousFrames: Bool
    let held: FloatWriteUndoView?
  }

  private static let targetID = 50
  private static let shownID = 51
  private static let targetName = "target"
  private static let frameSeconds = 0.008
  /// Beyond the end of every motion here.
  private static let mostFrames = 1000
  private static let framesAtRest = 5
  /// Both directions, as a boundary holds a spring on one side of its target.
  private static let ways: [(start: Float, target: Float)] = [(0, 100), (100, 0)]

  private static func session(
    _ motion: Motion, from start: Float, to target: Float
  ) throws -> NativeSwiftDocumentSession {
    let session = try ResolutionTestDocument.session { document in
      document.floatConstant(targetID, start)
      document.namedVariable(
        id: targetID, type: NativeSwiftNamedVariableType.float, name: targetName)
      motion.write(in: document)
      document.root { $0.drawRect(widthFrom: shownID) }
    }
    _ = try session.snapshot(timeSeconds: 0)
    try #require(session.setNamedValue(.float(target), for: targetName))
    return session
  }

  private static func frame(
    _ index: Int, of session: NativeSwiftDocumentSession, readsState: Bool = true
  ) throws -> Frame {
    let snapshot = try session.snapshot(timeSeconds: Double(index) * frameSeconds)
    return Frame(
      shownWidths: snapshot.drawnWidths, needsContinuousFrames: snapshot.needsContinuousFrames,
      held: readsState ? FloatWriteUndoView(of: session) : nil)
  }

  /// The frames of a motion nobody disturbs, to a few after its rest.
  private static func undisturbedFrames(
    _ motion: Motion, from start: Float, to target: Float
  ) throws -> [Frame] {
    let twin = try session(motion, from: start, to: target)
    var frames: [Frame] = []
    while frames.last?.needsContinuousFrames ?? true {
      try #require(frames.count < mostFrames, "the motion does not rest")
      frames.append(try frame(frames.count, of: twin))
    }
    try #require(Set(frames.flatMap(\.shownWidths)).count > framesAtRest, "nothing moved")
    for _ in 0..<framesAtRest { frames.append(try frame(frames.count, of: twin)) }
    return frames
  }

  /// Refuses `number` after the frame `index`, resolved `share` of a frame later.
  private static func refuse(
    _ number: Float, in session: NativeSwiftDocumentSession, afterFrame index: Int, share: Double
  ) throws {
    try #require(session.setNamedValue(.float(number), for: targetName, undoably: true))
    _ = try session.snapshot(
      timeSeconds: (Double(index) + share) * frameSeconds, wallClock: nil, isFrame: false)
    _ = session.undoNamedFloatWrite()
  }

  @Test(arguments: Motion.allCases, RefusedTarget.allCases)
  func aWriteRefusedAfterEveryFrameLeavesTheMotionAlone(
    motion: Motion, refused: RefusedTarget
  ) throws {
    for (start, target) in Self.ways {
      let expected = try Self.undisturbedFrames(motion, from: start, to: target)
      for share in [0, 0.5] {
        let disturbed = try Self.session(motion, from: start, to: target)
        for index in expected.indices {
          let shown = try Self.frame(index, of: disturbed)
          try #require(shown == expected[index], "frame \(index), \(start) to \(target), \(share)")

          try Self.refuse(
            refused.number(from: start, to: target), in: disturbed, afterFrame: index, share: share)
          try #require(
            FloatWriteUndoView(of: disturbed) == expected[index].held,
            "after the undo at frame \(index), \(start) to \(target), \(share)")
          // An input is shown at the instant of the last frame.
          let shownAgain = try Self.frame(index, of: disturbed)
          try #require(
            shownAgain == expected[index],
            "the same instant after frame \(index), \(start) to \(target), \(share)")
        }
      }
    }
  }

  /// One refusal alone, so that no later one hides what it left behind.
  @Test(arguments: Motion.allCases, RefusedTarget.allCases)
  func aWriteRefusedAfterOneFrameLeavesTheRestOfTheMotionAlone(
    motion: Motion, refused: RefusedTarget
  ) throws {
    let (start, target) = Self.ways[0]
    let expected = try Self.undisturbedFrames(motion, from: start, to: target)
    for refusedFrame in expected.indices {
      let disturbed = try Self.session(motion, from: start, to: target)
      for index in expected.indices {
        // The state is compared after each undo above; to read it in every frame here is slow.
        let shown = try Self.frame(index, of: disturbed, readsState: false)
        try #require(
          shown.shownWidths == expected[index].shownWidths
            && shown.needsContinuousFrames == expected[index].needsContinuousFrames,
          "refused after \(refusedFrame), frame \(index)")
        if index == refusedFrame {
          try Self.refuse(
            refused.number(from: start, to: target), in: disturbed, afterFrame: index, share: 0.5)
        }
      }
    }
  }
}
