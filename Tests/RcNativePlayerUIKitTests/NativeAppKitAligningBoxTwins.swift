#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Testing

  @testable import RcNativePlayerUIKit

  /// Deferred and never shown, so WindowServer holds none; its screen can change.
  final class BoxTwinWindow: NSWindow {
    private var pixelsPerPoint: CGFloat = 1
    override var backingScaleFactor: CGFloat { pixelsPerPoint }

    init() {
      let side = WrapperDocument.side
      super.init(
        contentRect: NSRect(x: 0, y: 0, width: side, height: side), styleMask: .borderless,
        backing: .buffered, defer: true)
      isReleasedWhenClosed = false
    }

    /// Holds `player` alone, so that Tab visits nothing of its twin.
    func hold(_ player: NSView) {
      pixelsPerPoint = 1
      let container = FlippedContainer()
      contentView = container
      container.addSubview(player)
    }

    /// What AppKit does when the window comes to a screen of another density.
    func moveToScreen(pixelsPerPoint: CGFloat) {
      self.pixelsPerPoint = pixelsPerPoint
      func tell(_ view: NSView) {
        view.viewDidChangeBackingProperties()
        view.subviews.forEach(tell)
      }
      contentView.map(tell)
    }
  }

  extension WrapperPlayer {
    /// A new size alone: the document makes no new frame.
    func resizeWithoutAFrame(_ size: CGSize) {
      view.frame = NSRect(origin: .zero, size: size)
      view.layoutSubtreeIfNeeded()
    }

    /// The components with an editable field, in the order Tab visits them from the player on.
    func tabOrder() -> [Int] {
      view.window?.recalculateKeyViewLoop()
      let components = document.componentIDs.compactMap { componentID in
        newestTree.componentView(withID: componentID).map {
          (componentID: componentID, view: $0)
        }
      }
      var visited: Set<ObjectIdentifier> = []
      var order: [Int] = []
      var next: NSView? = view
      while let current = next, visited.insert(ObjectIdentifier(current)).inserted {
        if (current as? NSTextField)?.isEditable == true,
          let owner = components.last(where: { current.isDescendant(of: $0.view) })
        {
          order.append(owner.componentID)
        }
        next = current.nextKeyView
      }
      return order
    }

    /// The views of the components `componentIDs`, held so that no address is used again.
    func views(of componentIDs: [Int]) -> [Int: NSView] {
      let views = componentIDs.compactMap { componentID in
        newestTree.componentView(withID: componentID).map { (componentID, $0) }
      }
      return Dictionary(views, uniquingKeysWith: { first, _ in first })
    }

    /// Who a press of `kind` at each of `points` reaches, innermost first.
    func receivers(at points: [CGPoint], _ kind: PressKind = .tap) throws -> [[String]] {
      try points.map { point in
        try recognizers(reachedAt: point, kind).map { $0.view.accessibilityIdentifier() }
      }
    }
  }

  /// Compares a document with the one whose every box keeps its view (`keepsTheView`).
  @MainActor struct BoxTwins {
    private static let window = BoxTwinWindow()
    private static let twinWindow = BoxTwinWindow()

    let player: WrapperPlayer
    let twin: WrapperPlayer
    /// The components that have a view in both.
    let viewIDs: [Int]

    init(_ document: WrapperDocument, gridStep: Int = WrapperPlayer.fineGridStep) throws {
      player = try WrapperPlayer(document, gridStep: gridStep)
      twin = try WrapperPlayer(document.withEveryBoxKept, gridStep: gridStep)
      let leftOutBoxIDs = document.leftOutBoxIDs
      viewIDs = document.componentIDs.filter { !leftOutBoxIDs.contains($0) }
      Self.window.hold(player.view)
      Self.twinWindow.hold(twin.view)
      both { $0.layout() }
    }

    /// Runs the same step on both players.
    func both(_ step: (WrapperPlayer) throws -> Void) rethrows {
      try step(player)
      try step(twin)
    }

    func moveToScreen(pixelsPerPoint: CGFloat) {
      for window in [Self.window, Self.twinWindow] {
        window.moveToScreen(pixelsPerPoint: pixelsPerPoint)
      }
      both { $0.layout() }
    }

    func expectSame(_ moment: Comment, sourceLocation: SourceLocation = #_sourceLocation) throws {
      let seen = try player.observe()
      let expected = try twin.observe()
      let isCompared = { (component: (key: Int, value: CGRect)) in viewIDs.contains(component.key) }
      #expect(seen.picture == expected.picture, moment, sourceLocation: sourceLocation)
      #expect(try player.tree() == twin.tree(), moment, sourceLocation: sourceLocation)
      #expect(
        seen.frames.filter(isCompared) == expected.frames.filter(isCompared), moment,
        sourceLocation: sourceLocation)
      #expect(seen.presses == expected.presses, moment, sourceLocation: sourceLocation)
      #expect(seen.voiceOver == expected.voiceOver, moment, sourceLocation: sourceLocation)
      #expect(player.tabOrder() == twin.tabOrder(), moment, sourceLocation: sourceLocation)
    }

    /// Runs `change` on both; then they show the same, and every other component has its old view.
    func expectSame(
      after moment: Comment, sourceLocation: SourceLocation = #_sourceLocation,
      _ change: (WrapperPlayer) throws -> Void
    ) throws {
      let before = player.views(of: viewIDs)
      try both(change)
      let after = player.views(of: viewIDs)

      try expectSame(moment, sourceLocation: sourceLocation)
      #expect(before.keys == after.keys, moment, sourceLocation: sourceLocation)
      #expect(
        before.allSatisfy { after[$0.key] === $0.value }, moment, sourceLocation: sourceLocation)
    }
  }
#endif
