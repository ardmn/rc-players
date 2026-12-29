#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// `addSubview` works through the whole subtree of the view it adds, so the player adds each view
  /// of a new tree while it is still empty. Only the top one comes filled.
  @MainActor @Suite(RemovesWrapperPlayers()) struct NativeAppKitViewOrderTests {
    /// One level, one inside another, and far deeper than both.
    nonisolated private static let nestingLevels = [1, 2, 30]

    /// A component with views of its own beside its children.
    enum Holder: CaseIterable {
      case canvas, boxWithDrawing, imageWithDrawing, textWithDrawing, textInputWithDrawing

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
        let (holderID, firstChildID, secondChildID) = (250, 300, 400)
        let side = WrapperScene.parentSide
        let size = WrapperModifier.size(width: side, height: side)
        let children = [firstChildID, secondChildID].map {
          NestedTexts(levels: 1, firstID: $0).item
        }
        let modifiers = self == .canvas ? [size] : [size, .draw(side: WrapperScene.inset)]
        return try .opening(
          WrapperDocument(
            items: [.node(kind, componentID: holderID, modifiers, children)]))
      }
    }

    @Test(arguments: TreeOccasion.allCases, nestingLevels)
    func everyViewInsideANewTreeIsAddedEmpty(occasion: TreeOccasion, levels: Int) throws {
      let tree = try occasion.build(levels: levels)

      #expect(tree.componentsAddedUnnoticed == [])
      #expect(tree.filledViewsAddedInside == [])
    }

    @Test(arguments: Holder.allCases)
    func aComponentWithViewsOfItsOwnIsAddedEmpty(holder: Holder) throws {
      let tree = try holder.open()

      #expect(tree.componentsAddedUnnoticed == [])
      #expect(tree.filledViewsAddedInside == [])
    }

    @Test(arguments: TreeOccasion.allCases, nestingLevels)
    func siblingsStandInTheOrderOfTheDocument(occasion: TreeOccasion, levels: Int) throws {
      let tree = try occasion.build(levels: levels)

      #expect(ViewOutline.of(tree.root) == tree.expectedOutline)
    }

    @Test(arguments: Holder.allCases)
    func aComponentsOwnViewsStandBelowItsChildren(holder: Holder) throws {
      let tree = try holder.open()

      #expect(ViewOutline.of(tree.root) == tree.expectedOutline)
    }
  }
#endif
