import Testing

@testable import RcCreation

/// How a stack's gaps are encoded: one length per pair, written as its own float after each
/// member the player may hide, so that no gap grows with the run before it.
@Suite struct RemoteStackGapsTests {
  private static let standardSpacing = 8.0
  private static let runLength = 6

  @Test func eachMemberTheRunMayHideDeclaresOneLengthPerLeadingEdge() throws {
    let members = (0..<Self.runLength).map { index in
      RemoteStackMember(content: EmptyRemoteView(), edge: .standard)
        .shown(if: RemoteBool(RemoteVariable("shown\(index)", default: true)))
    }
    let declared = DeclaredLengths()

    var lengths = RemoteGapsFromLastShown(
      members: members, declare: { length in declared.append(length) },
      distance: { _, _ in Self.standardSpacing })
    let last = try lengths.length(after: Self.runLength - 1, to: .standard)

    #expect(declared.lengths.count == Self.runLength)
    #expect(last.constant == nil)
  }

  @Test func aLengthAfterAFixedMemberIsItsDistance() throws {
    let members = [RemoteStackMember(content: EmptyRemoteView(), edge: .standard)]

    var lengths = RemoteGapsFromLastShown(
      members: members, declare: { $0 }, distance: { _, _ in Self.standardSpacing })

    #expect(try lengths.length(after: 0, to: .standard).constant == Float(Self.standardSpacing))
    #expect(try lengths.length(after: -1, to: .standard).constant == 0)
  }
}

/// The lengths a test's gaps declared, each returned as a reference-like placeholder.
private final class DeclaredLengths: @unchecked Sendable {
  private(set) var lengths: [RemoteFloat] = []

  func append(_ length: RemoteFloat) -> RemoteFloat {
    lengths.append(length)
    return RemoteFloat(node: .declared(Int32(lengths.count)))
  }
}
