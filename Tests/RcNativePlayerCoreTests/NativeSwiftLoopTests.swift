import Foundation
import Testing

@testable @_spi(Conformance) @_spi(RemoteComposeController) import RcNativePlayerCore

/// AndroidX's loop and op-count tests on the Swift core; each test names its source.
/// Kotlin twins: `RcPlayerStateLoopTest` and `RcLoopRenderTest`.
@Suite(.timeLimit(.minutes(1))) struct NativeSwiftLoopTests {
  private typealias Documents = HostValueEdgeDocuments
  private typealias Kind = NativeSwiftDrawKind

  /// `LoopOperationTest`'s body: `drawCircle(10, 20, 30)` and `drawLine(0, 0, 100, 100)`.
  private static let circle: [Float] = [10, 20, 30]
  private static let line: [Float] = [0, 0, 100, 100]

  /// Ported from https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-player-view/src/androidTest/java/androidx/compose/remote/player/view/LoopOperationTest.java (testLoop).
  @Test func aLoopFromZeroByOneUntilThreeDrawsItsBodyThreeTimes() throws {
    let draws = try Self.circleAndLineDraws(from: 0, step: 1, until: 3)

    #expect(draws == Array(repeating: Self.circleAndLine, count: 3).flatMap { $0 })
  }

  /// Ported from https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-player-view/src/androidTest/java/androidx/compose/remote/player/view/LoopOperationTest.java (testLoopFrom).
  @Test func aLoopFromOneByOneUntilThreeDrawsItsBodyTwice() throws {
    let draws = try Self.circleAndLineDraws(from: 1, step: 1, until: 3)

    #expect(draws == Array(repeating: Self.circleAndLine, count: 2).flatMap { $0 })
  }

  /// Ported from https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-player-view/src/androidTest/java/androidx/compose/remote/player/view/LoopOperationTest.java (testLoopStep).
  @Test func aLoopFromOneByTwoUntilThreeDrawsItsBodyOnce() throws {
    let draws = try Self.circleAndLineDraws(from: 1, step: 2, until: 3)

    #expect(draws == Self.circleAndLine)
  }

  /// Ported from https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-player-view/src/androidTest/java/androidx/compose/remote/player/view/LoopOperationTest.java (testLoopIndex), its radius only:
  /// this core refuses the centre's float expressions in a loop body.
  @Test func aLoopsIndexReachesTheCircleItsBodyDraws() throws {
    let indexID = Documents.Loop.indexID
    let writer = Self.document()
    writer.u8(NativeSwiftWireOpcode.dataFloat).int(indexID).float(0)
    // `LoopOperationTest.testLoopIndex`'s bounds: from 10 by 10 until 100.
    let from: Float = 10
    let step: Float = 10
    let until: Float = 100
    writer.loop(indexID: indexID, from: from, step: step, until: until) { body in
      let index = Writer.nanReference(indexID)
      body.u8(NativeSwiftWireOpcode.drawCircle).float(0).float(0).int(index)
    }

    let radii = try Self.draws(writer.data).map { $0.values[2] }

    // `LoopOperationTest.testLoopIndex` expects a circle of radius 10, 20, ... 90.
    #expect(radii == Array(stride(from: from, to: until, by: step)))
  }

  /// Ported from https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-player-compose/src/test/java/androidx/compose/remote/player/compose/embedded/RcPlayerOpCountTest.kt (multiFrameCanvasExecution_resetsOpCountPerFrame_andDoesNotAccumulateBeyondMaxOpCount).
  @Test func aLoopFittingTheBudgetDrawsWholeEveryFrame() throws {
    let frames = 10
    let framesPerSecond = 60.0
    let frameSeconds = 1 / framesPerSecond
    // A pass and its square: 2/5 of the budget, so ten frames would spend four budgets.
    let passes = HostValueSpec.loopOperationBudget / 5
    let document = Documents.Loop.squares(from: 0, until: Float(passes), step: 1)

    // Three sessions: one budget for all of them would run out in the third.
    for _ in 0..<3 {
      let session = try NativeSwiftDocumentSession.open(data: document)
      let drawsPerFrame = try (0..<frames).map { frame in
        try session.snapshot(timeSeconds: Double(frame) * frameSeconds).root.commands.count
      }

      // Each frame: every pass's square, then the square after the loop.
      #expect(drawsPerFrame == Array(repeating: passes + 1, count: frames))
    }
  }

  /// Ported in part from https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-player-compose/src/test/java/androidx/compose/remote/player/compose/embedded/RcPlayerOpCountTest.kt (singleFrameExceedingMaxOpCount_throwsTooManyOperationsExecuted_andResetsCountInFinally):
  /// AndroidX throws where the budget runs out; here the loop stops there.
  @Test func aLoopOverTheBudgetDrawsTheSamePassesEveryFrame() throws {
    let squaresPerPass = 2
    let budget = HostValueSpec.loopOperationBudget
    let document = Documents.Loop.squares(
      from: 0, until: Float(budget), step: 1, squaresPerPass: squaresPerPass)
    let session = try NativeSwiftDocumentSession.open(data: document)

    let firstFrame = try session.snapshot(timeSeconds: 0).root.commands.count
    let nextFrame = try session.snapshot(timeSeconds: 1).root.commands.count

    let passesInBudget = budget / (1 + squaresPerPass)
    #expect(firstFrame == passesInBudget * squaresPerPass + 1)
    #expect(nextFrame == firstFrame)
  }

  /// Ported from https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-player-compose/src/test/java/androidx/compose/remote/player/compose/embedded/RcPlayerLoopTest.kt (staticLoopDocument_noPerFrameStateWrites),
  /// its square only: this core refuses the text its body also draws.
  @Test func aStaticLoopDocumentAsksForNoFrames() throws {
    let document = Documents.Loop.squares(from: 0, until: 20, step: 1)

    let snapshot = try NativeSwiftDocumentSession.open(data: document).snapshot()

    #expect(!snapshot.needsContinuousFrames)
    #expect(!snapshot.root.commands.isEmpty)
  }

  /// Replaces https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-player-compose/src/test/java/androidx/compose/remote/player/compose/embedded/RcPlayerLoopTest.kt (countdownLoop_*): LoopOperation.paint's
  /// `i < until` (LoopOperation.java:125) runs no pass for any of them.
  @Test func aLoopSteppingDownFromAboveItsEndDrawsNothing() throws {
    // `1e9 - 1 == 1e9` in float: the countdown whose index never moves.
    let stuckStart: Float = 1e9
    // `RcPlayerLoopTest`'s countdown from 5 and its quarter step from 1.
    let countdownStart: Float = 5
    let quarterStep: Float = -0.25
    let countdowns: [(from: Float, step: Float, until: Float)] = [
      (countdownStart, -1, 0), (1, quarterStep, 0), (stuckStart, -1, 0),
    ]

    for (from, step, until) in countdowns {
      let topLevel = Documents.Loop.squares(from: from, until: until, step: step)
      let canvas = Self.canvasSquareLoop(from: from, step: step, until: until)

      // Only the square after the loop.
      #expect(try Self.draws(topLevel).count == 1, "document level, \(from) by \(step)")
      #expect(try Self.canvasDraws(canvas).isEmpty, "canvas stream, \(from) by \(step)")
    }
  }

  /// Ported from https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-player-compose/src/test/java/androidx/compose/remote/player/compose/embedded/RcPlayerLoopTest.kt (loop_withBoundsRunningAwayFromUntil_drawsNothing), its (5, 1, 0) case.
  @Test func aLoopCountingUpFromAboveItsEndDrawsNothing() throws {
    // Float ids clear of the system variables (0..35).
    let fromID = 50
    let stepID = fromID + 1
    let untilID = fromID + 2
    // `RcPlayerLoopTest`'s start above the end of 0.
    let aboveEnd: Float = 5
    let writer = Self.document()
    writer.u8(NativeSwiftWireOpcode.dataFloat).int(fromID).float(aboveEnd)
    writer.u8(NativeSwiftWireOpcode.dataFloat).int(stepID).float(1)
    writer.u8(NativeSwiftWireOpcode.dataFloat).int(untilID).float(0)
    writer.u8(NativeSwiftWireOpcode.loopStart).int(0)
      .int(Writer.nanReference(fromID)).int(Writer.nanReference(stepID))
      .int(Writer.nanReference(untilID))
    Documents.drawUnitSquare(writer)
    writer.u8(NativeSwiftWireOpcode.containerEnd)
    Documents.drawUnitSquare(writer)

    let draws = try Self.draws(writer.data)

    // Only the square after the loop.
    #expect(draws.count == 1)
  }

  // MARK: - Helpers

  /// One pass of `LoopOperationTest`'s body, as the core's draws.
  private static let circleAndLine: [Draw] = [
    Draw(kind: Kind.circle, values: circle), Draw(kind: Kind.line, values: line),
  ]

  /// A draw's kind and values, all a `LoopOperationTest` expectation names.
  private struct Draw: Equatable {
    let kind: Int
    let values: [Float]
  }

  private static func document() -> Writer {
    let writer = Writer()
    writer.header(width: Documents.documentSide, height: Documents.documentSide)
    return writer
  }

  /// The draws of a loop whose body is `LoopOperationTest`'s circle and line.
  private static func circleAndLineDraws(from: Float, step: Float, until: Float) throws -> [Draw] {
    let writer = document()
    writer.loop(from: from, step: step, until: until) { body in
      body.u8(NativeSwiftWireOpcode.drawCircle)
      for coordinate in circle { body.float(coordinate) }
      body.u8(NativeSwiftWireOpcode.drawLine)
      for coordinate in line { body.float(coordinate) }
    }
    return try draws(writer.data).map { Draw(kind: $0.kind, values: $0.values) }
  }

  /// A root canvas whose draw stream is a loop drawing a unit square a pass.
  private static func canvasSquareLoop(from: Float, step: Float, until: Float) -> Data {
    let writer = document()
    writer.u8(NativeSwiftWireOpcode.layoutRoot).int(1)
    writer.u8(NativeSwiftWireOpcode.layoutContent).int(2)
    let noAnimation = -1
    writer.u8(NativeSwiftWireOpcode.layoutCanvas).int(Documents.componentID).int(noAnimation)
    writer.u8(NativeSwiftWireOpcode.canvasOperations)
    writer.loop(from: from, step: step, until: until, body: Documents.drawUnitSquare)
    // Closes the canvas operations, the canvas, the content and the root.
    for _ in 0..<4 { writer.u8(NativeSwiftWireOpcode.containerEnd) }
    return writer.data
  }

  private static func draws(_ document: Data) throws -> [NativeSwiftDrawCommandSnapshot] {
    try NativeSwiftDocumentSession.open(data: document).snapshot().root.commands
  }

  private static func canvasDraws(_ document: Data) throws -> [NativeSwiftDrawCommandSnapshot] {
    let root = try NativeSwiftDocumentSession.open(data: document).snapshot().root
    return try #require(root.component(Documents.componentID)).commands
  }
}
