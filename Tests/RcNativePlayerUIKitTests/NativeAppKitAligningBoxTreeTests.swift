#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Testing

  @testable import RcNativePlayerCore

  private typealias Scene = BoxScene

  /// The places a host reads from the tree, for boxes without a view. The expected ones are those
  /// of the same document whose every box keeps its view.
  @MainActor @Suite(RemovesWrapperPlayers()) struct NativeAppKitAligningBoxTreeTests {
    private func tree(_ document: WrapperDocument) throws -> [Int: DrawnComponent] {
      try WrapperReplay(document, timeSeconds: 0).components
    }

    /// A tree place leaves out the whole padding of the box, not only the last one written.
    @Test(arguments: WrapperScene.measureVersions)
    func aBoxWithTwoPaddingsHasItsChildAtTheContentsStart(measureVersion: Int) throws {
      let paddings: [WrapperModifier] = [.operation(.insets(Scene.insets)), .padding(3)]
      let box = Scene.aligning(
        Scene.box, BoxAlignment(.start, .start), paddings, [Scene.painted()])
      let document = WrapperDocument(
        items: [Scene.inContainer([box])], measureVersion: measureVersion)

      let seen = try tree(document)

      #expect(seen[Scene.child]?.frame.origin == .zero)
      #expect(seen == (try tree(document.withEveryBoxKept)))
    }

    /// A FitBox none of whose children fit is gone, but it keeps its place in the box.
    @Test(arguments: WrapperScene.measureVersions)
    func aChildThatHidesItselfKeepsItsPlaceInTheBox(measureVersion: Int) throws {
      let tooLarge = CGSize(width: Scene.boxSize.width * 2, height: Scene.boxSize.height * 2)
      let fitBox = WrapperItem.node(
        .fitBox, componentID: Scene.sibling, [], [Scene.painted(size: tooLarge)])
      let document = WrapperDocument(
        items: [
          Scene.inContainer(.cornerBox, [], [Scene.aligning(around: [fitBox])])
        ], measureVersion: measureVersion)

      let seen = try tree(document)

      #expect(seen[Scene.sibling]?.isGone == true)
      #expect(seen == (try tree(document.withEveryBoxKept)))
    }
  }
#endif
