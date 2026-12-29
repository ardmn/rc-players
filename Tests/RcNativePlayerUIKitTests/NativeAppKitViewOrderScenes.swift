#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// Boxes inside each other, each with a text before and after the next box.
  struct NestedTexts {
    private static let idsPerLevel = 3

    let levels: Int
    let firstID: Int

    func boxID(_ level: Int) -> Int { firstID + level * Self.idsPerLevel }
    func textBeforeID(_ level: Int) -> Int { boxID(level) + 1 }
    func textAfterID(_ level: Int) -> Int { boxID(level) + 2 }

    var item: WrapperItem { item(at: 0) }

    private func item(at level: Int) -> WrapperItem {
      let inner = level + 1 < levels ? [item(at: level + 1)] : []
      return .node(
        .box, componentID: boxID(level), [],
        [.node(.text, componentID: textBeforeID(level))] + inner
          + [.node(.text, componentID: textAfterID(level))])
    }
  }

  /// The views of the player as lines, a parent before its subviews, each level indented.
  @MainActor enum ViewOutline {
    static let (textInput, canvas, label, picture) = ("text input", "canvas", "label", "picture")

    static func component(_ componentID: Int) -> String {
      nativeComponentAccessibilityIdentifier(componentID: componentID)
    }

    static func isComponent(_ view: NSView) -> Bool {
      let anyID = 0
      return view.accessibilityIdentifier().hasPrefix(component(anyID).dropLast())
    }

    static func indented(_ lines: [String]) -> [String] { lines.map { "  " + $0 } }

    static func of(_ view: NSView) -> [String] {
      switch view {
      case is NativeMacInputView: [textInput]
      case is NativeMacCanvasView: [canvas]
      case is NSImageView: [picture]
      case is NSTextField: [label]
      default: [view.accessibilityIdentifier()] + indented(view.subviews.flatMap { of($0) })
      }
    }

    /// What the document asks for: a component's own views, then its children in their order.
    static func expected(_ item: WrapperItem) -> [String] {
      switch item {
      case .content(_, _, let items): return items.flatMap { expected($0) }
      case .node(let kind, let componentID, let modifiers, let items):
        let drawing = modifiers.contains { if case .draw = $0 { true } else { false } }
        let ownCanvas = drawing ? [canvas] : []
        let ownViews =
          switch kind {
          case .textInput: [textInput] + ownCanvas
          case .text: ownCanvas + [label]
          case .image: ownCanvas + [picture]
          case .canvas:
            [component(componentID + NativeTestWire.contentIDOffset)] + indented([canvas])
          default: ownCanvas
          }
        return [component(componentID)] + indented(ownViews + items.flatMap { expected($0) })
      }
    }

    static func expected(root items: [WrapperItem]) -> [String] {
      [component(NativeTestWire.rootComponentID)] + indented(items.flatMap { expected($0) })
    }
  }

  /// A tree the player has just put together, or put new parts into.
  @MainActor struct BuiltTree {
    let root: NSView
    let additions: ViewAdditions
    /// The views that were there before, which may take a new tree already filled.
    var standing: [NSView] = []
    let expectedOutline: [String]
    /// Components whose views had to be made.
    let newComponentIDs: [Int]

    var filledViewsAddedInside: [String] {
      additions.all
        .filter { addition in
          addition.isOfAFilledView && !standing.contains { $0 === addition.parent }
        }
        .map { "\(ViewOutline.of($0.view)[0]) had \($0.subviewCount) subviews" }
    }

    /// New components whose adding was not noted: the check above would say nothing about them.
    var componentsAddedUnnoticed: [Int] {
      let noted = Set(additions.all.map { $0.view.accessibilityIdentifier() })
      return newComponentIDs.filter { !noted.contains(ViewOutline.component($0)) }
    }
  }

  /// When the player puts a tree together.
  enum TreeOccasion: CaseIterable {
    case opening, anotherDocument, changeOfStateLayoutBranch, pressThatReplacesChildren

    private static let shown = 300
    private static let other = 400

    @MainActor func build(levels: Int) throws -> BuiltTree {
      let shown = NestedTexts(levels: levels, firstID: Self.shown).item
      let other = NestedTexts(levels: levels, firstID: Self.other).item
      return switch self {
      case .opening: try .opening(WrapperDocument(items: [shown]))
      case .anotherDocument:
        try .loading(WrapperDocument(items: [other]), after: WrapperDocument(items: [shown]))
      case .changeOfStateLayoutBranch: try .changingBranch(from: shown, to: other)
      case .pressThatReplacesChildren:
        try .replacingChildren(with: NestedTexts(levels: levels, firstID: Self.shown))
      }
    }
  }

  extension BuiltTree {
    static func opening(_ document: WrapperDocument) throws -> BuiltTree {
      let (player, additions) = try ViewAdditions.recorded { try WrapperPlayer(document) }
      return BuiltTree(
        root: player.newestTree, additions: additions,
        expectedOutline: ViewOutline.expected(root: document.items),
        newComponentIDs: document.componentIDs)
    }

    fileprivate static func loading(
      _ document: WrapperDocument, after first: WrapperDocument
    ) throws -> BuiltTree {
      let host = NativeMacRepresentableHost()
      host.load(data: first.wireData, policy: .compatible, executionLimits: .init())

      let (_, additions) = try ViewAdditions.recorded {
        host.load(data: document.wireData, policy: .compatible, executionLimits: .init())
      }

      let player = try #require(host.subviews.last)
      return BuiltTree(
        root: try #require(player.subviews.last), additions: additions,
        expectedOutline: ViewOutline.expected(root: document.items),
        newComponentIDs: document.componentIDs)
    }

    fileprivate static func changingBranch(
      from shown: WrapperItem, to other: WrapperItem
    ) throws -> BuiltTree {
      let (write, back) = WrapperScene.switchingState
      let state = WrapperItem.node(
        .state, componentID: WrapperScene.state, [], [shown, other])
      let document = WrapperScene.document([state], write: write, back: back)
      let player = try WrapperPlayer(document)

      let (_, additions) = try ViewAdditions.recorded {
        try player.press(component: WrapperScene.toggle)
      }

      return BuiltTree(
        root: player.newestTree, additions: additions,
        expectedOutline: ViewOutline.expected(root: document.items),
        newComponentIDs: other.componentIDs)
    }

    fileprivate static func replacingChildren(with nested: NestedTexts) throws -> BuiltTree {
      let player = try NativeAppKitWindowController.makeView(
        data: StartedDrawingDocument.data(nested))
      player.frame = NSRect(x: 0, y: 0, width: WrapperDocument.side, height: WrapperDocument.side)
      player.layoutSubtreeIfNeeded()
      let button = try #require(
        (player.accessibilityChildren() ?? []).compactMap { $0 as? any NSAccessibilityProtocol }
          .first { $0.accessibilityLabel() == WrapperTexts.label })
      let standing = player.withDescendants

      let (isPressed, additions) = try ViewAdditions.recorded {
        let isPressed = button.accessibilityPerformPress()
        player.needsLayout = true
        player.layoutSubtreeIfNeeded()
        return isPressed
      }

      try #require(isPressed)
      return BuiltTree(
        root: try #require(player.subviews.last), additions: additions, standing: standing,
        expectedOutline: ViewOutline.expected(root: StartedDrawingDocument.itemsOnceDrawn(nested)),
        newComponentIDs: nested.item.componentIDs)
    }
  }

  extension NSView {
    fileprivate var withDescendants: [NSView] { [self] + subviews.flatMap(\.withDescendants) }
  }
#endif
