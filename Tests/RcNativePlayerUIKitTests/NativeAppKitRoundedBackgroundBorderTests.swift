#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Testing

  @testable import RcNativePlayerUIKit

  /// RcCreation's border on a rounded background, as written to the fixture AndroidX also plays.
  @MainActor
  @Suite struct NativeAppKitRoundedBackgroundBorderTests {
    private static let fixturePath =
      "rc-player/compat-tests/src/test/resources/rccreation-rounded-background-border.rc"
    private static let side = 100
    private static let borderColor = 0x00AA44  // lint-ok: the fixture's border colour
    private static let channelShifts = [16, 8, 0]  // lint-ok: red, green, blue of 0xRRGGBB
    private static let channelMask = 0xFF  // lint-ok: one 8-bit channel

    @Test func theBorderShowsOnTopOfTheBackground() throws {
      let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
      let documentBytes = try Data(contentsOf: repository.appendingPathComponent(Self.fixturePath))

      let png = try NativeAppKitWindowController.renderPNG(
        data: documentBytes, pixelWidth: Self.side, pixelHeight: Self.side, density: 1)

      let image = try #require(NSBitmapImageRep(data: png))
      // The middle of the left edge of the 24x40 frame, which stands at the top left.
      let edge = try #require(image.colorAt(x: 0, y: 20))
      let channels = [edge.redComponent, edge.greenComponent, edge.blueComponent]
        .map { Int(($0 * 255).rounded()) }
      let expected = Self.channelShifts.map { (Self.borderColor >> $0) & Self.channelMask }
      #expect(zip(channels, expected).allSatisfy { abs($0 - $1) <= 2 }, "\(channels)")
    }
  }
#endif
