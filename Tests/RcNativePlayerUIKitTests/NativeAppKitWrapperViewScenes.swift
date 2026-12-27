#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import Foundation
  import RcNativePlayerTestDocuments

  @testable import RcNativePlayerCore

  /// The ids and documents the wrapper view tests share.
  enum WrapperScene {
    static let parent = 3
    static let first = 10
    static let second = 11
    static let third = 12
    static let state = 13
    static let toggle = 90
    static let restore = 91
    static let wrapper = 203
    static let innerWrapper = 204
    static let secondWrapper = 205
    /// AndroidX writes this id on a content wrapper it has no id for.
    static let repeatedID = -1
    static let parentSide: Float = 80
    static let childSide: Float = 30
    static let inset: Float = 8
    static let buttonSide: Float = 20
    /// Both axes of a button's origin: clear of the parent and inside the document.
    static let buttonCorner: Float = 100
    /// The last measure version before compositional layout, and compositional layout.
    static let measureVersions = [
      NativeSwiftMeasureVersion.enforceConstraints, NativeSwiftMeasureVersion.compositional,
    ]
    /// Deeper than one wrapper inside another.
    static let deepNesting = 5
    /// The middle of a child at the top left corner.
    static let childMiddle = CGPoint(x: Int(childSide) / 2, y: Int(childSide) / 2)

    static func box(
      _ componentID: Int, _ color: WrapperColor = .red, side: Float = childSide,
      _ modifiers: [WrapperModifier] = []
    ) -> WrapperItem {
      .node(
        .box, componentID: componentID,
        [.size(width: side, height: side), .background(color), .click(action: componentID)]
          + modifiers)
    }

    static func box(_ componentID: Int, _ modifiers: [WrapperModifier]) -> WrapperItem {
      box(componentID, .red, side: childSide, modifiers)
    }

    /// A clickable box whose click moves with its offset of `-distance` on both axes.
    static func childMovedBack(by distance: Float) -> WrapperItem {
      .node(
        .box, componentID: first,
        [
          .size(width: childSide, height: childSide), .background(.red),
          .offset(x: -distance, y: -distance), .click(action: first),
        ])
    }

    static func parentNode(
      _ kind: WrapperKind = .box, _ modifiers: [WrapperModifier] = [], _ items: [WrapperItem]
    ) -> WrapperItem {
      .node(
        kind, componentID: parent, [.size(width: parentSide, height: parentSide)] + modifiers, items
      )
    }

    static func parentNode(_ items: [WrapperItem]) -> WrapperItem {
      parentNode(.box, [], items)
    }

    static func wrapped(
      _ items: [WrapperItem], _ modifiers: [WrapperModifier] = [], wrapperID: Int = wrapper
    ) -> WrapperItem {
      .content(wrapperID: wrapperID, modifiers, items)
    }

    /// `depth` bare wrappers, one inside another, around `items`.
    static func nested(depth: Int, _ items: [WrapperItem]) -> WrapperItem {
      (1..<depth).reduce(wrapped(items, wrapperID: wrapper + depth - 1)) { inner, level in
        wrapped([inner], wrapperID: wrapper + depth - 1 - level)
      }
    }

    /// A button, away from the parent, that writes `write` when clicked.
    static func button(_ componentID: Int, _ write: ClickWrite) -> WrapperItem {
      .node(
        .box, componentID: componentID,
        [
          .size(width: buttonSide, height: buttonSide),
          .offset(x: buttonCorner, y: buttonCorner),
          .click(action: componentID, write: write),
        ])
    }

    /// `items` beside a button that writes `write` and one that writes `back`.
    static func document(
      _ items: [WrapperItem], write: ClickWrite, back: ClickWrite,
      measureVersion: Int = NativeSwiftMeasureVersion.compositional
    ) -> WrapperDocument {
      WrapperDocument(
        items: items + [button(toggle, write), button(restore, back)],
        measureVersion: measureVersion)
    }

    static func visibility(_ visibilityValue: Int) -> ClickWrite {
      .integer(variable: WrapperVariables.firstVisibility, newValue: visibilityValue)
    }

    static var hiding: (ClickWrite, ClickWrite) {
      (visibility(NativeSwiftVisibility.gone), visibility(NativeSwiftVisibility.visible))
    }

    static var switchingState: (ClickWrite, ClickWrite) {
      (
        .integer(variable: WrapperVariables.stateIndex, newValue: 1),
        .integer(variable: WrapperVariables.stateIndex, newValue: 0)
      )
    }

    /// Two overlapping clickable boxes in one bare wrapper.
    static var overlappingChildren: [WrapperItem] {
      [box(first, .red), box(second, .blue, side: childSide / 2)]
    }
  }
#endif
