import CoreGraphics
import Foundation
import ImageIO
import QuartzCore
import RcNativePlayerTestDocuments
import Testing

@testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

#if canImport(UIKit)
  import UIKit
#endif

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
  enum Color {
    case red, blue

    var channels: [Float] { self == .red ? [1, 0, 0] : [0, 0, 1] }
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
  /// wrapper or, as AndroidX `LayoutComponent.inflate` also reads them, straight in the box.
  fileprivate func box(
    _ boxID: Int, _ modifiers: [ModifierChainDocument.Modifier], wrapsContent: Bool = true,
    content: () -> Void = {}
  ) {
    u8(Op.layoutBox).int(boxID).int(Self.noAnimationID)
      .int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.top)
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

  fileprivate func modifier(_ modifier: ModifierChainDocument.Modifier) {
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
      opaque(color).int(NativeSwiftShapeType.rectangle)
    case .border(let width, let color, let shape):
      let (shapeType, corner): (Int, Float) =
        switch shape {
        case .rectangle: (NativeSwiftShapeType.rectangle, 0)
        case .circle: (NativeSwiftShapeType.circle, 0)
        case .rounded(let radius): (NativeSwiftShapeType.roundedRectangle, radius)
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

/// The pixels of a document painted at one pixel per unit, by the platform's own player.
@MainActor struct ModifierChainPixels {
  private let pixels: [UInt8]
  private let side = ModifierChainDocument.canvasSide
  /// A channel at least this bright counts as present, and one at most `absentChannel` as absent.
  private static let presentChannel: UInt8 = 150
  private static let absentChannel: UInt8 = 100

  init(_ document: Data) throws {
    let side = ModifierChainDocument.canvasSide
    let image = try Self.frame(document, side: side)
    let bytesPerRow = side * 4
    var pixels = [UInt8](repeating: 0, count: bytesPerRow * side)
    try pixels.withUnsafeMutableBytes { bytes in
      let context = try #require(
        CGContext(
          data: bytes.baseAddress, width: side, height: side, bitsPerComponent: 8,
          bytesPerRow: bytesPerRow, space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
      context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
    }
    self.pixels = pixels
  }

  /// Whether the pixel at `x`, `y` (from the top left) is `color`.
  func isPainted(_ color: ModifierChainDocument.Color, x: Int, y: Int) -> Bool {
    let offset = (y * side + x) * 4
    let channels = pixels[offset..<offset + 3]
    return zip(channels, color.channels).allSatisfy { channel, wanted in
      wanted == 1 ? channel >= Self.presentChannel : channel <= Self.absentChannel
    }
  }

  /// Finds the bounds of all matching pixels in the document's top-left coordinates.
  func paintedBounds(_ color: ModifierChainDocument.Color) -> CGRect {
    var bounds = CGRect.null
    for y in 0..<side {
      for x in 0..<side where isPainted(color, x: x, y: y) {
        bounds = bounds.union(CGRect(x: x, y: y, width: 1, height: 1))
      }
    }
    return bounds
  }

  #if canImport(UIKit)
    /// The root view of `document`, laid out in a `side`-point square.
    static func view(_ document: Data, side: Int = ModifierChainDocument.canvasSide) throws
      -> NativeComponentView
    {
      let snapshot = try NativeSwiftDocumentSession.open(data: document).snapshot()
      let view = NativeComponentView(
        node: NativeNode(swiftSnapshot: snapshot.root, densityBehavior: snapshot.densityBehavior),
        images: [:], fontNames: [:], offscreenTargets: NativeOffscreenTargets(),
        customComponents: RemoteComposeNativeCustomComponentRegistry(),
        onGesture: { _, _, _ in }, onCustomReturn: { _, _, _ in })
      view.frame = CGRect(x: 0, y: 0, width: side, height: side)
      view.layoutIfNeeded()
      return view
    }

    private static func frame(_ document: Data, side: Int) throws -> CGImage {
      let view = try view(document, side: side)
      let format = UIGraphicsImageRendererFormat()
      format.scale = 1
      format.preferredRange = .standard
      let frame = UIGraphicsImageRenderer(bounds: view.bounds, format: format).image { context in
        view.layer.render(in: context.cgContext)
      }
      return try #require(frame.cgImage)
    }
  #elseif canImport(AppKit)
    private static func frame(_ document: Data, side: Int) throws -> CGImage {
      let png = try NativeAppKitWindowController.renderPNG(
        data: document, pixelWidth: side, pixelHeight: side, density: 1)
      let source = try #require(CGImageSourceCreateWithData(png as CFData, nil))
      return try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    }
  #endif
}

/// Expected pixels follow AndroidX `ComponentModifiers`: a decoration paints the box less the
/// paddings written before it, and a clip clips what is painted after it.
@MainActor @Suite struct NativeModifierChainPaintTests {
  private typealias Document = ModifierChainDocument
  /// The padding before the decorations, on every edge.
  private nonisolated static let outer: Float = 8
  /// The size modifier's side.
  private static let side: Float = 20
  /// An avatar's side, and its circle's radius.
  private static let avatarSide: Float = 40
  private static let avatarRadius = avatarSide / 2
  /// A point inside the padded box's size, and one in its outer padding.
  private static let insideSize = (x: Int(outer + side / 2), y: Int(outer + side / 2))
  private static let inOuterPadding = (x: Int(outer / 2), y: Int(outer + side / 2))
  /// How far inside a square's corner a point still lies outside the circle the square holds, for
  /// any radius above `cornerMargin / (1 - 1/√2)`, about 7.
  private static let cornerMargin: Float = 2
  /// A padding thin enough that an avatar circle's corner reaches past it: the arc leaves the
  /// square's corner further in than `thinPadding + 1` for any radius above about 10.
  private static let thinPadding: Float = 2
  /// A pixel just inside that padding, still outside the circle.
  private static let insideThinPadding = Int(thinPadding) + 1
  /// A point inside an avatar's square but outside its circle, near the top-left corner.
  private static let avatarCorner = (x: Int(outer + cornerMargin), y: Int(outer + cornerMargin))
  /// The same for an avatar at the document's top left, with no padding before it.
  private static let unpaddedAvatarCorner = (x: Int(cornerMargin), y: Int(cornerMargin))

  @Test func aBackgroundAfterAnOuterPaddingPaintsOnlyTheSize() throws {
    let pixels = try ModifierChainPixels(
      Document.decorated([
        .padding(Self.outer), .width(Self.side), .height(Self.side), .background(.red),
      ]))

    #expect(pixels.isPainted(.red, x: Self.insideSize.x, y: Self.insideSize.y))
    #expect(!pixels.isPainted(.red, x: Self.inOuterPadding.x, y: Self.inOuterPadding.y))
  }

  @Test func aBackgroundBeforeThePaddingCoversTheWholeBox() throws {
    let pixels = try ModifierChainPixels(
      Document.decorated([
        .background(.red), .padding(Self.outer), .width(Self.side), .height(Self.side),
      ]))

    #expect(pixels.isPainted(.red, x: Self.inOuterPadding.x, y: Self.inOuterPadding.y))
    #expect(pixels.isPainted(.red, x: Self.insideSize.x, y: Self.insideSize.y))
  }

  /// Two paddings before the background both inset it.
  @Test func everyPaddingBeforeTheBackgroundInsetsIt() throws {
    let half = Self.outer / 2
    let pixels = try ModifierChainPixels(
      Document.decorated([
        .padding(half), .padding(half), .width(Self.side), .height(Self.side), .background(.red),
      ]))
    let betweenThePaddings = Int(half) + 1

    #expect(!pixels.isPainted(.red, x: betweenThePaddings, y: Self.insideSize.y))
    #expect(pixels.isPainted(.red, x: Self.insideSize.x, y: Self.insideSize.y))
  }

  /// `clip(CircleShape).background(red).size(40)`: with no padding the circle is the whole box,
  /// refitted when layout gives the box its size.
  @Test func anAvatarClipWithNoPaddingRoundsTheBox() throws {
    let pixels = try ModifierChainPixels(
      Document.decorated([
        .roundedClip(radius: Self.avatarRadius), .background(.red), .width(Self.avatarSide),
        .height(Self.avatarSide),
      ]))
    let center = Int(Self.avatarRadius)

    #expect(pixels.isPainted(.red, x: center, y: center))
    #expect(!pixels.isPainted(.red, x: Self.unpaddedAvatarCorner.x, y: Self.unpaddedAvatarCorner.y))
  }

  /// `padding(8).clip(CircleShape).background(red).size(40)`: the circle is the 40 size, not the
  /// 56 box.
  @Test func anAvatarClipAfterTheOuterPaddingRoundsOnlyTheSize() throws {
    let pixels = try ModifierChainPixels(
      Document.decorated([
        .padding(Self.outer), .roundedClip(radius: Self.avatarRadius), .background(.red),
        .width(Self.avatarSide), .height(Self.avatarSide),
      ]))
    let center = Int(Self.outer + Self.avatarRadius)

    #expect(pixels.isPainted(.red, x: center, y: center))
    #expect(!pixels.isPainted(.red, x: Self.avatarCorner.x, y: Self.avatarCorner.y))
  }

  /// The clip written before the padding rounds the whole box, so the inset background's corner
  /// lies inside its larger circle.
  @Test func aClipBeforeThePaddingRoundsTheWholeBox() throws {
    let boxRadius = Self.outer + Self.avatarRadius
    let pixels = try ModifierChainPixels(
      Document.decorated([
        .roundedClip(radius: boxRadius), .padding(Self.outer), .background(.red),
        .width(Self.avatarSide), .height(Self.avatarSide),
      ]))

    #expect(pixels.isPainted(.red, x: Self.avatarCorner.x, y: Self.avatarCorner.y))
    #expect(!pixels.isPainted(.red, x: Self.inOuterPadding.x, y: Self.inOuterPadding.y))
  }

  /// AndroidX applies each clip with its own shape at its own bounds: the box's rounded corner
  /// does not reach the corner of the square at the size, so the background keeps it.
  @Test func aClipRectAfterAPaddingKeepsItsSquareCorner() throws {
    let pixels = try ModifierChainPixels(
      Document.decorated([
        .roundedClip(radius: Self.avatarRadius), .padding(Self.outer), .clipRect,
        .background(.red), .width(Self.avatarSide), .height(Self.avatarSide),
      ]))

    #expect(pixels.isPainted(.red, x: Self.avatarCorner.x, y: Self.avatarCorner.y))
  }

  /// AndroidX eea249910d72 paints the entire rectangle at the accumulated padding origin.
  @Test(arguments: [false, true])
  func aCanvasClipRectKeepsItsOwnDrawingAfterPadding(wrapsDrawing: Bool) throws {
    let first: Document.Modifier = .padding(left: 5, top: 4)
    let second: Document.Modifier = .padding(left: 7, top: 8)
    let cases: [(paddings: [Document.Modifier], origin: CGPoint)] = [
      ([], .zero), ([first], CGPoint(x: 5, y: 4)), ([first, second], CGPoint(x: 12, y: 12)),
    ]
    let rectangleSize = CGSize(width: 10, height: 10)
    for (paddings, origin) in cases {
      let pixels = try ModifierChainPixels(
        Document.clippedCanvas(paddings: paddings, wrapsDrawing: wrapsDrawing))
      expectBlueRectangle(in: pixels, CGRect(origin: origin, size: rectangleSize))
    }
  }

  @Test(arguments: [false, true])
  func aClipBeforePaddingKeepsDrawingOutsideTheContentBox(wrapsDrawing: Bool) throws {
    let pixels = try ModifierChainPixels(
      Document.clippedCanvas(
        paddings: [.padding(left: 5, top: 4)], wrapsDrawing: wrapsDrawing, clipFirst: true))
    expectBlueRectangle(in: pixels, CGRect(x: 1, y: 4, width: 10, height: 10))
  }

  @Test(
    arguments: [
      "negative-clip-after-canvas-content.rc", "negative-clip-after-layout-content.rc",
      "negative-no-clip-canvas-content.rc", "negative-no-clip-layout-content.rc",
    ])
  func negativeCanvasPaddingCanPaintOutsideTheBox(_ fixture: String) throws {
    let pixels = try ModifierChainPixels(NativeTestFixtures.data(fixture))
    // AndroidX eea249910d72 paints at x=20-12 in this centered Canvas.
    expectBlueRectangle(in: pixels, CGRect(x: 8, y: 4, width: 10, height: 10))
  }

  /// AndroidX `LayoutComponent` translates by leading padding even when it exhausts the box.
  @Test(arguments: [false, true])
  func leadingPaddingStillMovesCanvasDrawingWhenThePaddingExhaustsItsSize(
    wrapsDrawing: Bool
  ) throws {
    let pixels = try ModifierChainPixels(
      Document.canvasWithPaddingLargerThanItsSize(wrapsDrawing: wrapsDrawing))
    let leading = Int(Document.leadingCanvasPadding)

    #expect(pixels.isPainted(.blue, x: leading + 1, y: leading + 1))
    #expect(!pixels.isPainted(.blue, x: leading - 1, y: leading - 1))
  }

  /// AndroidX eea249910d72 translates the drawing without clipping it to the remaining size.
  @Test(arguments: ["layout-content", "canvas-content"])
  func leadingPaddingCanMoveCanvasDrawingPastBothEdges(_ content: String) throws {
    let cases: [(String, CGRect)] = [
      ("crosses-edge", CGRect(x: 58, y: 38, width: 10, height: 10)),
      ("exhausts", CGRect(x: 70, y: 50, width: 10, height: 10)),
    ]
    for (scenario, expected) in cases {
      let document = try NativeTestFixtures.data("leading-padding-\(scenario)-\(content).rc")
      expectBlueRectangle(in: try ModifierChainPixels(document), expected)
    }
  }

  private func expectBlueRectangle(
    in pixels: ModifierChainPixels, _ expected: CGRect,
    sourceLocation: SourceLocation = #_sourceLocation
  ) {
    #expect(pixels.paintedBounds(.blue) == expected, sourceLocation: sourceLocation)
    // A clipped corner can antialias differently across platforms. Every interior pixel must
    // still be blue, and the bounds check detects any shift or paint outside the rectangle.
    let interior = expected.insetBy(dx: 1, dy: 1)
    let fullyPainted = (Int(interior.minY)..<Int(interior.maxY)).allSatisfy { y in
      (Int(interior.minX)..<Int(interior.maxX)).allSatisfy { x in
        pixels.isPainted(.blue, x: x, y: y)
      }
    }
    #expect(fullyPainted, sourceLocation: sourceLocation)
  }

  /// AndroidX applies every clip in the chain, so a clip rect inside a rounded clip leaves the
  /// rounded corner cut where it reaches inside the clip rect.
  @Test func aRoundedClipStillCutsItsCornerInsideALaterClipRect() throws {
    let pixels = try ModifierChainPixels(
      Document.decorated([
        .roundedClip(radius: Self.avatarRadius), .padding(Self.thinPadding), .clipRect,
        .background(.red), .width(Self.avatarSide), .height(Self.avatarSide),
      ]))
    let center = Int(Self.thinPadding + Self.avatarRadius)

    #expect(pixels.isPainted(.red, x: center, y: center))
    #expect(!pixels.isPainted(.red, x: Self.insideThinPadding, y: Self.insideThinPadding))
  }

  /// A clip rect on the rounded clip's own bounds cuts nothing more, so the corner stays cut.
  @Test func aClipRectOnARoundedClipsBoundsKeepsTheCornerCut() throws {
    let pixels = try ModifierChainPixels(
      Document.decorated([
        .clipRect, .roundedClip(radius: Self.avatarRadius), .clipRect, .background(.red),
        .width(Self.avatarSide), .height(Self.avatarSide),
      ]))
    let center = Int(Self.avatarRadius)

    #expect(pixels.isPainted(.red, x: center, y: center))
    #expect(!pixels.isPainted(.red, x: Self.unpaddedAvatarCorner.x, y: Self.unpaddedAvatarCorner.y))
  }

  /// The same with both clips inset: each cuts at its own inset.
  @Test func twoInsetClipsBothCut() throws {
    let pixels = try ModifierChainPixels(
      Document.decorated([
        .padding(Self.thinPadding), .roundedClip(radius: Self.avatarRadius),
        .padding(Self.thinPadding), .clipRect, .background(.red), .width(Self.avatarSide),
        .height(Self.avatarSide),
      ]))
    let center = Int(Self.thinPadding * 2 + Self.avatarRadius)
    let insideTheClipRect = Self.insideThinPadding + Int(Self.thinPadding)

    #expect(pixels.isPainted(.red, x: center, y: center))
    #expect(!pixels.isPainted(.red, x: insideTheClipRect, y: insideTheClipRect))
  }

  /// The opposite order: the box's square holds the inset rounded clip, which still rounds.
  @Test func aRoundedClipAfterAPaddingRoundsInsideAnEarlierClipRect() throws {
    let pixels = try ModifierChainPixels(
      Document.decorated([
        .clipRect, .padding(Self.outer), .roundedClip(radius: Self.avatarRadius),
        .background(.red), .width(Self.avatarSide), .height(Self.avatarSide),
      ]))
    let center = Int(Self.outer + Self.avatarRadius)

    #expect(pixels.isPainted(.red, x: center, y: center))
    #expect(!pixels.isPainted(.red, x: Self.avatarCorner.x, y: Self.avatarCorner.y))
  }

  /// A child offset past the content shows only inside the clip, which the outer padding insets.
  @Test func anInsetClipClipsTheContent() throws {
    let smallRadius: Float = 2
    let pixels = try ModifierChainPixels(
      Document.decorated(
        [
          .padding(Self.outer), .roundedClip(radius: smallRadius), .width(Self.side),
          .height(Self.side),
        ],
        child: (side: Self.side, color: .blue), childModifiers: [.offset(x: Self.side / 2)]))
    let insideClip = Int(Self.outer + Self.side) - 2
    let inRightPadding = Int(Self.outer + Self.side) + 2

    #expect(pixels.isPainted(.blue, x: insideClip, y: Self.insideSize.y))
    #expect(!pixels.isPainted(.blue, x: inRightPadding, y: Self.insideSize.y))
  }

  @Test func insetClipsIntersectWithoutRoundingOtherCorners() throws {
    let pixels = try ModifierChainPixels(
      Document.decorated(
        [
          .padding(4), .asymmetricClip(topLeft: 0, topRight: 16, bottomLeft: 0, bottomRight: 0),
          .padding(2), .asymmetricClip(topLeft: 0, topRight: 0, bottomLeft: 0, bottomRight: 8),
          .width(Self.side), .height(Self.side),
        ],
        child: (side: Self.side, color: .blue)))

    #expect(pixels.isPainted(.blue, x: 7, y: 7))
    #expect(pixels.isPainted(.blue, x: 7, y: 24))
    #expect(!pixels.isPainted(.blue, x: 24, y: 7))
    #expect(!pixels.isPainted(.blue, x: 24, y: 24))
    #expect(pixels.isPainted(.blue, x: 16, y: 16))
  }

  @Test func anAsymmetricClipAtTheBoxBoundsUsesItsOwnCorners() throws {
    let pixels = try ModifierChainPixels(
      Document.decorated([
        .asymmetricClip(topLeft: 0, topRight: 12, bottomLeft: 0, bottomRight: 0),
        .background(.red), .width(Self.side), .height(Self.side),
      ]))

    #expect(pixels.isPainted(.red, x: 1, y: 1))
    #expect(!pixels.isPainted(.red, x: 18, y: 1))
    #expect(pixels.isPainted(.red, x: 18, y: 18))
  }

  /// A clip rect clips the content as a rounded clip does, on AppKit too.
  @Test func anInsetClipRectClipsTheContent() throws {
    let pixels = try ModifierChainPixels(
      Document.decorated(
        [.padding(Self.outer), .clipRect, .width(Self.side), .height(Self.side)],
        child: (side: Self.side, color: .blue), childModifiers: [.offset(x: Self.side / 2)]))
    let insideClip = Int(Self.outer + Self.side) - 2
    let inRightPadding = Int(Self.outer + Self.side) + 2

    #expect(pixels.isPainted(.blue, x: insideClip, y: Self.insideSize.y))
    #expect(!pixels.isPainted(.blue, x: inRightPadding, y: Self.insideSize.y))
  }

  /// A background between two clips is cut by the one before it only.
  @Test func aBackgroundBetweenTwoClipsTakesTheEarlierClipsCorner() throws {
    let pixels = try ModifierChainPixels(
      Document.decorated([
        .padding(Self.outer), .roundedClip(radius: Self.side / 2), .background(.red), .clipRect,
        .width(Self.side), .height(Self.side),
      ]))
    let inTheCorner = Int(Self.outer) + 1

    #expect(pixels.isPainted(.red, x: Self.insideSize.x, y: Self.insideSize.y))
    #expect(!pixels.isPainted(.red, x: inTheCorner, y: inTheCorner))
  }

  /// A clip after the background still clips the content.
  @Test func aClipAfterTheBackgroundStillClipsTheContent() throws {
    let smallRadius: Float = 2
    let pixels = try ModifierChainPixels(
      Document.decorated(
        [
          .padding(Self.outer), .background(.red), .roundedClip(radius: smallRadius),
          .width(Self.side), .height(Self.side),
        ],
        child: (side: Self.side, color: .blue), childModifiers: [.offset(x: Self.side / 2)]))
    let insideClip = Int(Self.outer + Self.side) - 2
    let inRightPadding = Int(Self.outer + Self.side) + 2

    #expect(pixels.isPainted(.blue, x: insideClip, y: Self.insideSize.y))
    #expect(!pixels.isPainted(.blue, x: inRightPadding, y: Self.insideSize.y))
  }

  /// AndroidX paints a background before a clip at its own inset, so the clip leaves its corner.
  @Test func aBackgroundBeforeARoundedClipAtItsInsetKeepsItsCorner() throws {
    let pixels = try ModifierChainPixels(
      Document.decorated([
        .padding(Self.outer), .background(.red), .roundedClip(radius: Self.side / 2),
        .width(Self.side), .height(Self.side),
      ]))
    let inTheCorner = Int(Self.outer) + 1

    #expect(pixels.isPainted(.red, x: Self.insideSize.x, y: Self.insideSize.y))
    #expect(pixels.isPainted(.red, x: inTheCorner, y: inTheCorner))
  }

  /// A background written before an inset clip is painted before it, so the clip leaves it whole.
  @Test func aBackgroundBeforeAnInsetClipStaysWhole() throws {
    let pixels = try ModifierChainPixels(
      Document.decorated([
        .background(.red), .padding(Self.outer), .roundedClip(radius: Self.side / 2),
        .width(Self.side), .height(Self.side),
      ]))

    #expect(pixels.isPainted(.red, x: Self.inOuterPadding.x, y: Self.inOuterPadding.y))
    #expect(pixels.isPainted(.red, x: 0, y: 0))
  }

  #if !canImport(UIKit)
    /// The UIKit player paints no border at all.
    @Test func aBorderAfterAPaddingIsInsetByIt() throws {
      let borderWidth: Float = 2
      let pixels = try ModifierChainPixels(
        Document.decorated([
          .padding(Self.outer), .width(Self.side), .height(Self.side),
          .border(width: borderWidth, .red),
        ]))
      let onTheBorder = Int(Self.outer + borderWidth / 2)

      #expect(pixels.isPainted(.red, x: onTheBorder, y: Self.insideSize.y))
      #expect(!pixels.isPainted(.red, x: Self.inOuterPadding.x, y: Self.inOuterPadding.y))
    }

    /// A border written before an inset clip is painted before it, so the clip leaves it whole.
    @Test func aBorderBeforeAnInsetClipStaysWhole() throws {
      let borderWidth: Float = 2
      let pixels = try ModifierChainPixels(
        Document.decorated([
          .border(width: borderWidth, .red), .padding(Self.outer),
          .roundedClip(radius: Self.side / 2), .width(Self.side), .height(Self.side),
        ]))

      #expect(pixels.isPainted(.red, x: Int(borderWidth / 2), y: Self.insideSize.y))
      #expect(pixels.isPainted(.red, x: 0, y: 0))
    }

    /// AndroidX paints a border before a clip at its own inset, so the clip leaves its corner.
    @Test func aBorderBeforeARoundedClipAtItsInsetKeepsItsCorner() throws {
      let borderWidth: Float = 2
      let pixels = try ModifierChainPixels(
        Document.decorated([
          .padding(Self.outer), .border(width: borderWidth, .red),
          .roundedClip(radius: Self.side / 2), .width(Self.side), .height(Self.side),
        ]))
      let onTheStroke = Int(Self.outer)

      #expect(pixels.isPainted(.red, x: onTheStroke, y: Self.insideSize.y))
      #expect(pixels.isPainted(.red, x: onTheStroke, y: onTheStroke))
    }

    @Test func aBorderPaintsOverABackgroundAtTheSameInset() throws {
      let borderWidth: Float = 2
      let pixels = try ModifierChainPixels(
        Document.decorated([
          .padding(Self.outer), .background(.red), .border(width: borderWidth, .blue),
          .width(Self.side), .height(Self.side),
        ]))
      let onTheBorder = Int(Self.outer + borderWidth / 2)

      #expect(pixels.isPainted(.blue, x: onTheBorder, y: Self.insideSize.y))
    }

    /// A rounded clip written before a square border cuts the border's corners, as AndroidX
    /// `ComponentModifiers.paint` clips everything painted after the clip.
    @Test func aRoundedClipBeforeABorderCutsItsCorners() throws {
      let borderWidth: Float = 2
      let pixels = try ModifierChainPixels(
        Document.decorated([
          .padding(Self.outer), .roundedClip(radius: Self.side / 2),
          .border(width: borderWidth, .red), .width(Self.side), .height(Self.side),
        ]))
      let onTheStroke = Int(Self.outer + borderWidth / 2)
      let middle = Int(Self.outer + Self.side / 2)

      #expect(pixels.isPainted(.red, x: onTheStroke, y: middle))
      #expect(!pixels.isPainted(.red, x: onTheStroke, y: onTheStroke))
    }

    /// A rounded border keeps its own corner arcs under a clip of the same shape and inset. The
    /// sampled point lies in both AndroidX `BorderModifierOperation` strokes: the legacy one
    /// centred on the edge, which the clip halves, and the default one inside the edge.
    @Test func aRoundedBorderUnderARoundedClipKeepsItsCorners() throws {
      let (borderWidth, radius) = (Float(4), Self.side / 2)
      let pixels = try ModifierChainPixels(
        Document.decorated([
          .padding(Self.outer), .border(width: borderWidth, .red, shape: .rounded(radius)),
          .roundedClip(radius: radius), .width(Self.side), .height(Self.side),
        ]))
      let center: Float = Self.outer + radius
      let insideBothStrokes: Float = radius - borderWidth / 4
      let onTheArcAt45Degrees = Int(center - insideBothStrokes / Float(2).squareRoot())

      #expect(pixels.isPainted(.red, x: onTheArcAt45Degrees, y: onTheArcAt45Degrees))
    }

    /// AndroidX `BorderModifierOperation` rounds a circle border with half the shorter side,
    /// with or without a padding before it. The stroke point lies in both its legacy and default
    /// strokes; the corner point in neither.
    @Test(arguments: [0, outer])
    func aCircleBorderIsRound(paddingBefore: Float) throws {
      let borderWidth: Float = 4
      let pixels = try ModifierChainPixels(
        Document.decorated([
          .padding(paddingBefore), .border(width: borderWidth, .red, shape: .circle),
          .width(Self.side), .height(Self.side),
        ]))
      let insideBothStrokes = Int(paddingBefore + borderWidth / 4)
      let middle = Int(paddingBefore + Self.side / 2)

      #expect(pixels.isPainted(.red, x: insideBothStrokes, y: middle))
      #expect(!pixels.isPainted(.red, x: insideBothStrokes, y: insideBothStrokes))
    }
  #endif
}
