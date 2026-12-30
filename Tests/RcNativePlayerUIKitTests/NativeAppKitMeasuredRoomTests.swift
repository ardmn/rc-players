#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Testing

  @testable import RcNativePlayerUIKit

  /// A component arranges its children in the room its parent measured it in, not in its own size.
  @MainActor @Suite(RemovesWrapperPlayers()) struct NativeAppKitMeasuredRoomTests {
    @Test func aChildThatFillsAShareOfAWrappingBoxFillsThatShareOfTheDocument() throws {
      let (top, box, child, half): (Int, Int, Int, Float) = (1, 2, 3, 0.5)
      let halfOfTheDocument = WrapperDocument.side / 2
      // The top box takes the whole document; the one in it wraps its child.
      let wrapping = WrapperItem.node(
        .box, componentID: box, [], [.node(.box, componentID: child, [.share(half)])])
      let document = WrapperDocument(items: [.node(.box, componentID: top, [], [wrapping])])

      let player = try WrapperPlayer(document)

      let shareOfTheDocument = CGRect(
        x: 0, y: 0, width: halfOfTheDocument, height: halfOfTheDocument)
      #expect(player.frame(of: child) == shareOfTheDocument)
      #expect(player.frame(of: box) == shareOfTheDocument)
    }
  }
#endif
