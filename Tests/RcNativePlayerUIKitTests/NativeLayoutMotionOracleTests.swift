#if canImport(UIKit)
  import Foundation
  import RcNativePlayerCore
  import RcNativePlayerTestDocuments
  import Testing
  import UIKit

  @testable import RcNativePlayerUIKit

  /// The native player replays AndroidX remote-core's compositional layout motion tables
  /// (`Fixtures/size-animation`, androidx-main 2aaa8d5aa2cf) frame by frame: the bounds it shows
  /// match AndroidX's on every frame.
  @MainActor @Suite struct NativeLayoutMotionOracleTests {
    /// A table and the document it was recorded from.
    struct Case: CustomTestStringConvertible, Sendable {
      let table: String
      let document: String

      var testDescription: String { table }

      /// The `androidx-compositional-<document>-<variant>` table of `document`.
      init(_ document: String, _ variant: String) {
        self.document = document
        table = "androidx-compositional-\(document)-\(variant)"
      }
    }

    nonisolated static let stepVariants = ["step100", "step0", "step100-contextAnimOff"]
    nonisolated static let clockVariants = ["clock", "clock-contextAnimOff"]

    nonisolated static let cases: [Case] =
      ["width", "height", "row-shift", "width-disabled", "width-retarget"].flatMap { document in
        stepVariants.map { Case(document, $0) }
      }
      + ["clock-back-mid", "clock-back-after-end", "clock-jump-mid", "clock-jump-idle"].flatMap {
        document in clockVariants.map { Case(document, $0) }
      }
    // Not the density-* tables: with animations off the native player keeps a dp width at 10 px
    // after the host density goes to 2, where AndroidX shows 20, a density difference that
    // predates layout motion and is tracked separately.

    @Test(arguments: cases)
    func theShownBoundsMatchAndroidXOnEveryFrame(_ oracle: Case) async throws {
      let table = try LayoutMotionOracleTable.load(oracle.table)

      let shown = try await LayoutMotionPlayer.replay(
        table, document: oracle.document, parentID: LayoutMotionDocument.columnID)

      let mismatches = zip(table.rows, shown).flatMap { row, shownByID in
        row.boundsByComponentID.compactMap { componentID, expected in
          let bounds = shownByID[componentID] ?? .null
          return shownBoundsMatch(bounds, expected)
            ? nil : "frame \(row.frame) c\(componentID): shown \(bounds), AndroidX \(expected)"
        }
      }
      #expect(shown.count == table.rows.count)
      #expect(mismatches.isEmpty, "\(oracle.table):\n\(mismatches.joined(separator: "\n"))")
    }
  }
#endif
