#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import SwiftUI
  import Testing

  @testable import RcNativePlayerUIKit

  /// RcCreation's border on a rounded background, as written to the fixture AndroidX also plays.
  @MainActor
  @Suite struct NativeAppKitRoundedBackgroundBorderTests {
    private static let fixturePath =
      "rc-player/compat-tests/src/test/resources/rccreation-rounded-background-border.rc"
    private static let side = 100
    /// A point, as SwiftUI and the player may round an odd centring differently.
    private static let edgeTolerance: CGFloat = 1
    private static let greenExcess: CGFloat = 0.2  // lint-ok: tells 00AA44 from the fills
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

    /// What can follow the border; `RemoteRoundedBackgroundSizeFixtureTests` writes each document.
    enum AfterBorder: String, CaseIterable {
      case width, maxWidth, weight, padding
    }

    @available(macOS 13.0, *)
    @Test(arguments: AfterBorder.allCases)
    func theBorderStandsWhereSwiftUIPutsIt(after: AfterBorder) throws {
      let renderer = ImageRenderer(
        content: Self.swiftUIView(after)
          .frame(width: CGFloat(Self.side), height: CGFloat(Self.side), alignment: .topLeading))
      renderer.scale = 1
      let reference = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
      let expected = try #require(Self.borderRect(reference))

      let player = try Self.render("Fixtures/rccreation-border-then-\(after.rawValue)")

      let actual = try #require(Self.borderRect(player))
      let edges = [
        actual.minX - expected.minX, actual.minY - expected.minY,
        actual.maxX - expected.maxX, actual.maxY - expected.maxY,
      ]
      #expect(edges.allSatisfy { abs($0) <= Self.edgeTolerance }, "\(actual) not \(expected)")
    }

    private static func render(_ fixture: String) throws -> NSBitmapImageRep {
      let url = try #require(Bundle.module.url(forResource: fixture, withExtension: "rc"))
      let png = try NativeAppKitWindowController.renderPNG(
        data: try Data(contentsOf: url), pixelWidth: side, pixelHeight: side, density: 1)
      return try #require(NSBitmapImageRep(data: png))
    }

    @ViewBuilder private static func swiftUIView(_ after: AfterBorder) -> some View {
      let card = Color.blue
        .frame(width: 30, height: 50)  // lint-ok: the fixtures' card
        .background(Color.red, in: RoundedRectangle(cornerRadius: 5))  // lint-ok: its corners
        .border(Color(.sRGB, red: 0, green: 2.0 / 3, blue: 4.0 / 15), width: 2)  // lint-ok: 00AA44
      switch after {
      case .width: card.frame(width: 100)  // lint-ok: the fixture's outer width
      case .maxWidth: card.frame(maxWidth: .infinity)
      case .weight: HStack { card.frame(maxWidth: .infinity) }
      case .padding: card.padding(4)  // lint-ok: the fixture's padding
      }
    }

    /// The bounds of the pixels in the border's colour, the only greenish one drawn.
    private static func borderRect(_ image: NSBitmapImageRep) -> CGRect? {
      var bounds: CGRect?
      for x in 0..<image.pixelsWide {
        for y in 0..<image.pixelsHigh {
          guard let color = image.colorAt(x: x, y: y),
            color.greenComponent > color.redComponent + greenExcess,
            color.greenComponent > color.blueComponent + greenExcess
          else { continue }
          let pixel = CGRect(x: x, y: y, width: 1, height: 1)
          bounds = bounds?.union(pixel) ?? pixel
        }
      }
      return bounds
    }
  }
#endif
