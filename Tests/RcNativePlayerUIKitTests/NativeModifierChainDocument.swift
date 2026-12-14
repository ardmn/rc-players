import Foundation
import RcNativePlayerTestDocuments

@testable import RcNativePlayerCore

/// Documents whose box takes the modifiers a test chooses, in wire order, for AndroidX
/// `LayoutComponent.computeModifierDefinedWidth` and `ComponentModifiers.paint` expectations.
enum ModifierChainDocument {
  typealias Op = NativeSwiftWireOpcode

  static let (rowID, paddedBoxID, neighbourID, paddedChildID) = (2, 3, 4, 5)
  /// The float variable a click writes, which gives the clicked component a tap action.
  static let tapCountID = 6
  /// Added to a component's id to give its content wrapper an id no other component has.
  static let contentIDOffset = 100
  /// The row document's width: the row's.
  static let rowWidth: Float = 140
  static let rowHeight: Float = 40
  /// The exact side every box in the row declares.
  static let side: Float = 20
  /// The side of the square document a decorated box is painted in.
  static let canvasSide = 80

  /// An opaque color a decoration or a child paints, as red, green and blue channels.
  enum Color: CaseIterable {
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

  /// A modifier of the padded or decorated box, in wire order.
  enum Modifier {
    case padding(left: Float = 0, top: Float = 0, right: Float = 0, bottom: Float = 0)
    case width(Float)
    case height(Float)
    case weightedWidth
    case minimumWidth(Float)
    case background(Color)
    /// A background reading a colour id the document never defines, so it paints nothing.
    case backgroundOfAnUndefinedColor
    case border(width: Float, Color, shape: BorderShape = .rectangle)
    case roundedClip(radius: Float)
    case asymmetricClip(topLeft: Float, topRight: Float, bottomLeft: Float, bottomRight: Float)
    /// A clip to the box's own bounds: AndroidX `ClipRectModifierOperation`.
    case clipRect
    /// A click that writes `tapCountID`, which makes the component take taps.
    case click
    case offset(x: Float)
    case zIndex(Float)

    /// The same padding on every edge.
    static func padding(_ inset: Float) -> Modifier {
      .padding(left: inset, top: inset, right: inset, bottom: inset)
    }
  }

  /// A document-wide row of the padded box, laid out with `modifiers`, then a `side`-square
  /// neighbour (or a neighbour weighted 1); the padded box holds a child that fills its content.
  static func row(
    positioning: Int, weightedNeighbour: Bool = false, padded modifiers: [Modifier]
  ) -> Data {
    let wire = NativeTestWire()
    wire.header(width: Int(rowWidth), height: Int(rowHeight))
    wire.beginRoot()
    wire.u8(Op.layoutRow).int(rowID).int(NativeTestWire.noAnimationID).int(positioning)
      .int(NativeSwiftPositioning.top).float(0)
    wire.u8(Op.modifierWidth).int(NativeSwiftDimensionType.fill).float(.nan)
    wire.u8(Op.layoutContent).int(rowID + contentIDOffset)
    wire.box(paddedBoxID, modifiers) { wire.fillingBox(paddedChildID) }
    let neighbourWidth: Modifier = weightedNeighbour ? .weightedWidth : .width(side)
    wire.box(neighbourID, [neighbourWidth, .height(side)])
    wire.end(3)
    return wire.data
  }

  /// A box whose paddings cancel out in its insets, `outsideLeft` of it written before the width.
  static func cancellingPaddings(outsideLeft: Float) -> Data {
    row(
      positioning: NativeSwiftPositioning.start,
      padded: [
        .padding(left: outsideLeft), .width(side), .height(side), .padding(left: -outsideLeft),
      ])
  }

  /// The padding before a rounded clip, in a box whose clickable child is offset past the clip's
  /// right edge, across the padding and out of the box.
  static let clipInset = side / 2
  static let childOffset = clipInset * 3 / 2
  static var childOverflowingAnInsetClip: Data {
    decorated(
      [.padding(clipInset), .roundedClip(radius: 2), .width(side), .height(side)],
      child: (side: side, color: .blue), childModifiers: [.offset(x: childOffset), .click])
  }
  /// Points on that child, 2 points from each edge: inside the clip, in the padding past the clip
  /// (which still takes touches), and past the box.
  static let insideInsetClip = CGPoint(
    x: CGFloat(clipInset + side - 2), y: CGFloat(clipInset + side / 2))
  static let pastInsetClip = CGPoint(
    x: CGFloat(clipInset + side + 2), y: CGFloat(clipInset + side / 2))
  static let pastTheBox = CGPoint(
    x: CGFloat(clipInset * 2 + side + 2), y: CGFloat(clipInset + side / 2))

  /// The float variables a vertical scroll writes: its position, its maximum and its notch.
  static let (scrollPositionID, scrollMaximumID, scrollNotchID) = (7, 8, 9)

  /// A `side`-square vertically scrolled box, with a red background when `background`, holding a
  /// clickable `side`-square child offset by `side`, entirely past the box.
  static func scrolledBoxWithChildPastIt(background: Bool) -> Data {
    let wire = NativeTestWire()
    wire.header(width: canvasSide, height: canvasSide)
    for variableID in [tapCountID, scrollPositionID, scrollMaximumID, scrollNotchID] {
      wire.u8(Op.dataFloat).int(variableID).float(0)
    }
    wire.beginRoot()
    wire.u8(Op.layoutBox).int(paddedBoxID).int(NativeTestWire.noAnimationID)
      .int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.top)
    wire.u8(Op.modifierScroll).int(NativeSwiftScrollDirection.vertical.rawValue)
      .int(NativeTestWire.reference(scrollPositionID))
      .int(NativeTestWire.reference(scrollMaximumID))
      .int(NativeTestWire.reference(scrollNotchID))
    wire.u8(Op.containerEnd)
    let sizeModifiers: [Modifier] = [.width(side), .height(side)]
    for modifier in (background ? [.background(.red)] : []) + sizeModifiers {
      wire.modifier(modifier)
    }
    wire.u8(Op.layoutContent).int(paddedBoxID + contentIDOffset)
    wire.box(paddedChildID, [.width(side), .height(side), .offset(x: side), .click])
    wire.end(3)
    return wire.data
  }
  /// A point on that child, half a side past the box.
  static let onTheChildPastTheScrolledBox = CGPoint(x: CGFloat(side * 3 / 2), y: CGFloat(side / 2))

  /// A `canvasSide`-square document of `count` `side`-square boxes, each laid out with `modifiers`
  /// and holding the next in its content.
  static func nestedBoxes(_ modifiers: [Modifier], count: Int) -> Data {
    let wire = NativeTestWire()
    wire.header(width: canvasSide, height: canvasSide)
    wire.beginRoot()
    func box(_ level: Int) {
      wire.box(paddedBoxID + level, modifiers + [.width(side), .height(side)]) {
        if level + 1 < count { box(level + 1) }
      }
    }
    box(0)
    wire.end()
    return wire.data
  }

  /// A `canvasSide`-square document with the box `paddedBoxID` at its top left, laid out with
  /// `modifiers`; with `child`, the box's content starts with a square child of that side and
  /// color.
  static func decorated(
    _ modifiers: [Modifier], child: (side: Float, color: Color)? = nil,
    childModifiers: [Modifier] = [], childInContentWrapper: Bool = true
  ) -> Data {
    let wire = NativeTestWire()
    wire.header(width: canvasSide, height: canvasSide)
    wire.u8(Op.dataFloat).int(tapCountID).float(0)
    wire.beginRoot()
    wire.box(paddedBoxID, modifiers, wrapsContent: childInContentWrapper) {
      if let child {
        wire.box(
          paddedChildID,
          [.width(child.side), .height(child.side), .background(child.color)] + childModifiers)
      }
    }
    wire.end()
    return wire.data
  }

  static let backingDimensionLimit: Double = 128
  static let excessiveCanvasOutset: Float = 70
  static let canvasOutsetThatFitsWithoutTheBox: Float = 60
  static let oversizedBackingOutsets = [
    canvasWithHorizontalOutsets(excessiveCanvasOutset, clip: false, wrapsDrawing: false),
    canvasWithHorizontalOutsets(excessiveCanvasOutset, clip: false),
    canvasWithHorizontalOutsets(excessiveCanvasOutset, clip: true),
    maskWithOversizedOutsets(),
  ]

  /// The box and its padding grow the canvas backing, with an optional mask at the same inset.
  static func canvasWithHorizontalOutsets(
    _ outset: Float, clip: Bool, wrapsDrawing: Bool = true
  ) -> Data {
    let padding = Modifier.padding(left: -outset, right: -outset)
    var modifiers: [Modifier] = [.width(side), .height(side), padding]
    if clip { modifiers.append(.clipRect) }
    return canvas(modifiers: modifiers, wrapsDrawing: wrapsDrawing)
  }

  static func layoutOnlyCanvasWithHorizontalOutsets() -> Data {
    let padding = Modifier.padding(left: -excessiveCanvasOutset, right: -excessiveCanvasOutset)
    return canvas(
      modifiers: [.width(side), .height(side), .background(.red), padding],
      wrapsDrawing: false, draws: false)
  }

  static let leadingCanvasPadding: Float = 8
  private static let trailingCanvasPadding = Float(canvasSide)
  private static let canvasMarkSize: Float = 10

  static func canvasWithPaddingLargerThanItsSize(wrapsDrawing: Bool) -> Data {
    let padding = Modifier.padding(
      left: leadingCanvasPadding, top: leadingCanvasPadding,
      right: trailingCanvasPadding, bottom: trailingCanvasPadding)
    return canvas(modifiers: [.width(side), .height(side), padding], wrapsDrawing: wrapsDrawing)
  }

  /// A regular component can also grow a clip mask without owning drawing commands.
  static func maskWithOversizedOutsets() -> Data {
    let padding = Modifier.padding(top: -excessiveCanvasOutset, bottom: -excessiveCanvasOutset)
    return decorated([.width(side), .height(side), padding, .clipRect], child: (side, .blue))
  }

  /// The AndroidX differential canvas fixture, with its blue rectangle at the local origin.
  static func clippedCanvas(
    paddings: [Modifier], wrapsDrawing: Bool, clipFirst: Bool = false
  ) -> Data {
    let canvasSize: Float = 40
    let clipping = clipFirst ? [.clipRect] + paddings : paddings + [.clipRect]
    return canvas(
      modifiers: clipping + [.width(canvasSize), .height(canvasSize)],
      wrapsDrawing: wrapsDrawing, left: clipFirst ? -4 : 0)
  }

  private static func canvas(
    modifiers: [Modifier], wrapsDrawing: Bool, left: Float = 0, draws: Bool = true
  ) -> Data {
    let canvasID = paddedBoxID
    let blueARGB = 0xff00_00ff
    let wire = NativeTestWire()
    wire.header(width: canvasSide, height: canvasSide)
    wire.beginRoot()
    wire.u8(Op.layoutCanvas).int(canvasID).int(NativeTestWire.noAnimationID)
    for modifier in modifiers { wire.modifier(modifier) }
    let contentID = canvasID + contentIDOffset
    wire.u8(Op.layoutContent).int(contentID)
    if wrapsDrawing { wire.u8(Op.layoutCanvasContent).int(contentID + 1) }
    if draws {
      wire.u8(Op.paintValues).int(2).int(NativeSwiftPaintCommand.color).int(blueARGB)
      wire.u8(Op.drawRect).float(left).float(0).float(left + canvasMarkSize).float(canvasMarkSize)
    }
    wire.end(wrapsDrawing ? 4 : 3)
    return wire.data
  }
}

extension NativeTestWire {
  /// A box `boxID` with `modifiers`, then its children, which `content` writes in a content
  /// wrapper or, as AndroidX `LayoutComponent.inflate` also reads them, straight in the box; the
  /// children are placed at `horizontal` and `vertical` (`NativeSwiftPositioning`).
  func box(
    _ boxID: Int, _ modifiers: [ModifierChainDocument.Modifier], wrapsContent: Bool = true,
    horizontal: Int = NativeSwiftPositioning.start, vertical: Int = NativeSwiftPositioning.top,
    content: () -> Void = {}
  ) {
    u8(Op.layoutBox).int(boxID).int(Self.noAnimationID).int(horizontal).int(vertical)
    for modifier in modifiers { self.modifier(modifier) }
    if wrapsContent { u8(Op.layoutContent).int(boxID + ModifierChainDocument.contentIDOffset) }
    content()
    end(wrapsContent ? 2 : 1)
  }

  /// A box `boxID` that fills its parent's content on both axes, with empty content.
  fileprivate func fillingBox(_ boxID: Int) {
    u8(Op.layoutBox).int(boxID).int(Self.noAnimationID)
      .int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.top)
    for opcode in [Op.modifierWidth, Op.modifierHeight] {
      u8(opcode).int(NativeSwiftDimensionType.fill).float(.nan)
    }
    u8(Op.layoutContent).int(boxID + ModifierChainDocument.contentIDOffset)
    end(2)
  }

  /// `BackgroundModifierOperation` and `BorderModifierOperation`: flags, color id and two
  /// reserved words, all 0 for a literal color.
  private static let literalColorHeader = [0, 0, 0, 0]
  /// No `widthIn` maximum: the decoder's "none", `nativeSwiftNegativeOneWord`.
  private static let noMaximumWidth = Float(bitPattern: nativeSwiftNegativeOneWord)
  /// A colour id no document under test defines.
  private static let undefinedColorID = 990
  /// A colour's channels on the wire: red, green, blue and alpha.
  private static let colorChannelCount = 4
  /// AndroidX `ShapeType.ROUNDED_RECTANGLE`, which the native core does not name yet:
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
    case .weightedWidth:
      u8(Op.modifierWidth).int(NativeSwiftDimensionType.weight).float(1)
    case .minimumWidth(let minimum):
      u8(Op.modifierWidthIn).float(minimum).float(Self.noMaximumWidth)
    case .background(let color):
      u8(Op.modifierBackground)
      for headerWord in Self.literalColorHeader { int(headerWord) }
      opaque(color).int(NativeSwiftBackgroundShape.rectangle)
    case .backgroundOfAnUndefinedColor:
      u8(Op.modifierBackground).int(NativeSwiftModifierColorFlag.colorID)
        .int(Self.undefinedColorID).int(0).int(0)
      for _ in 0..<Self.colorChannelCount { float(0) }
      int(NativeSwiftBackgroundShape.rectangle)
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
    case .asymmetricClip(let topLeft, let topRight, let bottomLeft, let bottomRight):
      u8(Op.modifierRoundedClipRect).float(topLeft).float(topRight).float(bottomLeft)
        .float(bottomRight)
    case .clipRect:
      u8(Op.modifierClipRect)
    case .click:
      u8(Op.modifierClick)
      u8(Op.valueFloatChangeAction).int(ModifierChainDocument.tapCountID).float(1)
      u8(Op.containerEnd)
    case .offset(let x):
      u8(Op.modifierOffset).float(x).float(0)
    case .zIndex(let zIndex):
      u8(Op.modifierZindex).float(zIndex)
    }
  }

  /// `color`'s channels, then full alpha.
  @discardableResult
  private func opaque(_ color: ModifierChainDocument.Color) -> Self {
    for channel in color.channels { float(channel) }
    return float(1)
  }
}
