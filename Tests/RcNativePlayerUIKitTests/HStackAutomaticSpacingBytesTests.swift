#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import Foundation
  import RcCreation
  import Testing

  /// Rows with no gap box to write, compared as encoded bytes.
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

    /// The specification's known limitation: SwiftUI spaces the member while it is shown.
    @Test func aMemberShownByAPlayTimeConditionHasNoGapBesideIt() throws {
      let isShown = RemoteBool(RemoteVariable("isShown", default: true))

      try Self.expectNoGapBox {
        Self.square()
        Self.square().visible(if: isShown)
        Self.square()
      }
    }

    /// The same limitation for `RemoteIf` without `else`, directly in the row.
    @Test func aPlayTimeIfWithoutElseInARowHasNoGapBesideIt() throws {
      let isShown = RemoteBool(RemoteVariable("isShown", default: true))

      try Self.expectNoGapBox {
        Self.square()
        RemoteIf(isShown) { Self.square() }
        Self.square()
      }
    }

    @Test func aGoneMemberHasNoGapBesideIt() throws {
      try Self.expectNoGapBox {
        Self.square()
        Self.square().visibility(.gone)
        Self.square()
      }
    }

    /// SwiftUI's distance beside an empty `ZStack` is 0.
    @Test func anEmptyZStackHasNoGapBesideIt() throws {
      try Self.expectNoGapBox {
        Self.square()
        RemoteZStack {}
        Self.square()
      }
    }

    /// SwiftUI puts nothing before the `Spacer` of `if shown { Spacer(); square }`.
    @Test func aSwitchStateStartingWithASpacerHasNoGapBeforeIt() throws {
      let isShown = RemoteBool(RemoteVariable("isShown", default: true))

      try Self.expectNoGapBox {
        Self.square()
        RemoteIf(isShown) {
          RemoteSpacer()
          Self.square()
        } else: {
          Self.square()
        }
      }
    }

    private static func expectNoGapBox(
      @RemoteViewBuilder members: () -> some RemoteView,
      sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
      let content = members()
      let zeroGap = try encoded(RemoteHStack(spacing: 0) { content })

      let actual = try encoded(RemoteHStack { content })

      #expect(actual == zeroGap, sourceLocation: sourceLocation)
    }

    private static func square() -> some RemoteView {
      RemoteColor.hex(red).frame(width: side, height: side)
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
