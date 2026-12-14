import Foundation
import Testing

@testable @_spi(Conformance) @_spi(LayoutAnimation) import RcNativePlayerCore

/// Every public session call between frames × the state a frame reads × how the frame is seen
/// after it (`FrameBoundaryMatrix`). Expected values compare a session with the call to one
/// without it, under the accepted-frame rules of `NativeSwiftFrameBoundaryTests`.
@Suite struct NativeSwiftFrameBoundaryMatrixTests {
  typealias Matrix = FrameBoundaryMatrix
  typealias Boundary = NativeSwiftFrameBoundaryTests

  static let soundsInDocumentOrder: [NativeSwiftEvent] = [
    .playSound(id: Boundary.firstSoundID, data: Boundary.firstSoundBytes),
    .playSound(id: Boundary.secondSoundID, data: Boundary.secondSoundBytes),
  ]

  /// Every cell of states x calls x observations is tested but those listed here by hand: a later
  /// frame after a host write to a register the document rewrites, which no rule decides.
  @Test func everyCellIsTestedOrNamesWhyNot() {
    let cellCount =
      Matrix.State.allCases.count * Matrix.Call.allCases.count * Matrix.Observation.allCases.count
    let documentOwnedWrites: [Matrix.Call] = [.particleRegisterWrite, .bindingRegisterWrite]
    let observationsWithoutARule: [Matrix.Observation] = [
      .nextFrame, .repeatOfTheAcceptedInstant, .retryAfterAThrow,
    ]
    let untested = Set(
      Matrix.State.allCases.flatMap { state in
        documentOwnedWrites.flatMap { call in
          observationsWithoutARule.map { Matrix.Cell(state: state, call: call, observation: $0) }
        }
      })

    #expect(Set(Matrix.allCells).count == cellCount)
    #expect(Set(Matrix.testedCells) == Set(Matrix.allCells).subtracting(untested))
    #expect(untested.allSatisfy { Matrix.untestedReason($0) != nil })
  }

  /// What `cell` must observe: a paint shows only its accepted frame; a later frame shows a host
  /// write only; a retry after a throw plays as if nothing threw; a new frame at the accepted
  /// instant, or a request there after a change, plays as a frame at another instant.
  static func expected(_ cell: Matrix.Cell, document: Data) throws -> Matrix.Observed {
    if cell.observation == .retryAfterAThrow {
      return try Matrix.play(cell.state, cell.call, .nextFrame, document: document)
    }
    if cell.call.isANewFrame(in: cell.state) {
      return try Matrix.play(
        cell.state, nil, cell.observation, document: document, aLaterFrameInsteadOfTheCall: true)
    }
    if Self.isAFrameAfterAChange(cell) {
      return try Matrix.play(cell.state, cell.call, .nextFrame, document: document)
    }
    var withoutTheCall = try Matrix.play(cell.state, nil, cell.observation, document: document)
    if cell.call.kind == .hostWrite && cell.observation != .paint {
      let hostRects = cell.call.hostRectsAfterTheCall
      withoutTheCall.rightEdges = withoutTheCall.rightEdges.dropLast(hostRects.count) + hostRects
    }
    return withoutTheCall
  }

  /// Whether `cell` repeats the accepted instant after a call that changed what a frame reads.
  static func isAFrameAfterAChange(_ cell: Matrix.Cell) -> Bool {
    cell.observation == .repeatOfTheAcceptedInstant
      && cell.call.changesWhatAFrameReads(in: cell.state)
  }

  /// Whether `cell`'s frame at the accepted instant draws what its stand-in at another instant
  /// sets apart, so only its effects compare.
  static func drawsTheInstantItsStandInMoves(_ cell: Matrix.Cell) -> Bool {
    let standsIn = cell.call.isANewFrame(in: cell.state) || isAFrameAfterAChange(cell)
    return standsIn && cell.state.drawsItsInstant
  }

  /// A call between frames changes what a frame shows only as the accepted-frame rules say.
  @Test(arguments: Matrix.testedCells)
  func aCallBetweenFramesShowsOnlyWhatTheRulesAllow(_ cell: Matrix.Cell) throws {
    let refusable = cell.observation == .retryAfterAThrow || cell.call == .throwingSnapshot
    let document = Matrix.document(cell.state, cell.call, refusable: refusable)
    let expected = try Self.expected(cell, document: document)

    let observed = try Matrix.play(cell.state, cell.call, cell.observation, document: document)

    if Self.drawsTheInstantItsStandInMoves(cell) {
      #expect(observed.effects == expected.effects)
    } else {
      #expect(observed == expected)
    }
    let paintsOrRepeats =
      cell.observation == .paint || cell.observation == .repeatOfTheAcceptedInstant
    if paintsOrRepeats && !cell.call.isANewFrame(in: cell.state) && !Self.isAFrameAfterAChange(cell)
    {
      #expect(observed.effects.isEmpty)
    }
    if cell.state == .effectsOrder && !observed.effects.isEmpty {
      #expect(observed.effects == Self.soundsInDocumentOrder)
    }
    if cell.state == .impulseFirstFrameEffect {
      #expect(observed.effects.isEmpty)
    }
    if cell.state == .hostTextUnicodeForm {
      #expect(observed.rightEdges.first == Float(Boundary.decomposedEAcute.utf16.count))
    }
  }

  /// A host write counts by the state it leaves, not by the path to it: a write back to the
  /// frame's end value leaves the accepted frame, and the next frame runs the action on it.
  @Test(arguments: Matrix.equalWriteCells)
  func aHostWriteCountsByTheStateItLeaves(_ cell: Matrix.EqualWriteCell) throws {
    let document = Matrix.equalWriteDocument(cell.producer)
    let viaADifferentValueFirst = try Matrix.play(
      cell.producer, writes: cell.write.viaADifferentValueFirst, cell.observation,
      document: document)

    let observed = try Matrix.play(
      cell.producer, writes: cell.write.values, cell.observation, document: document)

    #expect(observed == viaADifferentValueFirst)
    let lastWrite = try #require(cell.write.values.last)
    if cell.observation != .paint,
      let afterTheAction = cell.producer.afterTheAction(from: lastWrite)
    {
      let repeatsTheAcceptedFrame =
        cell.write.endsOnTheFramesValue && cell.observation != .nextFrame
      let shown = repeatsTheAcceptedFrame ? Matrix.frameEndValue : afterTheAction
      #expect(observed.rightEdges.last == Float(shown))
    }
  }
}

extension NativeSwiftFrameBoundaryMatrixTests {
  /// A cell with the rects the design rules give it, written out, so a bug that a session with
  /// the call and one without it share still fails.
  struct RuleCell: Sendable, CustomTestStringConvertible {
    let cell: Matrix.Cell
    let rightEdges: [Float]

    init(
      _ state: Matrix.State, _ call: Matrix.Call, _ observation: Matrix.Observation,
      rightEdges: [Float]
    ) {
      cell = Matrix.Cell(state: state, call: call, observation: observation)
      self.rightEdges = rightEdges
    }

    var testDescription: String { cell.testDescription }
  }

  /// The counter the `.counter` state draws: its run action steps it once a frame, before the
  /// canvas, so the accepted frame, the second, draws 2.
  static let countAtTheAcceptedFrame: Float = 2
  static let countOneFrameLater = countAtTheAcceptedFrame + 1
  /// The host rects a frame after `hostFloatWrite` draws: the written float, the integer and the
  /// composed caption as loaded.
  static let hostRectsAfterAFloatWrite: [Float] = [
    Matrix.hostFloatWritten, Float(Matrix.hostIntegerAtLoad),
    Float(Boundary.composedEAcute.utf16.count),
  ]

  /// One cell per call kind, by the design's rules: a repeat is no frame; a value probe runs no
  /// `RUN_ACTION` and leaves the accepted frame as it was; a host write shows from the next frame; a
  /// paint replays the accepted frame; a new wall clock the document does not read is no frame.
  static let ruleCells = [
    RuleCell(.counter, .repeatSnapshot, .nextFrame, rightEdges: [countOneFrameLater]),
    RuleCell(.counter, .probeValues, .nextFrame, rightEdges: [countOneFrameLater]),
    RuleCell(
      .counter, .probeValues, .repeatOfTheAcceptedInstant, rightEdges: [countAtTheAcceptedFrame]),
    RuleCell(
      .counter, .hostFloatWrite, .nextFrame,
      rightEdges: [countOneFrameLater] + hostRectsAfterAFloatWrite),
    RuleCell(.counter, .bindingRegisterWrite, .paint, rightEdges: [countAtTheAcceptedFrame]),
    RuleCell(.counter, .newWallClockSnapshot, .nextFrame, rightEdges: [countOneFrameLater]),
  ]

  /// Each call kind has a cell whose rects come from the design's rules, not from a replay.
  @Test func everyCallKindHasACellWithRuleValues() {
    let kinds = Set(Self.ruleCells.map(\.cell.call.kind))

    #expect(kinds == Set(Matrix.Call.allCases.map(\.kind)))
  }

  /// A call between frames shows the counts and host values the design's rules give.
  @Test(arguments: ruleCells)
  func aCallShowsTheValuesTheDesignRulesGive(_ ruleCell: RuleCell) throws {
    let cell = ruleCell.cell
    let document = Matrix.document(cell.state, cell.call, refusable: false)

    let observed = try Matrix.play(cell.state, cell.call, cell.observation, document: document)

    #expect(observed == Matrix.Observed(rightEdges: ruleCell.rightEdges, effects: []))
  }

  /// A call that retargets an animation in flight leaves the paint of the accepted frame alone and
  /// shows from the next frame, which the paint between them does not change.
  @Test(arguments: Matrix.retargetCells)
  func aCallThatRetargetsAnAnimationShowsFromTheNextFrame(_ cell: Matrix.RetargetCell) throws {
    let document = Matrix.retargetDocument(cell)
    let withoutTheCall = try Matrix.play(cell, call: nil, paints: true, document: document)
    let withoutThePaint = try Matrix.play(cell, call: cell.call, paints: false, document: document)

    let observed = try Matrix.play(cell, call: cell.call, paints: true, document: document)

    #expect(observed.paint == withoutTheCall.paint, "\(observed) vs \(withoutTheCall)")
    #expect(observed.nextFrame == withoutThePaint.nextFrame, "\(observed) vs \(withoutThePaint)")
    #expect(observed.nextFrame != withoutTheCall.nextFrame, "\(observed) vs \(withoutTheCall)")
  }
}
