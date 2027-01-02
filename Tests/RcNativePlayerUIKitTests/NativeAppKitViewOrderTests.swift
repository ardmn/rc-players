#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// The order of the player's views: a parent before what is inside it, siblings as the document
  /// has them.
  @MainActor @Suite(RemovesWrapperPlayers()) struct NativeAppKitViewOrderTests {
    nonisolated private static let farDeeperThanAScreen = 30
    nonisolated private static let nestingLevels = [1, 2, farDeeperThanAScreen]

    /// A component with views of its own beside its children.
    enum Holder: CaseIterable {
      case canvas, boxWithDrawing, imageWithDrawing, textWithDrawing, textInputWithDrawing

      private static let componentID = 250
      private static let firstChildID = 300
      private static let secondChildID = 400

      private var kind: WrapperKind {
        switch self {
        case .canvas: .canvas(draws: true)
        case .boxWithDrawing: .box
        case .imageWithDrawing: .image
        case .textWithDrawing: .text
        case .textInputWithDrawing: .textInput
        }
      }

      @MainActor func open() throws -> BuiltTree {
        let side = WrapperScene.parentSide
        let size = WrapperModifier.size(width: side, height: side)
        let children = [Self.firstChildID, Self.secondChildID].map {
          NestedTexts(levels: 1, firstID: $0).item
        }
        let modifiers = self == .canvas ? [size] : [size, .draw(side: WrapperScene.inset)]
        return try .opening(
          WrapperDocument(
            items: [.node(kind, componentID: Self.componentID, modifiers, children)]))
      }
    }

    /// `addSubview` works through the whole subtree of the view it adds.
    @Test(arguments: nestingLevels)
    func everyViewIsAddedBeforeItIsFilled(levels: Int) {
      final class NotingView: NSView {
        let inside: [NotingView]
        private(set) var subviewCountsOfAddedViews: [Int] = []

        init(levels: Int) {
          inside = levels == 0 ? [] : [NotingView(levels: levels - 1), NotingView(levels: 0)]
          super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { nil }

        override func didAddSubview(_ subview: NSView) {
          subviewCountsOfAddedViews.append(subview.subviews.count)
        }

        var nested: [NotingView] { [self] + inside.flatMap(\.nested) }
      }
      let top = NotingView(levels: levels)

      top.addFromTheTopDown(top.inside) { child in
        #expect(child.superview != nil)
        return child.inside
      }

      for view in top.nested {
        #expect(view.subviews == view.inside)
        #expect(view.subviewCountsOfAddedViews == view.inside.map { _ in 0 })
      }
    }

    @Test(arguments: TreeOccasion.allCases, nestingLevels)
    func siblingsStandInTheOrderOfTheDocument(occasion: TreeOccasion, levels: Int) throws {
      let tree = try occasion.build(levels: levels)

      #expect(ViewOutline.of(tree.root) == tree.expectedOutline)
    }

    @Test func aPressThatReplacesChildrenKeepsTheViewsAroundThem() throws {
      typealias Scene = StartedDrawingDocument
      let nested = NestedTexts(levels: 1, firstID: 300)
      let player = try WrapperPlayer(Scene.document(boxAround: nested.item))
      func views(_ componentIDs: [Int]) throws -> [NSView] {
        try componentIDs.map { try #require(player.newestTree.componentView(withID: $0)) }
      }
      let around = [Scene.column, Scene.button, Scene.lastText]
      let (keptBefore, replacedBefore) = (try views(around), try views([Scene.drawingBox]))

      try player.press(component: Scene.button)

      #expect(zip(try views(around), keptBefore).allSatisfy { $0 === $1 })
      #expect(zip(try views([Scene.drawingBox]), replacedBefore).allSatisfy { $0 !== $1 })
    }

    /// A field that leaves the window commits what is being composed in it, and the player shows the
    /// new text at once, while it is still at the press.
    @Test func aPressThatReplacesAFieldInUseLeavesOneField() throws {
      typealias Scene = StartedDrawingDocument
      let inputID = 300
      let player = try WrapperPlayer(
        Scene.document(boxAround: .node(.textInput, componentID: inputID)))
      func inputView() throws -> NativeMacInputView {
        let component = try #require(player.newestTree.componentView(withID: inputID))
        return try #require(component.subviews.compactMap { $0 as? NativeMacInputView }.first)
      }
      func field(of input: NativeMacInputView) throws -> NSTextField {
        try #require(
          input.arrangedSubviews.compactMap { $0 as? NSTextField }.first { $0.isEditable })
      }
      let composed = "ni"
      let replacedInput = try inputView()
      let usedField = try field(of: replacedInput)
      let window = try #require(player.window)
      #expect(window.makeFirstResponder(usedField))
      let editor = try #require(usedField.currentEditor() as? NSTextView)
      editor.setMarkedText(
        composed, selectedRange: NSRange(location: composed.utf16.count, length: 0),
        replacementRange: NSRange(location: NSNotFound, length: 0))
      try #require(editor.hasMarkedText())

      try player.press(component: Scene.button)

      #expect(replacedInput.window == nil)
      #expect(player.viewCount(of: Scene.drawingBox) == 1)
      #expect(player.viewCount(of: inputID) == 1)
      #expect(try field(of: inputView()).stringValue == composed)
    }

    @Test(arguments: Holder.allCases)
    func aComponentsOwnViewsStandBelowItsChildren(holder: Holder) throws {
      let tree = try holder.open()

      #expect(ViewOutline.of(tree.root) == tree.expectedOutline)
    }
  }
#endif
