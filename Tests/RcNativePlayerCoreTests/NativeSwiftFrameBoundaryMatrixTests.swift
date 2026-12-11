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

  @Test func everyCellIsTestedOrNamesWhyNot() {
    let untested = Matrix.allCells.filter { Matrix.untestedReason($0) != nil }

    #expect(Matrix.testedCells.count + untested.count == Matrix.allCells.count)
    #expect(untested.allSatisfy { $0.call.kind == .documentOwnedRegisterWrite })
  }

  /// What `cell` must observe: a paint shows only its accepted frame; a later frame shows a host
  /// write and nothing else of the call; a retry after a throw plays as if nothing threw.
  static func expected(_ cell: Matrix.Cell, document: Data) throws -> Matrix.Observed {
    if cell.observation == .retryAfterAThrow {
      return try Matrix.play(cell.state, cell.call, .nextFrame, document: document)
    }
    var withoutTheCall = try Matrix.play(cell.state, nil, cell.observation, document: document)
    if cell.call.kind == .hostWrite && cell.observation != .paint {
      let hostRects = cell.call.hostRectsAfterTheCall
      withoutTheCall.rightEdges = withoutTheCall.rightEdges.dropLast(hostRects.count) + hostRects
    }
    return withoutTheCall
  }

  /// A call between frames changes what a frame shows only as the accepted-frame rules say.
  @Test(arguments: Matrix.testedCells)
  func aCallBetweenFramesShowsOnlyWhatTheRulesAllow(_ cell: Matrix.Cell) throws {
    let refusable = cell.observation == .retryAfterAThrow || cell.call == .throwingSnapshot
    let document = Matrix.document(cell.state, cell.call, refusable: refusable)
    let expected = try Self.expected(cell, document: document)

    let observed = try Matrix.play(cell.state, cell.call, cell.observation, document: document)

    #expect(observed == expected)
    if cell.observation == .paint || cell.observation == .repeatOfTheAcceptedInstant {
      #expect(observed.effects.isEmpty)
    }
    if cell.state == .effectsOrder && !observed.effects.isEmpty {
      #expect(observed.effects == Self.soundsInDocumentOrder)
    }
    if cell.state == .hostTextUnicodeForm {
      #expect(observed.rightEdges.first == Float(Boundary.decomposedEAcute.utf16.count))
    }
  }

  /// A host write equal to a value the frame produced counts like any other write: every
  /// observation matches a session that reached the same value through a value no frame
  /// produced, and a repeat of the accepted instant, like the next frame, replays the frame from
  /// the write.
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
