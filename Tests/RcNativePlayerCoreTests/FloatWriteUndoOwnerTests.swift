import Foundation
import Testing

@testable @_spi(Conformance) @_spi(RemoteComposeController) import RcNativePlayerCore

/// What the session remembers of the host's writes around a write that may be taken back.
@Suite struct FloatWriteUndoOwnerTests {
  private static let floatName = "size"
  private static let integerName = "count"
  private static let sharedID = 50

  /// A float and an integer that a document declares under two names at one id.
  private static let twoNamesOfOneID = ResolutionTestDocument.data(
    side: ResolutionTestDocument.largeSide
  ) { document in
    document.floatConstant(sharedID, 1)
    document.namedVariable(
      id: sharedID, type: NativeSwiftNamedVariableType.float, name: floatName)
    document.namedVariable(
      id: sharedID, type: NativeSwiftNamedVariableType.int, name: integerName)
    document.root { _ in }
  }

  /// A document opened again gets the values its host wrote.
  @Test func aClearThatIsTakenBackKeepsTheIntegerTheHostWrote() throws {
    let session = try NativeSwiftDocumentSession.open(data: Self.twoNamesOfOneID)
    try #require(session.setNamedValue(.integer(2), for: Self.integerName))
    let written = session.carriedNamedValues().map(\.value)
    try #require(written == [.integer(2)])

    try #require(session.clearNamedValue(Self.floatName, undoably: true))
    try #require(session.undoNamedFloatWrite())

    #expect(session.carriedNamedValues().map(\.value) == written)
  }

  @Test func aWriteThatIsKeptLetsGoOfTheSnapshotBeforeIt() throws {
    let scenario = FloatWriteUndoScenario(testDescription: "a text", reader: .text)
    let player = try FloatWriteUndoSession(scenario)
    weak var snapshotBefore = player.session.staticSnapshotCache
    try #require(snapshotBefore != nil)
    try player.write(scenario.refused)
    try player.resolveWrite()
    try #require(snapshotBefore != nil, "nothing holds the snapshot for an undo")

    player.session.keepNamedFloatWrite()

    #expect(snapshotBefore == nil)
    #expect(!player.undo())
  }

  /// A document that stands shows no next frame, which could free it later.
  @Test(arguments: FloatWriteUndoScenario.all, [true, false])
  func anAnsweredWriteLeavesNoStorage(scenario: FloatWriteUndoScenario, isKept: Bool) throws {
    let player = try FloatWriteUndoSession(scenario)
    try player.write(scenario.refused)
    try player.resolveWrite()
    try #require(Self.storedElementRoom(of: player.session) > 0, "the write replaced nothing")

    if isKept {
      player.session.keepNamedFloatWrite()
    } else {
      try #require(player.undo())
    }

    #expect(Self.storedElementRoom(of: player.session) == 0)
  }

  /// The elements that the storage of an undo has room for.
  private static func storedElementRoom(of session: NativeSwiftDocumentSession) -> Int {
    let undo = session.writeUndo
    return [
      undo.numbers.capacity, undo.texts.capacity, undo.colors.capacity, undo.motions.capacity,
      undo.startedAnimationIDs.capacity, undo.tracks.capacity, undo.claimedSystemIDs.capacity,
    ].reduce(0, +)
  }
}
