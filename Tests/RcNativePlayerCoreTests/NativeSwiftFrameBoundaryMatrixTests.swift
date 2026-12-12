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
  /// write and nothing else of the call; a retry after a throw plays as if nothing threw; a new
  /// frame at the accepted instant plays as a frame at a later instant with the same inputs.
  static func expected(_ cell: Matrix.Cell, document: Data) throws -> Matrix.Observed {
    if cell.observation == .retryAfterAThrow {
      return try Matrix.play(cell.state, cell.call, .nextFrame, document: document)
    }
    if cell.call.kind == .newFrameAtTheAcceptedInstant {
      return try Matrix.play(
        cell.state, nil, cell.observation, document: document, aLaterFrameInsteadOfTheCall: true)
    }
    var withoutTheCall = try Matrix.play(cell.state, nil, cell.observation, document: document)
    if cell.call.kind == .hostWrite && cell.observation != .paint {
      let hostRects = cell.call.hostRectsAfterTheCall
      withoutTheCall.rightEdges = withoutTheCall.rightEdges.dropLast(hostRects.count) + hostRects
    }
    return withoutTheCall
  }

  /// Whether `cell` draws clocks that its stand-in frame at `standInSeconds` sets apart from the
  /// new frame at the accepted instant, so only its effects compare.
  static func readsTheInstantTheStandInFrameMoves(_ cell: Matrix.Cell) -> Bool {
    cell.state == .clocks && cell.call.kind == .newFrameAtTheAcceptedInstant
  }

  /// A call between frames changes what a frame shows only as the accepted-frame rules say.
  @Test(arguments: Matrix.testedCells)
  func aCallBetweenFramesShowsOnlyWhatTheRulesAllow(_ cell: Matrix.Cell) throws {
    let refusable = cell.observation == .retryAfterAThrow || cell.call == .throwingSnapshot
    let document = Matrix.document(cell.state, cell.call, refusable: refusable)
    let expected = try Self.expected(cell, document: document)

    let observed = try Matrix.play(cell.state, cell.call, cell.observation, document: document)

    if Self.readsTheInstantTheStandInFrameMoves(cell) {
      #expect(observed.effects == expected.effects)
    } else {
      #expect(observed == expected)
    }
    let paintsOrRepeats =
      cell.observation == .paint || cell.observation == .repeatOfTheAcceptedInstant
    if paintsOrRepeats && cell.call.kind != .newFrameAtTheAcceptedInstant {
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

  /// A host write equal to a value the frame produced counts like any other write: a repeat of
  /// the accepted instant, like the next frame, runs the frame's action on the write.
  @Test(arguments: Matrix.equalWriteCells)
  func aHostWriteEqualToAFrameValueCountsLikeAnyOtherWrite(_ cell: Matrix.EqualWriteCell) throws {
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
      #expect(observed.rightEdges.last == Float(afterTheAction))
    }
  }
}

extension NativeSwiftFrameBoundaryMatrixTests {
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
