#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import Foundation
  import RcCreation
  import Testing

  /// The rows the automatic spacing must leave as they were, compared as encoded bytes.
  @Suite struct HStackAutomaticSpacingBytesTests {
    // The recorded bytes hold these colours and this side: changing one needs a new recording.
    private static let red: UInt32 = 0xFF0000  // lint-ok: R13 a named colour
    private static let blue: UInt32 = 0x0000FF  // lint-ok: R13 a named colour
    private static let side: RemoteFloat = 10  // lint-ok: R13 the recorded squares' side

    /// Two squares encoded with each explicit spacing by the code before automatic spacing
    /// (8372f297d).
    private static let recordedRows: [(spacing: Double, hex: String)] = [
      (
        spacing: 0.0,
        hex: """
        00048c000100000001000000000000000300050004000000640006000400000014040700043f8000\
        00c8ffffffffcbfffffffeffffffff000000010000000200000000c9fffffffdcafffffffcffffff\
        ff000000010000000410000000004120000043000000004120000037000000000000000000000000\
        000000003f80000000000000000000003f80000000000000c9fffffffbd6d6cafffffffaffffffff\
        00000001000000041000000000412000004300000000412000003700000000000000000000000000\
        00000000000000000000003f8000003f80000000000000c9fffffff9d6d6d6d6d6
        """
      ),
      (
        spacing: 6.0,
        hex: """
        00048c000100000001000000000000000300050004000000640006000400000014040700043f8000\
        00c8ffffffffcbfffffffeffffffff000000010000000240c00000c9fffffffdcafffffffcffffff\
        ff000000010000000410000000004120000043000000004120000037000000000000000000000000\
        000000003f80000000000000000000003f80000000000000c9fffffffbd6d6cafffffffaffffffff\
        00000001000000041000000000412000004300000000412000003700000000000000000000000000\
        00000000000000000000003f8000003f80000000000000c9fffffff9d6d6d6d6d6
        """
      ),
      (
        spacing: -4.0,
        hex: """
        00048c000100000001000000000000000300050004000000640006000400000014040700043f8000\
        00c8ffffffffcbfffffffeffffffff0000000100000002c0800000c9fffffffdcafffffffcffffff\
        ff000000010000000410000000004120000043000000004120000037000000000000000000000000\
        000000003f80000000000000000000003f80000000000000c9fffffffbd6d6cafffffffaffffffff\
        00000001000000041000000000412000004300000000412000003700000000000000000000000000\
        00000000000000000000003f8000003f80000000000000c9fffffff9d6d6d6d6d6
        """
      ),
    ]

    @Test(arguments: recordedRows)
    func explicitSpacingWritesTheSameBytesAsBefore(spacing: Double, hex: String) throws {
      let actual = try Self.encoded(RemoteHStack(spacing: spacing) { Self.twoSquares() })

      #expect(actual == hex)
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
      return try document.encodedData().map { String(format: "%02x", $0) }.joined()
    }
  }
#endif
