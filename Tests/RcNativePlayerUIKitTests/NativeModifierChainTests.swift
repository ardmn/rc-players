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

  private func modifier(_ modifier: ModifierChainDocument.Modifier) {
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

/// A component's decorations move between its own layer and their sublayers or mask as a new
/// frame changes the paddings before them.
@MainActor @Suite struct NativeModifierDecorationsTransitionTests {
  private static let bounds = CGRect(x: 0, y: 0, width: 40, height: 40)
  private static let inset = NativeSwiftInsets(left: 8, top: 8, right: 8, bottom: 8)
  private static let red = CGColor(red: 1, green: 0, blue: 0, alpha: 1)

  private static func layer() -> CALayer {
    let layer = CALayer()
    layer.bounds = bounds
    return layer
  }

  private static func decorations(backgroundInset: NativeSwiftInsets) -> NativeModifierDecorations {
    NativeModifierDecorations(
      background: red, chain: NativeSwiftModifierChainGeometry(background: backgroundInset))
  }

  @Test func anInsetBackgroundMovesBackToTheLayerWhenItsPaddingGoesAway() {
    let layer = Self.layer()

    Self.decorations(backgroundInset: Self.inset).apply(to: layer)

    #expect(layer.backgroundColor == nil)
    let inset = CGFloat(Self.inset.left)
    #expect(layer.sublayers?.map(\.frame) == [Self.bounds.insetBy(dx: inset, dy: inset)])

    Self.decorations(backgroundInset: NativeSwiftInsets()).apply(to: layer)

    #expect(layer.backgroundColor == Self.red)
    #expect(layer.sublayers == nil || layer.sublayers?.isEmpty == true)
  }

  /// Paddings are document units; the host's scale turns them into points.
  @Test func anInsetFollowsTheInsetScale() {
    let layer = Self.layer()
    let scale: CGFloat = 2
    var decorations = Self.decorations(backgroundInset: Self.inset)
    decorations.insetScale = scale

    decorations.apply(to: layer)

    let scaledInset = CGFloat(Self.inset.left) * scale
    #expect(
      layer.sublayers?.map(\.frame) == [Self.bounds.insetBy(dx: scaledInset, dy: scaledInset)])
  }

  @Test func anInsetClipMasksUntilItsPaddingGoesAway() {
    let layer = Self.layer()
    var decorations = NativeModifierDecorations(
      chain: NativeSwiftModifierChainGeometry(clips: [NativeSwiftModifierClip(inset: Self.inset)]))

    decorations.apply(to: layer)

    #expect(layer.mask != nil)
    #expect(!layer.masksToBounds)

    decorations.chain = NativeSwiftModifierChainGeometry(clips: [NativeSwiftModifierClip()])
    decorations.apply(to: layer)

    #expect(layer.mask == nil)
    #expect(layer.masksToBounds)
  }

  /// Each inset clip nests its mask in the one before, and a clip that goes away takes its mask
  /// with it.
  @Test func eachInsetClipNestsAMaskUntilItGoesAway() {
    let layer = Self.layer()
    let outerClip = NativeSwiftModifierClip(inset: Self.inset)
    var decorations = NativeModifierDecorations(
      chain: NativeSwiftModifierChainGeometry(clips: [outerClip, outerClip]))

    decorations.apply(to: layer)

    #expect(layer.mask?.mask != nil)
    #expect(layer.mask?.mask?.mask == nil)

    decorations.chain = NativeSwiftModifierChainGeometry(clips: [outerClip])
    decorations.apply(to: layer)

    #expect(layer.mask != nil)
    #expect(layer.mask?.mask == nil)
  }

  /// A clip after the background masks only the content, so the background keeps its corners,
  /// until the clip goes away and takes the content's mask with it.
  @Test func aClipAfterTheBackgroundMasksOnlyTheContentUntilItGoesAway() throws {
    let (layer, content) = (Self.layer(), Self.layer())
    let clip = NativeSwiftModifierClip(
      inset: Self.inset, cornerRadius: Float(Self.inset.left), backgroundPrecedes: true)
    var decorations = NativeModifierDecorations(
      background: Self.red,
      chain: NativeSwiftModifierChainGeometry(background: Self.inset, clips: [clip]))

    decorations.apply(to: layer, content: content)

    let backgroundKey = NativeModifierDecorations.backgroundLayerKey
    let background = try #require(layer.value(forKey: backgroundKey) as? CALayer)
    #expect(background.mask == nil)
    #expect(layer.mask == nil)
    #expect(!layer.masksToBounds)
    #expect(content.mask != nil)
    #expect(!content.masksToBounds)

    decorations.clipsContentToBox = true
    decorations.apply(to: layer, content: content)

    #expect(content.masksToBounds)
    #expect(!layer.masksToBounds)

    decorations.chain = NativeSwiftModifierChainGeometry(background: Self.inset)
    decorations.apply(to: layer, content: content)

    #expect(content.mask == nil)
  }
}

#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit

  @MainActor @Suite struct NativeAppKitModifierChainTests {
    private typealias Document = ModifierChainDocument

    /// The value the child's click writes after one click at `point`, in document coordinates.
    private static func tapCount(afterClickingAt point: CGPoint) throws -> Float? {
      let click: [String: Any] = ["kind": "click", "x": point.x, "y": point.y, "at": 0]
      let frame = try NativeAppKitWindowController.renderFrame(
        data: Document.childOverflowingAnInsetClip, executionLimits: .init(),
        values: NativeMacValueRequest(floats: [String(Document.tapCountID)]),
        steps: try JSONDecoder().decode(
          [NativeMacInputStep].self, from: JSONSerialization.data(withJSONObject: [click])))
      let floats = frame.values?["floats"] as? [String: Any]
      return (floats?[String(Document.tapCountID)] as? NSNumber)?.floatValue
    }

    @Test func aChildOutsideAnInsetClipStillTakesAClick() throws {
      #expect(try Self.tapCount(afterClickingAt: Document.insideInsetClip) == 1)
      #expect(try Self.tapCount(afterClickingAt: Document.pastInsetClip) == 1)
      #expect(try Self.tapCount(afterClickingAt: Document.pastTheBox) == 0)
    }

    /// Each component's laid-out frame, by component id, as the conformance tree reports it.
    private static func frames(of document: Data) throws -> [Int: CGRect] {
      let tree = try NativeAppKitWindowController.renderFrame(
        data: document, executionLimits: .init()
      ).tree
      return Dictionary(
        uniqueKeysWithValues: tree.compactMap { entry -> (Int, CGRect)? in
          guard let componentID = entry["id"] as? Int, let x = entry["x"] as? Double,
            let y = entry["y"] as? Double, let width = entry["width"] as? Double,
            let height = entry["height"] as? Double
          else { return nil }
          return (componentID, CGRect(x: x, y: y, width: width, height: height))
        })
    }

    @Test func aLeadingPaddingBeforeTheWidthWidensTheBoxAndMovesItsNeighbour() throws {
      let leading: Float = 8
      let document = Document.row(
        positioning: NativeSwiftPositioning.center,
        padded: [.padding(left: leading), .width(Document.side), .height(Document.side)])

      let frames = try Self.frames(of: document)

      let paddedWidth = leading + Document.side
      let start = (Document.rowWidth - paddedWidth - Document.side) / 2
      #expect(frames[Document.paddedBoxID]?.minX == CGFloat(start))
      #expect(frames[Document.paddedBoxID]?.width == CGFloat(paddedWidth))
      #expect(frames[Document.neighbourID]?.minX == CGFloat(start + paddedWidth))
      #expect(frames[Document.paddedChildID]?.width == CGFloat(Document.side))
    }

    @Test func aPaddingAfterTheWidthStaysInsideIt() throws {
      let leading: Float = 8
      let document = Document.row(
        positioning: NativeSwiftPositioning.start,
        padded: [.width(Document.side), .height(Document.side), .padding(left: leading)])

      let frames = try Self.frames(of: document)

      #expect(frames[Document.paddedBoxID]?.width == CGFloat(Document.side))
      #expect(frames[Document.neighbourID]?.minX == CGFloat(Document.side))
      #expect(frames[Document.paddedChildID]?.width == CGFloat(Document.side - leading))
    }

    /// SwiftUI's `.padding(.trailing, 4).frame(width: 20).padding(.leading, 8)`: the leading
    /// padding is written first and is outside, the trailing one inside, and the content is what
    /// both leave of the exact width.
    @Test func onlyThePaddingBeforeTheWidthIsOutsideIt() throws {
      let (leading, trailing): (Float, Float) = (8, 4)
      let document = Document.row(
        positioning: NativeSwiftPositioning.start,
        padded: [
          .padding(left: leading), .width(Document.side), .height(Document.side),
          .padding(right: trailing),
        ])

      let frames = try Self.frames(of: document)

      #expect(frames[Document.paddedBoxID]?.width == CGFloat(leading + Document.side))
      #expect(frames[Document.neighbourID]?.minX == CGFloat(leading + Document.side))
      #expect(frames[Document.paddedChildID]?.width == CGFloat(Document.side - trailing))
    }

    @Test func aTopPaddingBeforeTheHeightMakesTheBoxTaller() throws {
      let (top, bottom): (Float, Float) = (6, 2)
      let document = Document.row(
        positioning: NativeSwiftPositioning.start,
        padded: [.width(Document.side), .padding(top: top, bottom: bottom), .height(Document.side)])

      let frames = try Self.frames(of: document)

      #expect(frames[Document.paddedBoxID]?.width == CGFloat(Document.side))
      #expect(frames[Document.paddedBoxID]?.height == CGFloat(top + Document.side + bottom))
      #expect(frames[Document.paddedChildID]?.height == CGFloat(Document.side))
    }

    /// `computeModifierDefinedWidth` raises the size to the `widthIn` minimum inside the outer
    /// padding: `s + max(w, min) + e`.
    @Test func aMinimumWidthRaisesTheSizeInsideTheOuterPadding() throws {
      // A minimum above the declared width, so it decides the size.
      let (leading, minimum): (Float, Float) = (8, Document.side * 2)
      let document = Document.row(
        positioning: NativeSwiftPositioning.start,
        padded: [
          .padding(left: leading), .minimumWidth(minimum), .width(Document.side),
          .height(Document.side),
        ])

      let frames = try Self.frames(of: document)

      #expect(frames[Document.paddedBoxID]?.width == CGFloat(leading + minimum))
      #expect(frames[Document.paddedChildID]?.width == CGFloat(minimum))
    }

    /// AndroidX `RowLayout` gives the weights what the measured children leave, and a padded
    /// child's measured width carries its outside padding.
    @Test func aWeightedNeighbourTakesWhatThePaddedBoxLeaves() throws {
      let leading: Float = 8
      let document = Document.row(
        positioning: NativeSwiftPositioning.start, weightedNeighbour: true,
        padded: [.padding(left: leading), .width(Document.side), .height(Document.side)])

      let frames = try Self.frames(of: document)

      let paddedWidth = leading + Document.side
      #expect(frames[Document.neighbourID]?.minX == CGFloat(paddedWidth))
      #expect(frames[Document.neighbourID]?.width == CGFloat(Document.rowWidth - paddedWidth))
    }

    /// Paddings that cancel out in the insets can still put a large padding outside the size, so
    /// the outer padding is held to the coordinate limit as the insets are.
    @Test func anOuterPaddingBeyondTheCoordinateLimitIsRefused() throws {
      let outsideLeft: Float = 1_000
      let limit = Double(outsideLeft) / 2
      let document = Document.cancellingPaddings(outsideLeft: outsideLeft)
      let limits = try RemoteComposeNativeExecutionLimits(maximumCoordinateMagnitude: limit)

      #expect(
        throws: RemoteComposeNativeLimitError.coordinateTooLarge(
          componentID: Document.paddedBoxID, field: NativeFrameBudget.layoutField,
          actual: Double(outsideLeft), maximum: limit)
      ) {
        try NativeAppKitWindowController.renderFrame(data: document, executionLimits: limits)
      }
    }

    /// Every clip's corner radius is held to the coordinate limit, not only the last one's.
    @Test func aFirstClipRadiusBeyondTheCoordinateLimitIsRefused() throws {
      let smallRadius = Document.side / 2
      let limit = Double(Document.canvasSide)
      let hugeRadius = Float(limit) * 2
      let document = Document.decorated([
        .roundedClip(radius: hugeRadius), .roundedClip(radius: smallRadius),
        .width(Document.side), .height(Document.side),
      ])
      let limits = try RemoteComposeNativeExecutionLimits(maximumCoordinateMagnitude: limit)

      #expect(
        throws: RemoteComposeNativeLimitError.coordinateTooLarge(
          componentID: Document.paddedBoxID, field: NativeFrameBudget.layoutField,
          actual: Double(hugeRadius), maximum: limit)
      ) {
        try NativeAppKitWindowController.renderFrame(data: document, executionLimits: limits)
      }
    }
  }
#endif

#if canImport(UIKit)
  extension UIView {
    /// The first layer in this view's tree, this view's included, holding a value for `key`.
    fileprivate func firstLayer(holding key: String) -> CALayer? {
      layer.value(forKey: key) != nil
        ? layer : subviews.lazy.compactMap { $0.firstLayer(holding: key) }.first
    }
  }

  extension [CALayer] {
    /// These sibling layers in the order Core Animation paints them: by zPosition, then by index.
    fileprivate var paintOrder: [CALayer] {
      enumerated().sorted { ($0.element.zPosition, $0.offset) < ($1.element.zPosition, $1.offset) }
        .map(\.element)
    }
  }

  @MainActor @Suite struct NativeUIKitModifierChainTests {
    private typealias Document = ModifierChainDocument

    @Test func aChildOutsideAnInsetClipStillTakesATap() throws {
      let view = try ModifierChainPixels.view(Document.childOverflowingAnInsetClip)

      #expect(view.hitTest(Document.insideInsetClip, with: nil) != nil)
      #expect(view.hitTest(Document.pastInsetClip, with: nil) != nil)
    }

    /// AndroidX `Component.onTouchDown` refuses a point outside the component's box, clip or not.
    @Test func aChildPastAnInsetClippedBoxTakesNoTap() throws {
      let view = try ModifierChainPixels.view(Document.childOverflowingAnInsetClip)

      #expect(view.hitTest(Document.pastTheBox, with: nil) == nil)
    }

    /// AndroidX `ComponentModifiers.paint` paints the modifiers before every child; Core Animation
    /// paints sibling layers by zPosition, then in sublayer order.
    @Test(arguments: [-1, -Float.infinity])
    func anInsetBackgroundPaintsBelowADirectChildWithANegativeZIndex(zIndex: Float) throws {
      let document = Document.decorated(
        [
          .padding(Document.side / 2), .width(Document.side), .height(Document.side),
          .background(.red),
        ],
        child: (side: Document.side, color: .blue), childModifiers: [.zIndex(zIndex)],
        childInContentWrapper: false)
      let backgroundKey = NativeModifierDecorations.backgroundLayerKey
      // The root view keeps the box's child views, whose layers are the siblings under test.
      let root = try ModifierChainPixels.view(document)
      let box = try #require(root.firstLayer(holding: backgroundKey))
      let background = try #require(box.value(forKey: backgroundKey) as? CALayer)
      let siblings = try #require(box.sublayers)

      #expect(siblings.contains { $0.zPosition < 0 && $0 !== background })
      #expect(siblings.paintOrder.first === background)
      withExtendedLifetime(root) {}
    }

    /// A clip on the box after the background is a mask on the content, and still refuses a tap
    /// past the box.
    @Test func aChildPastABoxClipAfterTheBackgroundTakesNoTap() throws {
      let view = try ModifierChainPixels.view(
        Document.decorated(
          [
            .background(.red), .roundedClip(radius: 2), .width(Document.side),
            .height(Document.side),
          ],
          child: (side: Document.side, color: .blue),
          childModifiers: [.offset(x: Document.side / 2), .click]))
      let pastTheBox = CGPoint(x: CGFloat(Document.side + 2), y: CGFloat(Document.side / 2))

      #expect(view.hitTest(pastTheBox, with: nil) == nil)
    }

    /// Whether the content sits in its own masked view depends on the chain's order, so a node
    /// that changes it is rebuilt rather than updated in place.
    @Test func aClipMovedAfterTheBackgroundRebuildsTheView() throws {
      let size: [Document.Modifier] = [.width(Document.side), .height(Document.side)]
      let clipFirst = Document.decorated(
        [.padding(Document.clipInset), .roundedClip(radius: 2), .background(.red)] + size)
      let backgroundFirst = Document.decorated(
        [.padding(Document.clipInset), .background(.red), .roundedClip(radius: 2)] + size)
      let view = try ModifierChainPixels.view(clipFirst)
      let next = try NativeSwiftDocumentSession.open(data: backgroundFirst).snapshot()

      #expect(
        !view.canUpdate(
          with: NativeNode(swiftSnapshot: next.root, densityBehavior: next.densityBehavior),
          images: [:], fontNames: [:]))
    }

    /// Paddings that cancel out in the insets can still put a large padding outside the size, so
    /// the outer padding is held to the coordinate limit as the insets are.
    @Test func anOuterPaddingBeyondTheCoordinateLimitIsRefused() async throws {
      let outsideLeft: Float = 1_000
      let limit = Double(outsideLeft) / 2
      let document = Document.cancellingPaddings(outsideLeft: outsideLeft)
      let limits = try RemoteComposeNativeExecutionLimits(maximumCoordinateMagnitude: limit)
      let (engine, frame) = try await NativePlayerEngine.open(
        data: document, maximumDocumentBytes: document.count)

      #expect(
        throws: RemoteComposeNativeLimitError.coordinateTooLarge(
          componentID: Document.paddedBoxID, field: NativeFrameBudget.layoutField,
          actual: Double(outsideLeft), maximum: limit)
      ) {
        try NativeDocument(frame: frame, timeSeconds: 0, limits: limits)
      }
      withExtendedLifetime(engine) {}
    }
  }
#endif
