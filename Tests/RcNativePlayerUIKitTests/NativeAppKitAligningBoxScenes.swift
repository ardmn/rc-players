#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerTestDocuments

  @testable import RcNativePlayerCore

  /// The ids, sizes and documents the aligning box tests share.
  enum BoxScene {
    static let container = WrapperScene.parent
    static let box = 30
    static let child = 31
    static let sibling = 32
    static let secondBox = 40
    static let secondChild = 41
    /// The first of a chain of boxes, one inside another.
    static let firstNestedBox = 300
    static let containerSide = WrapperScene.parentSide
    /// Even remainders beside the child, so that the middle is a whole point.
    static let boxSize = CGSize(width: 64, height: 50)
    static let childSize = CGSize(width: 30, height: 20)
    static let siblingWidth: Float = 20
    /// Where a box of `boxSize` puts its child in the middle: `(self - child) / 2`.
    static let centredChildOrigin = CGPoint(
      x: (boxSize.width - childSize.width) / 2, y: (boxSize.height - childSize.height) / 2)
    static let insets = BoxInsets(left: 4, top: 6, right: 8, bottom: 10)

    static func size(_ size: CGSize) -> WrapperModifier {
      .size(width: Float(size.width), height: Float(size.height))
    }

    /// A box that only sizes, pads and aligns.
    static func aligning(
      _ componentID: Int, _ alignment: BoxAlignment, _ modifiers: [WrapperModifier],
      _ items: [WrapperItem]
    ) -> WrapperItem {
      .node(.alignedBox(alignment), componentID: componentID, modifiers, items)
    }

    /// `aligning` of `boxSize`.
    static func aligning(
      _ alignment: BoxAlignment = .center, around items: [WrapperItem]
    ) -> WrapperItem {
      aligning(box, alignment, [size(boxSize)], items)
    }

    /// A red clickable child that every kind of box places.
    static func painted(
      _ componentID: Int = child, _ color: WrapperColor = .red, size: CGSize = childSize,
      movedBy offset: CGPoint = .zero, _ modifiers: [WrapperModifier] = []
    ) -> WrapperItem {
      // Before the click, which stays where the chain has it.
      let moved: [WrapperModifier] =
        offset == .zero ? [] : [.offset(x: Float(offset.x), y: Float(offset.y))]
      return .node(
        .box, componentID: componentID,
        moved + [self.size(size), .background(color), .click(action: componentID)] + modifiers)
    }

    /// A clickable container with a view of its own in every version of the player.
    static func inContainer(
      _ kind: WrapperKind, _ modifiers: [WrapperModifier], _ items: [WrapperItem]
    ) -> WrapperItem {
      .node(
        kind, componentID: container,
        [
          .size(width: containerSide, height: containerSide), .background(.gray),
          .click(action: container),
        ] + modifiers, items)
    }

    static func inContainer(_ items: [WrapperItem]) -> WrapperItem {
      inContainer(.box, [], items)
    }

    /// `depth` boxes, one inside another, each with `modifiers`, around `items`.
    static func nested(
      depth: Int, _ alignment: BoxAlignment, _ modifiers: [WrapperModifier],
      _ items: [WrapperItem]
    ) -> WrapperItem {
      (1..<depth).reduce(aligning(firstNestedBox, alignment, modifiers, items)) { inner, level in
        aligning(firstNestedBox + level, alignment, modifiers, [inner])
      }
    }

    static func input(_ componentID: Int) -> WrapperItem {
      .node(.textInput, componentID: componentID, [size(childSize)])
    }
  }

  extension WrapperModifier {
    /// Moves nothing and draws nothing, yet is no size, so its box keeps its view: AndroidX adds
    /// it to the place of the content (`OffsetModifierOperation.java`).
    static let keepsTheView = WrapperModifier.offset(x: 0, y: 0)

    fileprivate var onlySizes: Bool {
      switch self {
      case .size, .boundWidth, .padding: true
      case .operation(let operation): operation.onlySizes
      default: false
      }
    }
  }

  extension WrapperItem {
    /// How many of the items stand in a box: a sole bare wrapper stands for its own items.
    fileprivate static func countStanding(_ items: [WrapperItem]) -> Int {
      guard items.count == 1, case .content(_, let modifiers, let inner) = items[0],
        modifiers.isEmpty
      else { return items.count }
      return countStanding(inner)
    }

    /// The boxes that only size and have at most one child to move: these have no view.
    var leftOutBoxIDs: [Int] {
      switch self {
      case .content(_, _, let items): items.flatMap(\.leftOutBoxIDs)
      case .node(let kind, let componentID, let modifiers, let items):
        (kind.isBox && modifiers.allSatisfy(\.onlySizes) && Self.countStanding(items) <= 1
          ? [componentID] : []) + items.flatMap(\.leftOutBoxIDs)
      }
    }

    /// The boxes whose every operation is a size or a padding.
    var sizingBoxIDs: [Int] {
      switch self {
      case .content(_, _, let items): items.flatMap(\.sizingBoxIDs)
      case .node(let kind, let componentID, let modifiers, let items):
        (kind.isBox && modifiers.allSatisfy(\.onlySizes) ? [componentID] : [])
          + items.flatMap(\.sizingBoxIDs)
      }
    }

    fileprivate var withEveryBoxKept: WrapperItem {
      switch self {
      case .content(let wrapperID, let modifiers, let items):
        .content(wrapperID: wrapperID, modifiers, items.map(\.withEveryBoxKept))
      case .node(let kind, let componentID, let modifiers, let items):
        .node(
          kind, componentID: componentID,
          kind.isBox && modifiers.allSatisfy(\.onlySizes)
            ? modifiers + [.keepsTheView] : modifiers,
          items.map(\.withEveryBoxKept))
      }
    }
  }

  extension WrapperKind {
    fileprivate var isBox: Bool {
      switch self {
      case .box, .cornerBox, .alignedBox: true
      default: false
      }
    }
  }

  extension WrapperDocument {
    /// The same document, in which every box that only sizes has an offset of 0 too.
    var withEveryBoxKept: WrapperDocument {
      var document = self
      document.items = items.map(\.withEveryBoxKept)
      return document
    }

    var sizingBoxIDs: Set<Int> { Set(items.flatMap(\.sizingBoxIDs)) }
    var leftOutBoxIDs: Set<Int> { Set(items.flatMap(\.leftOutBoxIDs)) }
  }
#endif
