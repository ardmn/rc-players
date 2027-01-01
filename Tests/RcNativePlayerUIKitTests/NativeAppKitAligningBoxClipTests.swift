#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Testing

  private typealias Scene = BoxScene

  /// A view that stands at its inset clip, in a box without a view.
  @MainActor @Suite(RemovesWrapperPlayers()) struct NativeAppKitAligningBoxClipTests {
    enum Nesting: CaseIterable {
      case oneBox, twoBoxes, twoClips

      /// The boxes that have no view here.
      var leftOut: [Int] { self == .oneBox ? [Scene.box] : [Scene.box, Scene.secondBox] }
    }

    private nonisolated static let padding: Float = 4
    private static let widerPadding: Float = 7
    private static let radius: Float = 10
    private static let largerSide = WrapperDocument.side + 40

    /// A row, which gets no offset in the twin: an offset after a clip would misplace it.
    private static func clipped(
      _ componentID: Int, _ color: WrapperColor, _ size: CGSize, _ items: [WrapperItem] = []
    ) -> WrapperItem {
      .node(
        .row, componentID: componentID,
        [
          Scene.size(size), .boundPadding(variable: WrapperVariables.padding),
          .roundedClip(radius: radius), .background(color), .click(action: componentID),
        ], items)
    }

    private static func box(_ nesting: Nesting) -> WrapperItem {
      let child = clipped(Scene.child, .red, CGSize(width: 40, height: 30))
      let inner = Scene.aligning(
        Scene.secondBox, .bottomEnd, [Scene.size(CGSize(width: 52, height: 40))], [child])
      return switch nesting {
      case .oneBox: Scene.aligning(around: [child])
      case .twoBoxes: Scene.aligning(around: [inner])
      case .twoClips:
        Scene.aligning(
          around: [clipped(Scene.secondChild, .blue, CGSize(width: 60, height: 48), [inner])])
      }
    }

    /// The container fills the player, so a new size of the player moves the boxes and keeps their
    /// sizes, and a press on it changes the padding before each clip. Without a padding the view at
    /// the clip has the frame of its box.
    @Test(arguments: Nesting.allCases, [padding, 0])
    func aClippedComponentStandsAsInABoxWithAView(nesting: Nesting, openingPadding: Float) throws {
      let container = Scene.aligning(
        Scene.container, .center,
        [
          .fill, .background(.gray),
          .click(
            action: Scene.container,
            write: .float(variable: WrapperVariables.padding, newValue: Self.widerPadding)),
        ], [Self.box(nesting)])
      var document = WrapperDocument(items: [container])
      document.floats[WrapperVariables.padding] = openingPadding
      let twins = try BoxTwins(document)

      #expect(
        nesting.leftOut.map { twins.player.viewCount(of: $0) } == nesting.leftOut.map { _ in 0 })
      try twins.expectSame("opened")
      try twins.expectSame(after: "moved by a new size of the player") { player in
        player.resize(Self.largerSide)
      }
      try twins.expectSame(after: "a wider padding before the clip") { player in
        try player.press(component: Scene.container)
      }
    }
  }
#endif
