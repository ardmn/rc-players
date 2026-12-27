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
    /// The middle of a child at the top left corner.
    static let childMiddle = CGPoint(x: Int(childSide) / 2, y: Int(childSide) / 2)

    static func box(
      _ id: Int, _ color: WrapperColor = .red, side: Float = childSide,
      _ modifiers: [WrapperModifier] = []
    ) -> WrapperItem {
      .node(
        .box, id: id,
        [.size(width: side, height: side), .background(color), .click(action: id)] + modifiers)
    }

    static func box(_ id: Int, _ modifiers: [WrapperModifier]) -> WrapperItem {
      box(id, .red, side: childSide, modifiers)
    }

    /// A clickable box whose click moves with its offset of `-distance` on both axes.
    static func childMovedBack(by distance: Float) -> WrapperItem {
      .node(
        .box, id: first,
        [
          .size(width: childSide, height: childSide), .background(.red),
          .offset(x: -distance, y: -distance), .click(action: first),
        ])
    }

    static func parentNode(
      _ kind: WrapperKind = .box, _ modifiers: [WrapperModifier] = [], _ items: [WrapperItem]
    ) -> WrapperItem {
      .node(
        kind, id: parent, [.size(width: parentSide, height: parentSide)] + modifiers, items)
    }

    static func parentNode(_ items: [WrapperItem]) -> WrapperItem {
      parentNode(.box, [], items)
    }

    static func wrapped(
      _ items: [WrapperItem], _ modifiers: [WrapperModifier] = [], id: Int = wrapper
    ) -> WrapperItem {
      .content(id: id, modifiers, items)
    }

    /// `depth` bare wrappers, one inside another, around `items`.
    static func nested(depth: Int, _ items: [WrapperItem]) -> WrapperItem {
      (1..<depth).reduce(wrapped(items, id: wrapper + depth - 1)) { inner, level in
        wrapped([inner], id: wrapper + depth - 1 - level)
      }
    }

    /// A button, away from the parent, that writes `write` when clicked.
    static func button(_ id: Int, _ write: ClickWrite) -> WrapperItem {
      let (side, corner): (Float, Float) = (20, 100)
      return .node(
        .box, id: id,
        [
          .size(width: side, height: side), .offset(x: corner, y: corner),
          .click(action: id, write: write),
        ])
    }

    /// `items` beside a button that writes `write` and one that writes `back`.
    static func document(
      _ items: [WrapperItem], write: ClickWrite, back: ClickWrite, measureVersion: Int = 5
    ) -> WrapperDocument {
      WrapperDocument(
        items: items + [button(toggle, write), button(restore, back)],
        measureVersion: measureVersion)
    }

    static func visibility(_ value: Int) -> ClickWrite {
      .integer(variable: WrapperVariables.firstVisibility, value: value)
    }

    static var hiding: (ClickWrite, ClickWrite) {
      (visibility(NativeSwiftVisibility.gone), visibility(NativeSwiftVisibility.visible))
    }

    static var switchingState: (ClickWrite, ClickWrite) {
      (
        .integer(variable: WrapperVariables.stateIndex, value: 1),
        .integer(variable: WrapperVariables.stateIndex, value: 0)
      )
    }

    /// Two overlapping clickable boxes in one bare wrapper.
    static var overlappingChildren: [WrapperItem] {
      [box(first, .red), box(second, .blue, side: childSide / 2)]
    }
  }
#endif
