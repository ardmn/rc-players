import Foundation
import RcNativePlayerTestDocuments

@testable import RcNativePlayerCore

/// The modifiers, colours and shapes generated modifier-chain documents are written with.
enum ModifierChainDocument {
  /// Added to a component's id to give its content wrapper an id no other component has.
  static let contentIDOffset = 100
  /// Added to a canvas's content wrapper id to give its drawing wrapper an id.
  static let canvasDrawingIDOffset = 1
  /// The containers a component with a content wrapper closes: itself and the wrapper.
  static let wrappedComponentContainers = 2

  /// An opaque color a decoration or a child paints, as red, green and blue channels.
  enum Color {
    case red, blue, green, cyan, magenta, yellow, white

    var channels: [Float] {
      switch self {
      case .red: [1, 0, 0]
      case .blue: [0, 0, 1]
      case .green: [0, 1, 0]
      case .cyan: [0, 1, 1]
      case .magenta: [1, 0, 1]
      case .yellow: [1, 1, 0]
      case .white: [1, 1, 1]
      }
    }
  }

  /// A border's AndroidX `ShapeType`, with a rounded rectangle's corner radius.
  enum BorderShape {
    case rectangle, circle
    case rounded(Float)
  }

  /// A component modifier, written in wire order.
  enum Modifier {
    case padding(left: Float = 0, top: Float = 0, right: Float = 0, bottom: Float = 0)
    case width(Float)
    case height(Float)
    case background(Color)
    case border(width: Float, Color, shape: BorderShape = .rectangle)
    case roundedClip(radius: Float)
    case asymmetricClip(topStart: Float, topEnd: Float, bottomStart: Float, bottomEnd: Float)
    /// A clip to the box's own bounds: AndroidX `ClipRectModifierOperation`.
    case clipRect

    /// The same padding on every edge.
    static func padding(_ inset: Float) -> Modifier {
      .padding(left: inset, top: inset, right: inset, bottom: inset)
    }
  }
}

extension NativeTestWire {
  /// A box `boxID` with `modifiers`, then the children `content` writes, in a content wrapper
  /// when `wrapsContent` (a leaf has none), placed at `horizontal` and `vertical`
  /// (`NativeSwiftPositioning`).
  func chainBox(
    _ boxID: Int, _ modifiers: [ModifierChainDocument.Modifier], wrapsContent: Bool,
    horizontal: Int, vertical: Int, content: () -> Void
  ) {
    u8(Op.layoutBox).int(boxID).int(Self.noAnimationID).int(horizontal).int(vertical)
    for modifier in modifiers { self.modifier(modifier) }
    if wrapsContent { u8(Op.layoutContent).int(boxID + ModifierChainDocument.contentIDOffset) }
    content()
    end(wrapsContent ? ModifierChainDocument.wrappedComponentContainers : 1)
  }

  /// `BackgroundModifierOperation` and `BorderModifierOperation`: flags, color id and two
  /// reserved words, all 0 for a literal color.
  private static let literalColorHeader = [0, 0, 0, 0]
  /// AndroidX `ShapeType.ROUNDED_RECTANGLE` (`BorderModifierOperation.roundedRectangle` in
  /// RcWireOperations, which this test target does not import):
  /// https://cs.android.com/androidx/platform/frameworks/support/+/eea249910d72:compose/remote/remote-core/src/main/java/androidx/compose/remote/core/operations/layout/modifiers/ShapeType.java;l=28
  private static let roundedRectangleShape = 2

  func modifier(_ modifier: ModifierChainDocument.Modifier) {
    switch modifier {
    case .padding(let left, let top, let right, let bottom):
      u8(Op.modifierPadding).float(left).float(top).float(right).float(bottom)
    case .width(let side):
      u8(Op.modifierWidth).int(NativeSwiftDimensionType.exact).float(side)
    case .height(let side):
      u8(Op.modifierHeight).int(NativeSwiftDimensionType.exact).float(side)
    case .background(let color):
      u8(Op.modifierBackground)
      for headerWord in Self.literalColorHeader { int(headerWord) }
      opaque(color).int(NativeSwiftBackgroundShape.rectangle)
    case .border(let width, let color, let shape):
      let (shapeType, corner): (Int, Float) =
        switch shape {
        case .rectangle: (NativeSwiftBackgroundShape.rectangle, 0)
        case .circle: (NativeSwiftBackgroundShape.circle, 0)
        case .rounded(let radius): (Self.roundedRectangleShape, radius)
        }
      u8(Op.modifierBorder)
      for headerWord in Self.literalColorHeader { int(headerWord) }
      float(width).float(corner)
      opaque(color).int(shapeType)
    case .roundedClip(let radius):
      u8(Op.modifierRoundedClipRect).float(radius).float(radius).float(radius).float(radius)
    case .asymmetricClip(let topStart, let topEnd, let bottomStart, let bottomEnd):
      u8(Op.modifierRoundedClipRect).float(topStart).float(topEnd).float(bottomStart)
        .float(bottomEnd)
    case .clipRect:
      u8(Op.modifierClipRect)
    }
  }

  /// `color`'s channels, then full alpha.
  @discardableResult
  private func opaque(_ color: ModifierChainDocument.Color) -> Self {
    for channel in color.channels { float(channel) }
    return float(1)
  }
}
