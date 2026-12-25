#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import Foundation
  import RcCreation
  import Testing

  /// The rows the automatic spacing must leave as they were, compared as encoded bytes.
  @Suite struct HStackAutomaticSpacingBytesTests {
    // The recorded bytes hold these colours and this side: changing one needs a new recording.
    private static let red: UInt32 = 0xFF0000
    private static let blue: UInt32 = 0x0000FF
    private static let side: RemoteFloat = 10

    /// Two squares encoded with each explicit spacing by the code before automatic spacing
    /// (8372f297d).
    private static let recordedRows: [(spacing: Double, base64: String)] = [
      (
        spacing: 0.0,
        base64: """
        AASMAAEAAAABAAAAAAAAAAMABQAEAAAAZAAGAAQAAAAUBAcABD+AAADI/////8v////+/////wAAAAEAAAACAAAA\
        AMn////9yv////z/////AAAAAQAAAAQQAAAAAEEgAABDAAAAAEEgAAA3AAAAAAAAAAAAAAAAAAAAAD+AAAAAAAAA\
        AAAAAD+AAAAAAAAAyf////vW1sr////6/////wAAAAEAAAAEEAAAAABBIAAAQwAAAABBIAAANwAAAAAAAAAAAAAA\
        AAAAAAAAAAAAAAAAAD+AAAA/gAAAAAAAAMn////51tbW1tY=
        """
      ),
      (
        spacing: 6.0,
        base64: """
        AASMAAEAAAABAAAAAAAAAAMABQAEAAAAZAAGAAQAAAAUBAcABD+AAADI/////8v////+/////wAAAAEAAAACQMAA\
        AMn////9yv////z/////AAAAAQAAAAQQAAAAAEEgAABDAAAAAEEgAAA3AAAAAAAAAAAAAAAAAAAAAD+AAAAAAAAA\
        AAAAAD+AAAAAAAAAyf////vW1sr////6/////wAAAAEAAAAEEAAAAABBIAAAQwAAAABBIAAANwAAAAAAAAAAAAAA\
        AAAAAAAAAAAAAAAAAD+AAAA/gAAAAAAAAMn////51tbW1tY=
        """
      ),
      (
        spacing: -4.0,
        base64: """
        AASMAAEAAAABAAAAAAAAAAMABQAEAAAAZAAGAAQAAAAUBAcABD+AAADI/////8v////+/////wAAAAEAAAACwIAA\
        AMn////9yv////z/////AAAAAQAAAAQQAAAAAEEgAABDAAAAAEEgAAA3AAAAAAAAAAAAAAAAAAAAAD+AAAAAAAAA\
        AAAAAD+AAAAAAAAAyf////vW1sr////6/////wAAAAEAAAAEEAAAAABBIAAAQwAAAABBIAAANwAAAAAAAAAAAAAA\
        AAAAAAAAAAAAAAAAAD+AAAA/gAAAAAAAAMn////51tbW1tY=
        """
      ),
    ]

    @Test(arguments: recordedRows)
    func explicitSpacingWritesTheSameBytesAsBefore(spacing: Double, base64: String) throws {
      let actual = try Self.encoded(RemoteHStack(spacing: spacing) { Self.twoSquares() })

      #expect(actual == base64)
    }

    @Test(arguments: [
      RemoteHorizontalDistribution.spaceBetween, .spaceAround, .spaceEvenly,
    ])
    func aSpaceDistributionWithNoSpacingWritesAZeroGap(
      distribution: RemoteHorizontalDistribution
    ) throws {
      let zeroGap = try Self.encoded(
        RemoteHStack(spacing: 0, distribution: distribution) { Self.twoSquares() })

      let actual = try Self.encoded(
        RemoteHStack(distribution: distribution) { Self.twoSquares() })

      #expect(actual == zeroGap)
    }

    @Test func aRowWithNoMembersHasNoGapBox() throws {
      let zeroGap = try Self.encoded(RemoteHStack(spacing: 0) {})

      let actual = try Self.encoded(RemoteHStack {})

      #expect(actual == zeroGap)
    }

    @RemoteViewBuilder private static func twoSquares() -> some RemoteView {
      RemoteColor.hex(red).frame(width: side, height: side)
      RemoteColor.hex(blue).frame(width: side, height: side)
    }

    private static func encoded(_ view: some RemoteView) throws -> String {
      let document = RemoteDocument(width: 100, height: 20, displayScale: 1) { view }
      return try Data(document.encodedData()).base64EncodedString()
    }
  }
#endif
