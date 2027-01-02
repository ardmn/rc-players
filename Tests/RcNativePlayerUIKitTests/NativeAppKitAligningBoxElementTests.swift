#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore

  private typealias Scene = BoxScene

  /// What VoiceOver reads and Tab visits in boxes whose content stands at different heights.
  @MainActor @Suite(RemovesWrapperPlayers()) struct NativeAppKitAligningBoxElementTests {
    /// Moves the content of the first box below that of the second.
    private static let lowered = BoxInsets(top: 60)

    /// A row of two boxes: the first one's content, `first`, is lower than the second one's.
    private func document(_ first: WrapperItem, _ second: WrapperItem) -> WrapperDocument {
      let row = WrapperItem.node(
        .row, componentID: Scene.container, [],
        [
          Scene.aligning(
            Scene.box, BoxAlignment(.start, .start), [.operation(.insets(Self.lowered))], [first]),
          Scene.aligning(Scene.secondBox, BoxAlignment(.start, .start), [], [second]),
        ])
      return WrapperDocument(items: [row])
    }

    private func button(_ componentID: Int) -> WrapperItem {
      Scene.painted(
        componentID, .red, size: Scene.childSize,
        [.semantics(mode: NativeSwiftAccessibilityMode.set, clickable: true)])
    }

    /// AndroidX lists the components in the order of the document.
    @Test func voiceOverReadsTheBoxesContentInDocumentOrder() throws {
      let player = try WrapperPlayer(document(button(Scene.child), button(Scene.secondChild)))

      let elements = player.elements()

      #expect(
        elements.map { $0.accessibilityIdentifier() } == [
          "rc-native-button-\(Scene.child)", "rc-native-button-\(Scene.secondChild)",
        ])
      #expect(elements.map { $0.accessibilityFrame().size } == [Scene.childSize, Scene.childSize])
    }

    @Test func voiceOverReadsWhatItReadsWithTheBoxesViews() throws {
      let twins = try BoxTwins(document(button(Scene.child), button(Scene.secondChild)))

      #expect(try twins.twin.observe().voiceOver.count == 2)
      try twins.expectSame("opened")
    }

    /// As with a view for every box, where AppKit visits the content of one after the other.
    @Test(arguments: WrapperScene.measureVersions)
    func tabVisitsTheInputsInDocumentOrder(measureVersion: Int) throws {
      var document = document(Scene.input(Scene.child), Scene.input(Scene.secondChild))
      document.measureVersion = measureVersion
      let twins = try BoxTwins(document)
      let places = [Scene.child, Scene.secondChild].compactMap { twins.player.frame(of: $0) }

      #expect(places.map(\.minY) == [CGFloat(Self.lowered.top), 0])
      #expect(twins.player.tabOrder() == [Scene.child, Scene.secondChild])
      #expect(twins.twin.tabOrder() == [Scene.child, Scene.secondChild])
    }

    @Test func tabVisitsInputsDeepInTheBoxesInDocumentOrder() throws {
      func deep(_ componentID: Int, _ columnID: Int) -> WrapperItem {
        .node(.column, componentID: columnID, [], [Scene.input(componentID)])
      }
      let columnIDs = (first: 50, second: 51)
      let twins = try BoxTwins(
        document(
          deep(Scene.child, columnIDs.first), deep(Scene.secondChild, columnIDs.second)))

      #expect(twins.player.tabOrder() == [Scene.child, Scene.secondChild])
      try twins.expectSame("opened")
    }
  }
#endif
