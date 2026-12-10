import Foundation
import Testing

@testable @_spi(Conformance) @_spi(LayoutAnimation) import RcNativePlayerCore

/// A `RUN_ACTION` steps once per frame, and an id written twice in a canvas settles by the last
/// write for a read before it and by the earlier write, inputs settled, for a read between them.
extension NativeSwiftSizeAnimationPaintOrderTests {

  // MARK: RUN_ACTION steps once per frame

  /// A counter `c`, and the expression `c + counterStep` a `RUN_ACTION` writes back to it.
  private static let runCounterID = 390
  private static let runCounterNextID = 391
  private static let runCounterStep: Float = 1
  private static let runCounterStart: Float = 0
  private static let secondsBetweenRunFrames: TimeInterval = 0.5

  /// A root with the measured box, then `RUN_ACTION c := c + 1`, then a canvas drawing `c`: AndroidX
  /// runs the action once a paint, before the canvas draws (RunActionOperation.java:80-98
  /// @eea249910d72).
  private static func runActionCounterSession() throws -> Spec.HostFrames {
    let session = try NativeSwiftDocumentSession.open(
      data: ResolutionTestDocument.data(side: ResolutionTestDocument.largeSide) { document in
        document.componentWidth(of: Spec.boxID, into: Spec.widthID)
        document.floatConstant(runCounterID, runCounterStart)
        document.floatExpression(
          runCounterNextID, [.variable(runCounterID), .literal(runCounterStep), .add])
        document.root { root in
          root.box(componentID: Spec.boxID)
          root.runAction { $0.setFloat(runCounterID, toExpression: runCounterNextID) }
          root.canvas(componentID: Spec.canvasID) { $0.drawRect(widthFrom: runCounterID) }
        }
      })
    return try Spec.HostFrames(session: session)
  }

  /// The counter after `frames` frames, each stepping it once.
  private static func counterAfter(frames: Int) -> [Float] {
    [runCounterStart + Float(frames) * runCounterStep]
  }

  @Test func aRunActionStepsOnceAFrameAtRest() throws {
    let host = try Self.runActionCounterSession()
    let firstLayout = try Spec.rectRightEdges(host.commands())

    let laidOut = try [2, 3].map { frame in
      Spec.rectRightEdges(
        try host.layOut(timeSeconds: Double(frame) * Self.secondsBetweenRunFrames))
    }

    #expect(
      [firstLayout] + laidOut == [1, 2, 3].map { Self.counterAfter(frames: $0) },
      "\(firstLayout), \(laidOut)")
  }

  @Test func aRunActionStepsOnceAFrameMidMotion() throws {
    let host = try Self.runActionCounterSession()
    let firstPaint = try Spec.rectRightEdges(host.paint(boxWidth: Spec.shownWidth))

    let painted = try [2, 3].map { frame in
      try host.layOut(timeSeconds: Double(frame) * Self.secondsBetweenRunFrames)
      return Spec.rectRightEdges(try host.paint(boxWidth: Spec.shownWidth))
    }

    #expect(
      [firstPaint] + painted == [1, 2, 3].map { Self.counterAfter(frames: $0) },
      "\(firstPaint), \(painted)")
  }

  @Test func aPaintAfterTheFirstLayoutDoesNotStepARunActionAgain() throws {
    let host = try Self.runActionCounterSession()
    let firstLayout = try Spec.rectRightEdges(host.commands())

    let paintedInFirstFrame = try Spec.rectRightEdges(host.paint(boxWidth: Spec.shownWidth))

    #expect(firstLayout == Self.counterAfter(frames: 1))
    #expect(paintedInFirstFrame == Self.counterAfter(frames: 1), "\(paintedInFirstFrame)")
  }

  // MARK: An id written twice

  private static let firstWriteOffset: Float = 1
  private static let stepOffset: Float = 10
  private static let secondWriteOffset: Float = 5
  private static let followOffset: Float = 100

  /// A program of writes and draws, and why its draws show what they show.
  struct TwiceWrittenCase: CustomTestStringConvertible, Sendable {
    let name: String
    let program: [Step]

    var testDescription: String { name }
  }

  /// `x` is `register`, `y` is `otherRegister`; each program writes `x` twice.
  private static let twiceWrittenCases: [TwiceWrittenCase] = [
    // draw x; draw y; x = w + 1; draw x; y = x + 10; x = w + 5; draw x; draw y
    TwiceWrittenCase(
      name: "reads before, between and after two writes of x",
      program: [
        .read(register: register), .read(register: otherRegister),
        .writeFromWidth(register: register, scale: unitScale, offset: firstWriteOffset),
        .read(register: register),
        .writeFromRegister(register: otherRegister, source: register, offset: stepOffset),
        .writeFromWidth(register: register, scale: unitScale, offset: secondWriteOffset),
        .read(register: register), .read(register: otherRegister),
      ]),
    // draw y; y = x + 10; x = w + 1; x = w + 5; draw y
    TwiceWrittenCase(
      name: "a write of y that reads x before both writes of x",
      program: [
        .read(register: otherRegister),
        .writeFromRegister(register: otherRegister, source: register, offset: stepOffset),
        .writeFromWidth(register: register, scale: unitScale, offset: firstWriteOffset),
        .writeFromWidth(register: register, scale: unitScale, offset: secondWriteOffset),
        .read(register: otherRegister),
      ]),
    // draw x; x = w + 1; y = x + 10; x = y + 100; draw x; draw y
    TwiceWrittenCase(
      name: "a second write of x that follows y, which follows the first write",
      program: [
        .read(register: register),
        .writeFromWidth(register: register, scale: unitScale, offset: firstWriteOffset),
        .writeFromRegister(register: otherRegister, source: register, offset: stepOffset),
        .writeFromRegister(register: register, source: otherRegister, offset: followOffset),
        .read(register: register), .read(register: otherRegister),
      ]),
  ]

  /// What a read of `register` at step `position` sees at box width `width`: the nearest earlier
  /// write, else (a forward read) the last write of the program, settled ("Chains settle, no lag",
  /// rc-players-canvas-wire-order-design.md, Revision 3 refinement).
  private static func valueSeen(
    of register: Int, atStep position: Int, in program: [Step], boxWidth width: Float
  ) -> Float {
    let writes = program.indices.filter { writtenRegister(of: program[$0]) == register }
    let writer = writes.last { $0 < position } ?? writes.last
    guard let writer else { preconditionFailure("r\(register) is never written") }

    switch program[writer] {
    case .writeFromWidth(_, let scale, let offset): return width * scale + offset
    case .writeFromRegister(_, let source, let offset):
      return valueSeen(of: source, atStep: writer, in: program, boxWidth: width) + offset
    default: preconditionFailure("\(program[writer]) is not a float write")
    }
  }

  private static func writtenRegister(of step: Step) -> Int? {
    switch step {
    case .writeFromWidth(let register, _, _), .writeFromRegister(let register, _, _): register
    default: nil
    }
  }

  /// The right edges every read of `program` draws at box width `width`.
  private static func settledReads(of program: [Step], boxWidth width: Float) -> [Float] {
    program.indices.compactMap { position in
      guard case .read(let register) = program[position] else { return nil }

      return valueSeen(of: register, atStep: position, in: program, boxWidth: width)
    }
  }

  /// The right edges two frames of `host` draw: laid out at rest; mid-motion, then painted at
  /// `Spec.shownWidth`.
  private static func twoFramesOfReads(_ host: Spec.HostFrames, midMotion: Bool) throws -> [[Float]]
  {
    try [1, 2].map { frame in
      let laidOut = try host.layOut(timeSeconds: Double(frame) * secondsBetweenRunFrames)
      return Spec.rectRightEdges(
        midMotion ? try host.paint(boxWidth: Spec.shownWidth) : laidOut)
    }
  }

  @Test(arguments: twiceWrittenCases, [true, false])
  func anIDWrittenTwiceSettlesByTheLastWriteForEarlierReads(
    _ twiceWritten: TwiceWrittenCase, midMotion: Bool
  ) throws {
    let host = try Self.twiceWrittenSession(twiceWritten.program)
    let width = midMotion ? Spec.shownWidth : Spec.laidOutWidth

    let frames = try Self.twoFramesOfReads(host, midMotion: midMotion)

    let expected = Self.settledReads(of: twiceWritten.program, boxWidth: width)
    #expect(frames == [expected, expected], "\(frames) expected \(expected)")
  }

  /// `draw x; draw y; x = y + 1; draw x; x = w + 5; y = x + 100; draw x; draw y`: the first write
  /// of x reads y forward, and y follows the second write of x.
  private static let forwardChainIntoTwiceWrittenID: [Step] = [
    .read(register: register), .read(register: otherRegister),
    .writeFromRegister(register: register, source: otherRegister, offset: firstWriteOffset),
    .read(register: register),
    .writeFromWidth(register: register, scale: unitScale, offset: secondWriteOffset),
    .writeFromRegister(register: otherRegister, source: register, offset: followOffset),
    .read(register: register), .read(register: otherRegister),
  ]

  @Test(arguments: [true, false])
  func aReadBetweenTwoWritesSeesTheFirstWriteWithItsForwardInputSettled(midMotion: Bool) throws {
    let host = try Self.twiceWrittenSession(Self.forwardChainIntoTwiceWrittenID)
    let width = midMotion ? Spec.shownWidth : Spec.laidOutWidth

    let frames = try Self.twoFramesOfReads(host, midMotion: midMotion)

    let expected = Self.settledReads(of: Self.forwardChainIntoTwiceWrittenID, boxWidth: width)
    #expect(frames == [expected, expected], "\(frames) expected \(expected)")
  }

  /// `draw y; draw unwritten; x = 1; y = x + z; x = w + 10; z = x`: ids unset before
  /// the canvas.
  private static let twiceWrittenID = 500
  private static let sumID = 501
  private static let unwrittenID = 502
  private static let forwardInputID = 503
  private static let firstWriteConstant: Float = 1
  private static let lastWriteWidthOffset: Float = 10
  /// What a read of an id nothing writes sees (IntFloatMap.java:78-82@eea249910d72).
  private static let unsetValue: Float = 0

  /// The document of `draw y; draw unwritten; x = 1; y = x + z; x = w + 10; z = x`.
  private static let twoSourceSumDocument = Spec.document(
    values: { _ in },
    canvas: { canvas in
      canvas.drawRect(widthFrom: sumID)
      canvas.drawRect(widthFrom: unwrittenID)
      canvas.floatExpression(twiceWrittenID, [.literal(firstWriteConstant)])
      canvas.floatExpression(sumID, [.variable(twiceWrittenID), .variable(forwardInputID), .add])
      canvas.floatExpression(
        twiceWrittenID, [.variable(Spec.widthID), .literal(lastWriteWidthOffset), .add])
      canvas.floatExpression(forwardInputID, [.variable(twiceWrittenID)])
    })

  /// The draws of `twoSourceSumDocument` at box width `width`: y reads x's first write (it sits
  /// between x's writes) plus z read forward, settled to x's last write; then the unset id.
  private static func twoSourceSumDraws(boxWidth width: Float) -> [Float] {
    let settledForwardInput = width + lastWriteWidthOffset
    return [firstWriteConstant + settledForwardInput, unsetValue]
  }

  @Test func aSumWrittenBetweenTwoWritesReadsTheFirstPlusASettledForwardInputMidMotion() throws {
    let host = try Spec.HostFrames(
      session: NativeSwiftDocumentSession.open(data: Self.twoSourceSumDocument))

    let painted = try host.paint(boxWidth: Spec.shownWidth)

    let expected = Self.twoSourceSumDraws(boxWidth: Spec.shownWidth)
    #expect(Spec.rectRightEdges(painted) == expected, "expected \(expected)")
  }

  /// The canvas's right edges in each of `frames` laid out at rest `Spec.shownWidth` wide.
  private static func twoSourceSumFramesAtRest(_ frames: [Int]) throws -> [[Float]] {
    let session = try NativeSwiftDocumentSession.open(data: twoSourceSumDocument)
    return try frames.map { frame in
      let snapshot = try session.snapshot(
        timeSeconds: Double(frame) * secondsBetweenRunFrames,
        measuredComponents: Spec.box(width: Spec.shownWidth))
      return Spec.rectRightEdges(try #require(Spec.node(Spec.canvasID, in: snapshot.root)).commands)
    }
  }

  @Test func aSumWrittenBetweenTwoWritesReadsTheFirstPlusASettledForwardInputAtRest() throws {
    let frames = try Self.twoSourceSumFramesAtRest([1, 2])

    let expected = Self.twoSourceSumDraws(boxWidth: Spec.shownWidth)
    #expect(frames.dropFirst().first == expected, "\(frames) expected \(expected)")
    withKnownIssue(CanvasAndroidXKnownIssues.Group.firstFrameNeedsMorePasses.reason) {
      #expect(frames.first == expected, "\(frames) expected \(expected)")
    }
  }

  private static func twiceWrittenSession(_ program: [Step]) throws -> Spec.HostFrames {
    try Spec.laidOutSession(
      values: { writeValues($0) },
      canvas: { canvas in
        for step in program { write(step, into: canvas) }
      })
  }
}
