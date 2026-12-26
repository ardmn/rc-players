#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import Foundation
  import RcCreation
  import SwiftUI
  import Testing

  /// Generated rows, each built as SwiftUI and as RcCreation: the painted gaps of the RcCreation
  /// row are SwiftUI's own distances.
  @MainActor @Suite struct HStackAutomaticSpacingSpaceTests {
    /// The seed the specification names ("SPACING1" in ASCII).
    private static let seed: UInt64 = 0x5350_4143_494E_4731
    private static let rowCount = 300
    private static let reportedMismatches = 25

    @available(macOS 13.0, *)
    @Test func aGeneratedRowPaintsSwiftUIsGaps() throws {
      var mismatches: [String] = []
      for (number, row) in Self.rows().enumerated() {
        let painted = try SpacingPixels.remoteDocument { row.remote() }
        for difference in try row.differences(in: painted) {
          let message = "row \(number) \(row): \(difference.message)"
          guard difference.isKnownLimitation else {
            mismatches.append(message)
            continue
          }
          withKnownIssue("A limitation of the specification keeps a gap off") {
            Issue.record("\(message)")
          }
        }
      }

      let report = mismatches.prefix(Self.reportedMismatches).joined(separator: "\n")
      #expect(mismatches.isEmpty, "\(mismatches.count) wrong gaps\n\(report)")
    }

    /// The harness's control: SwiftUI's own `HStack`, read by the same pixel reader, has the
    /// distances the comparison expects, so the description, probe and reader agree.
    @available(macOS 13.0, *)
    @Test func theSameComparisonPassesOnSwiftUIsOwnPaint() throws {
      var mismatches: [String] = []
      // `ImageRenderer` cannot draw a scroll view.
      for (number, row) in Self.rows().enumerated() where !row.holdsAScrollView {
        let painted = try SpacingPixels.swiftUI {
          HStack(spacing: row.spacing.map { CGFloat($0) }) { row.swiftUIMembers() }
        }
        mismatches += try row.differences(in: painted, expectingLimitations: false)
          .map { "row \(number) \(row): \($0.message)" }
      }

      let report = mismatches.prefix(Self.reportedMismatches).joined(separator: "\n")
      #expect(mismatches.isEmpty, "\(mismatches.count) wrong gaps\n\(report)")
    }

    @Test func theSeededRowsCoverEveryMemberKind() {
      let generated = Set(Self.rows().flatMap { $0.members.flatMap(\.kinds) })

      #expect(generated == Set(SpacingMember.Kind.allCases))
    }

    @Test func theSeededRowsCoverEveryModifierAloneAndAsTheOuterOfTwo() {
      let chains = Self.rows().flatMap { $0.members.flatMap(\.modifierChains) }

      let alone = Set(chains.filter { $0.count == 1 }.compactMap(\.last))
      let outerOfTwo = Set(chains.filter { $0.count == 2 }.compactMap(\.last))

      #expect(alone == Set(SpacingModifier.allCases))
      #expect(outerOfTwo == Set(SpacingModifier.allCases))
    }

    private static func rows() -> [SpacingRow] {
      var generator = SpacingRowGenerator(random: SplitMix64(seed: seed))
      return (0..<rowCount).map { _ in generator.row() }
    }
  }
#endif
