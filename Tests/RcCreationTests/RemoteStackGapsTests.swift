import Testing

@testable import RcCreation

/// How a stack carries the last member shown before each gap: the three distances its trailing
/// edge asks for, each declared once per member the player may hide.
@Suite struct RemoteStackGapsTests {
  private static let runLength = 6
  /// The text sizes of iOS's text styles, with their line leading, and a fixed size without.
  private static let textEdges = RemoteTextSpacing.styleLeading.map { points, leading in
    RemoteEdgeSpacing(kinds: [.text(points: points, lineLeading: leading)])
  }
  private static let edges: [RemoteEdgeSpacing] =
    [.spacer, .standard, .union([.standard] + textEdges.prefix(1))] + textEdges
  private static let displayScales = [1.0, 2.0, 3.0]

  @Test func eachMemberTheRunMayHideDeclaresAtMostItsThreeDistances() throws {
    let declared = DeclaredLengths()

    var lastShown = RemoteTrailingDistances.none
    for (index, edge) in Self.textEdges.prefix(Self.runLength).enumerated() {
      let own = RemoteTrailingDistances(edge, along: .vertical, displayScale: 1)
      let condition = RemoteBool(RemoteVariable("shown\(index)", default: true))
      lastShown = try own.shown(if: condition, else: lastShown) { declared.append($0) }
    }

    #expect(declared.lengths.count <= 3 * Self.runLength)
    #expect(lastShown.toStandard.constant == nil)
  }

  /// The carried distances space every pair of edges as the edges themselves do.
  @Test(arguments: [RemoteAxis.horizontal, .vertical])
  func theCarriedDistancesSpaceEveryPairAsTheEdgesDo(axis: RemoteAxis) {
    for displayScale in Self.displayScales {
      for trailing in Self.edges {
        for leading in Self.edges {
          let carried = RemoteTrailingDistances(trailing, along: axis, displayScale: displayScale)
            .distance(to: leading, along: axis, displayScale: displayScale)
          let expected = trailing.distance(to: leading, along: axis, displayScale: displayScale)
          #expect(carried.constant == Float(expected), "\(trailing) → \(leading)")
        }
      }
    }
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
