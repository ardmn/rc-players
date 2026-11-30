import CoreGraphics
import Foundation
import RcNativePlayerTestDocuments

@testable import RcNativePlayerCore

/// The platform tests' fixtures, copied into this test bundle by the manifest's `.copy("Fixtures")`.
///
/// The fonts live here, and a copy of the one document `NativePlayerEngineTests` drives. The other
/// `.rc` documents belong to `RcNativePlayerCoreTests`, which has its own copy of this helper
/// reading its own bundle, so the core suite can run without the platform targets.
enum NativeTestFixtures {
  struct Missing: Error, CustomStringConvertible {
    let name: String
    var description: String { "test fixture not bundled: Fixtures/\(name)" }
  }

  static func url(_ name: String) throws -> URL {
    guard let directory = Bundle.module.url(forResource: "Fixtures", withExtension: nil) else {
      throw Missing(name: name)
    }
    let url = directory.appendingPathComponent(name)
    guard FileManager.default.fileExists(atPath: url.path) else { throw Missing(name: name) }
    return url
  }

  static func data(_ name: String) throws -> Data {
    try Data(contentsOf: url(name))
  }
}

// MARK: - Wire operations

/// The AndroidX operations the host-value documents are written from, one builder per operation.
extension NativeTestWire {
  typealias Op = NativeSwiftWireOpcode

  /// The root component's id; each test document has one root.
  static let rootComponentID = 1
  /// The animation id of a layout with no enter or exit animation, as AndroidX writes it.
  static let noAnimationID = -1
  /// `TextLayout`'s animation id in the test documents, as `text(id:reading:)` writes it.
  static let textAnimationID = 0
  /// A text's font family id when it names none: the platform's default family.
  static let defaultFontFamilyID = -1
  /// A `DrawBitmapScaled` content description id when there is none.
  static let noContentDescriptionID = 0
  /// The sign and exponent bits of AndroidX `Utils.asNan`: a float word with these bits and a
  /// payload reads the variable the payload names.
  static let variableReferenceBits: UInt32 = 0xff80_0000
  /// Where a packed wire word's high half starts: `BitmapData`'s type and encoding, a paint
  /// entry's value.
  static let highHalfShift = 16

  /// The float word that reads float variable `variableID` where a literal would stand.
  static func reading(_ variableID: Int) -> Float {
    Float(bitPattern: variableReferenceBits | UInt32(variableID))
  }

  func beginRoot() { u8(Op.layoutRoot).int(Self.rootComponentID) }

  func beginCanvas(id: Int) { u8(Op.layoutCanvas).int(id).int(Self.noAnimationID) }

  /// Closes the `count` innermost containers.
  func end(_ count: Int = 1) {
    for _ in 0..<count { u8(Op.containerEnd) }
  }

  /// A float variable `id` holding `initial`, which the host sets as `hostName`.
  func hostFloat(id: Int, initial: Float, hostName: String) {
    u8(Op.dataFloat).int(id).float(initial).named(id, NamedType.float, hostName)
  }

  /// A text variable `id` holding `text`, which the host sets as `hostName` when one is given.
  func textData(id: Int, _ text: String, hostName: String? = nil) {
    u8(Op.dataText).int(id).utf8(text)
    if let hostName { named(id, NamedType.string, hostName) }
  }

  /// A `TextLayout` showing text variable `textID` in opaque black at `size` and `weight`: normal
  /// style, the default family, left-aligned, clipped to one line. Its container stays open.
  func beginTextLayout(id: Int, textID: Int, size: Float, weight: Float) {
    let maximumLines = 1
    u8(Op.layoutText).int(id).int(Self.textAnimationID).int(textID)
      .int(NativeTestDocuments.opaqueBlack).float(size).int(NativeSwiftFontStyle.normal)
      .float(weight).int(Self.defaultFontFamilyID).int(NativeSwiftTextAlignment.left.rawValue)
      .int(NativeSwiftTextOverflow.clip).int(maximumLines)
  }

  /// A box `id` at the top start of its parent, `fraction` of its width wide and `height` high.
  func fillWidthBox(id: Int, fraction: Float, height: Float, contentID: Int) {
    u8(Op.layoutBox).int(id).int(Self.noAnimationID).int(NativeSwiftPositioning.start)
      .int(NativeSwiftPositioning.start)
    u8(Op.modifierWidth).int(NativeSwiftDimensionType.fill).float(fraction)
    u8(Op.modifierHeight).int(NativeSwiftDimensionType.exact).float(height)
    u8(Op.layoutContent).int(contentID)
    end(2)
  }

  /// A top-start `BoxLayout` `id` with no animation; its modifiers and content follow.
  func beginBox(id: Int) {
    u8(Op.layoutBox).int(id).int(Self.noAnimationID).int(NativeSwiftPositioning.start)
      .int(NativeSwiftPositioning.top)
  }

  /// A `LayoutContent` `id`, which holds a component's children until its container end.
  func beginContent(id: Int) { u8(Op.layoutContent).int(id) }

  func width(_ type: Int, _ value: Float) { u8(Op.modifierWidth).int(type).float(value) }

  func height(_ type: Int, _ value: Float) { u8(Op.modifierHeight).int(type).float(value) }

  /// AndroidX `RecordingModifier.width(width).height(height)`: an exact size.
  func exactSize(width: Float, height: Float) {
    self.width(NativeSwiftDimensionType.exact, width)
    self.height(NativeSwiftDimensionType.exact, height)
  }

  func widthIn(minimum: Float, maximum: Float) {
    u8(Op.modifierWidthIn).float(minimum).float(maximum)
  }

  func heightIn(minimum: Float, maximum: Float) {
    u8(Op.modifierHeightIn).float(minimum).float(maximum)
  }

  func offset(x: Float, y: Float) { u8(Op.modifierOffset).float(x).float(y) }

  func padding(left: Float, top: Float, right: Float, bottom: Float) {
    u8(Op.modifierPadding).float(left).float(top).float(right).float(bottom)
  }

  /// An inline `BitmapData` `id` of `png`, a `width`×`height` PNG.
  func inlinePNG(id: Int, _ png: Data, width: Int, height: Int) {
    let typeAndWidth = NativeSwiftBitmapType.pngARGB8888 << Self.highHalfShift | width
    let encodingAndHeight = NativeSwiftBitmapEncoding.inline << Self.highHalfShift | height
    u8(Op.dataBitmap).int(id).int(typeAndWidth).int(encodingAndHeight).int(png.count)
    for byte in png { u8(Int(byte)) }
  }

  /// A `DrawBitmapScaled` of bitmap `imageID`'s `source` rectangle into `destination`, each
  /// `[left, top, right, bottom]`, without a content description.
  func drawBitmapScaled(
    imageID: Int, source: [Float], destination: [Float], scaleType: Int, scaleFactor: Float
  ) {
    u8(Op.drawBitmapScaled).int(imageID)
    for edge in source + destination { float(edge) }
    int(scaleType).float(scaleFactor).int(Self.noContentDescriptionID)
  }

  /// An `AnimatedFloat` `id` computing `dividend / divisor` once, as an RPN expression.
  func quotient(id: Int, dividend: Float, divisor: Float) {
    let divide = NativeSwiftFloatExpression.operatorWord(NativeSwiftFloatOperator.div)
    let expression: [Float] = [dividend, divisor, Float(bitPattern: divide)]
    u8(Op.animatedFloat).int(id).int(expression.count)
    for token in expression { float(token) }
  }

  /// A `DrawTextAnchored` of text variable `textID` at `x`, `y`, panned by `panX`, `panY`.
  func drawTextAnchored(textID: Int, x: Float, y: Float, panX: Float, panY: Float) {
    let noFlags = 0
    u8(Op.drawTextAnchored).int(textID).float(x).float(y).float(panX).float(panY).int(noFlags)
  }

  /// A `PaintData` bundle setting the stroke width to `strokeWidth` and the style to `style`.
  func paint(strokeWidth: Float, style: Int) {
    let strokeWidthBits = Int(Int32(bitPattern: strokeWidth.bitPattern))
    let entries = [
      NativeSwiftPaintCommand.strokeWidth, strokeWidthBits, Self.paintStyleEntry(style),
    ]
    u8(Op.paintValues).int(entries.count)
    for entry in entries { int(entry) }
  }

  /// A `PaintData` bundle setting only the style to `style`.
  func paint(style: Int) {
    let entries = [Self.paintStyleEntry(style)]
    u8(Op.paintValues).int(entries.count)
    for entry in entries { int(entry) }
  }

  /// A paint style entry: the command in the low half, the style in the high half.
  private static func paintStyleEntry(_ style: Int) -> Int {
    NativeSwiftPaintCommand.style | style << highHalfShift
  }

  func drawRect(_ left: Float, _ top: Float, _ right: Float, _ bottom: Float) {
    u8(Op.drawRect).float(left).float(top).float(right).float(bottom)
  }

  func drawLine(_ startX: Float, _ startY: Float, _ endX: Float, _ endY: Float) {
    u8(Op.drawLine).float(startX).float(startY).float(endX).float(endY)
  }
}

// MARK: - Host-value documents

/// Documents the UIKit and AppKit host-value suites both build.
enum NativeHostValueDocuments {
  /// The side of the square documents, in pixels: room for a box measured against it.
  static let documentSide = 100

  /// The id of the box in ``fillBox(fraction:)``.
  static let fillBoxID = 10
  /// The id of the fill box's content component; any id the document does not use.
  static let fillBoxContentID = 110
  /// The fill box's height; any exact height lets its width be read on its own.
  static let fillBoxHeight: Float = 10

  /// A ``documentSide`` square whose box (``fillBoxID``) fills `fraction` of its width.
  static func fillBox(fraction: Float) -> Data {
    let wire = NativeTestWire()
    wire.header(width: documentSide, height: documentSide)
    wire.beginRoot()
    wire.fillWidthBox(
      id: fillBoxID, fraction: fraction, height: fillBoxHeight, contentID: fillBoxContentID)
    wire.end()
    return wire.data
  }

  /// The id of the text in ``hostTextSizeAndWeight()``.
  static let hostTextID = 20
  /// The float both the text's size and weight read in ``hostTextSizeAndWeight()``.
  static let hostTextFloatName = "USER:v"
  /// The size ``hostTextSizeAndWeight()`` lays out with before the host writes.
  static let hostTextInitialSize: Float = 16
  /// The height of the document in ``hostTextSizeAndWeight()``: one line of text.
  static let hostTextDocumentHeight = 60

  /// A ``documentSide``-wide document showing one text (``hostTextID``) whose font size and
  /// weight both read the host float ``hostTextFloatName``.
  static func hostTextSizeAndWeight() -> Data {
    let floatID = 700
    let textID = 701
    let wire = NativeTestWire()
    wire.header(width: documentSide, height: hostTextDocumentHeight)
    wire.hostFloat(id: floatID, initial: hostTextInitialSize, hostName: hostTextFloatName)
    wire.textData(id: textID, "hello")
    wire.beginRoot()
    let hostFloat = NativeTestWire.reading(floatID)
    wire.beginTextLayout(id: hostTextID, textID: textID, size: hostFloat, weight: hostFloat)
    wire.end(2)
    return wire.data
  }

  /// The host floats a text size or weight may read that AndroidX draws: Android's `Paint`
  /// ignores a NaN or negative size (hwui `jni/Paint.cpp:1001`) and keeps a reset paint's 12 px.
  static let unusualTextSizesAndWeights: [Float] = [.nan, .infinity, -.infinity, 1e30, -1]

  /// The fill fractions a host or a document may resolve that AndroidX lays out.
  static let unusualFillFractions: [Float] = [-0.5, -.infinity, .infinity, .nan]

  /// The host string ``hostStringTexts(count:)`` and ``hostStringCanvasDraws(count:)`` show.
  static let hostStringName = "USER:s"
  /// The text variable the host string is written to.
  static let hostStringTextID = 700
  /// The first of the text components the documents number in order.
  static let firstTextComponentID = 3000

  /// A ``documentSide`` square whose `count` texts all show the host string ``hostStringName``.
  static func hostStringTexts(count: Int) -> Data {
    let wire = NativeTestWire()
    wire.header(width: documentSide, height: documentSide)
    wire.textData(id: hostStringTextID, "short", hostName: hostStringName)
    wire.beginRoot()
    for index in 0..<count {
      wire.text(id: firstTextComponentID + index, reading: hostStringTextID)
    }
    wire.end()
    return wire.data
  }

  /// The canvas of ``hostStringCanvasDraws(count:)``.
  static let canvasID = 2

  /// A ``documentSide`` square whose canvas draws the host string ``hostStringName`` `count`
  /// times, on one baseline 10 pixels down.
  static func hostStringCanvasDraws(count: Int) -> Data {
    canvasTextDraws(of: "short", hostName: hostStringName, count: count)
  }

  /// A ``documentSide`` square whose canvas draws the document's own `label` `count` times.
  static func documentLabelCanvasDraws(_ label: String, count: Int) -> Data {
    canvasTextDraws(of: label, hostName: nil, count: count)
  }

  /// A canvas drawing text ``hostStringTextID``, which holds `text` and is named `hostName` when
  /// given, `count` times on one baseline 10 pixels down.
  private static func canvasTextDraws(of text: String, hostName: String?, count: Int) -> Data {
    let baseline: Float = 10
    let wire = NativeTestWire()
    wire.header(width: documentSide, height: documentSide)
    wire.textData(id: hostStringTextID, text, hostName: hostName)
    wire.beginRoot()
    wire.beginCanvas(id: canvasID)
    for _ in 0..<count {
      wire.drawTextAnchored(textID: hostStringTextID, x: 0, y: baseline, panX: 0, panY: 0)
    }
    wire.end(2)
    return wire.data
  }

  /// A ``documentSide`` square whose `textCount` texts all show one document string of
  /// `textBytes` ASCII bytes.
  static func repeatedDocumentText(textBytes: Int, textCount: Int) -> Data {
    let textID = 700
    let wire = NativeTestWire()
    wire.header(width: documentSide, height: documentSide)
    wire.textData(id: textID, String(repeating: "x", count: textBytes))
    wire.beginRoot()
    for index in 0..<textCount { wire.text(id: firstTextComponentID + index, reading: textID) }
    wire.end()
    return wire.data
  }

  /// The bitmap of ``scaledBitmap(png:width:height:destination:scaleType:scaleFactor:)``.
  static let bitmapID = 90

  /// A ``documentSide`` square whose canvas draws the whole of `png`, a `width`×`height` bitmap,
  /// into `destination` (`[left, top, right, bottom]`) by `DrawBitmapScaled`.
  static func scaledBitmap(
    png: Data, width: Int, height: Int, destination: [Float], scaleType: Int, scaleFactor: Float
  ) -> Data {
    let wire = NativeTestWire()
    wire.header(width: documentSide, height: documentSide)
    wire.inlinePNG(id: bitmapID, png, width: width, height: height)
    wire.beginRoot()
    wire.beginCanvas(id: canvasID)
    let wholeBitmap: [Float] = [0, 0, Float(width), Float(height)]
    wire.drawBitmapScaled(
      imageID: bitmapID, source: wholeBitmap, destination: destination, scaleType: scaleType,
      scaleFactor: scaleFactor)
    wire.end(2)
    return wire.data
  }

  /// A float the document computes as `dividend / divisor`, under `floatID`.
  struct Quotient {
    let floatID: Int
    let dividend: Float
    let divisor: Float
  }

  /// The side of the one box ``quotients(_:)`` lays out, so the document has a frame to render.
  static let quotientBoxSide: Float = 10

  /// A ``documentSide`` square computing each of `quotients`, beside one box.
  static func quotients(_ quotients: [Quotient]) -> Data {
    let boxID = 10
    let wire = NativeTestWire()
    wire.header(width: documentSide, height: documentSide)
    for quotient in quotients {
      wire.quotient(id: quotient.floatID, dividend: quotient.dividend, divisor: quotient.divisor)
    }
    wire.beginRoot()
    wire.box(id: boxID, size: quotientBoxSide)
    wire.end()
    return wire.data
  }

  /// The canvas of ``sizeInCanvas(_:maximum:)``: `RcCanvasLayout(3, 30)` of Kotlin's
  /// `RcHostValueEdgeRenderTest` documents.
  static let sizeInCanvasID = 3

  /// A 100×60 document, as Kotlin's `RcHostValueEdgeRenderTest` writes them, whose canvas
  /// (``sizeInCanvasID``) has a `widthIn` or `heightIn` (`sizeInModifier`) from 0 to `maximum` and
  /// draws a 40-pixel square.
  static func sizeInCanvas(_ sizeInModifier: Int, maximum: Float) -> Data {
    let contentID = 2
    let canvasAnimationID = 30
    let squareSide: Float = 40
    let wire = NativeTestWire()
    let size = NativeHostValueEdgeFixtures.size
    wire.header(width: Int(size.width), height: Int(size.height))
    wire.beginRoot()
    wire.u8(NativeSwiftWireOpcode.layoutContent).int(contentID)
    wire.u8(NativeSwiftWireOpcode.layoutCanvas).int(sizeInCanvasID).int(canvasAnimationID)
    wire.u8(sizeInModifier).float(0).float(maximum)
    wire.u8(NativeSwiftWireOpcode.canvasOperations)
    wire.drawRect(0, 0, squareSide, squareSide)
    wire.end(4)
    return wire.data
  }

  /// A ``documentSide`` square of `boxCount` 1-pixel boxes, each with its content: two nodes a
  /// box.
  static func boxes(_ boxCount: Int) -> Data {
    let firstBoxID = 10
    let firstContentID = 50_000
    let wire = NativeTestWire()
    wire.header(width: documentSide, height: documentSide)
    wire.beginRoot()
    for index in 0..<boxCount {
      wire.box(id: firstBoxID + index, size: 1, content: firstContentID + index)
    }
    wire.end()
    return wire.data
  }
}

/// The documents of the core tests' `Fixtures/host-value-edges`, the ones the Kotlin
/// `RcHostValueEdgeRenderTest` writes and checks, read from the source tree so they stay one copy.
enum NativeHostValueEdgeFixtures {
  /// `RcHostValueEdgeRenderTest.FLOAT_NAME`: the float every float fixture reads.
  static let floatName = "USER:v"
  /// `RcHostValueEdgeRenderTest.TEXT_NAME`: the string every text fixture reads.
  static let textName = "USER:s"
  /// `RcHostValueEdgeRenderTest.WIDTH` and `HEIGHT`.
  static let size = CGSize(width: 100, height: 60)
  /// The fixtures' canvas component, `RcCanvasLayout(3, …)`.
  static let canvasID = 3
  /// The fixtures whose text shows the host string, and whose width is its length.
  static let longTextNames = ["long-text", "long-text-length-as-width"]

  /// The `index.tsv` kinds: fixtures reading ``floatName`` and fixtures reading ``textName``.
  enum Kind: String {
    case float
    case text
  }

  static var directory: URL {
    URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .appendingPathComponent("RcNativePlayerCoreTests/Fixtures/host-value-edges")
  }

  /// The fixture names of `kind`, from `index.tsv`'s `name<TAB>kind` rows.
  static func names(of kind: Kind) throws -> [String] {
    let index = try String(
      contentsOf: directory.appendingPathComponent("index.tsv"), encoding: .utf8)
    let rows = index.split(separator: "\n").map { $0.split(separator: "\t").map(String.init) }
    return rows.filter { $0.count == 2 && $0[1] == kind.rawValue }.map { $0[0] }
  }

  static func data(_ name: String) throws -> Data {
    try Data(contentsOf: directory.appendingPathComponent("\(name).rc"))
  }
}

/// Host strings for the text budget, each sized against a named limit.
enum NativeHostStrings {
  /// A four-byte character, the widest UTF-8 gets, so a string is long in bytes for its count.
  static let emoji = "\u{1F600}"

  /// 200,000 bytes, over the default 192 KiB of text one frame may lay out (`maximumTextBytes`):
  /// the emoji string of Kotlin's `RcHostValueEdgeRenderTest.LONG_TEXTS`, 50,000 emoji.
  static let overTheTextBudget = String(repeating: emoji, count: 50_000)

  /// A megabyte, the size Kotlin's `aMegabyteWordLaysOutInTime` writes: far past any document's
  /// own text, so only the frame's work budget bounds where it is shown.
  static let megabyteLength = 1_000_000

  /// `unit` repeated to a megabyte of UTF-16 units.
  static func megabyte(of unit: String) -> String {
    String(repeating: unit, count: megabyteLength / unit.utf16.count)
  }
}

// MARK: - Draw commands

/// Draw command snapshots as the core hands them to the renderers, for the canvas policy suites.
enum NativeTestDrawCommands {
  /// Any opaque colour: no policy under test reads it.
  static let paintColorARGB: UInt32 = 0xff00_00ff
  /// Any text size: no policy under test reads it.
  static let textSize: Float = 14

  /// A `kind` command over `values` with a 1-pixel fill paint unless told otherwise; `path` gives
  /// it one move to that point.
  static func command(
    _ kind: Int, _ values: [Float] = [], alpha: Float = 1, strokeWidth: Float = 1,
    isStroke: Bool = false, path: [Float]? = nil,
    offscreenTarget: NativeSwiftOffscreenTargetSnapshot? = nil
  ) -> NativeSwiftDrawCommandSnapshot {
    let elements =
      path.map { [NativeSwiftPathElementSnapshot(kind: NativeSwiftPathCommand.move, values: $0)] }
      ?? []
    return NativeSwiftDrawCommandSnapshot(
      kind: kind, values: values, colorARGB: paintColorARGB, alpha: alpha,
      strokeWidth: strokeWidth, isStroke: isStroke, strokeCap: .butt, strokeJoin: .miter,
      blendMode: .sourceOver, path: elements, pathWinding: .nonZero, image: nil,
      textureImageID: nil, textureTileModeX: 0, textureTileModeY: 0, shaderMatrix: nil,
      filterQuality: nil, usesComponentGeometry: false, gradient: nil, text: nil,
      textSize: textSize, textFlags: 0, unsetValueIndices: [], offscreenTarget: offscreenTarget)
  }

  static func rect(
    _ left: Float, _ top: Float, _ right: Float, _ bottom: Float, strokeWidth: Float = 1,
    isStroke: Bool = false, path: [Float]? = nil
  ) -> NativeSwiftDrawCommandSnapshot {
    command(
      NativeSwiftDrawKind.rect, [left, top, right, bottom], strokeWidth: strokeWidth,
      isStroke: isStroke, path: path)
  }

  /// The side of the bitmap a ``redirect(toBitmap:)`` draws into; any non-empty size.
  static let bitmapSide = 8

  /// A `DrawToBitmap` sending the draws after it to bitmap `bitmapID`, or back to the main canvas.
  static func redirect(toBitmap bitmapID: Int) -> NativeSwiftDrawCommandSnapshot {
    let side = bitmapID == NativeSwiftDrawToBitmapID.mainCanvas ? 0 : bitmapSide
    let target = NativeSwiftOffscreenTargetSnapshot(
      bitmapID: bitmapID, mode: 0, colorARGB: 0, width: side, height: side)
    return command(NativeSwiftDrawKind.drawToBitmap, offscreenTarget: target)
  }
}

// MARK: - Snapshots

extension NativeSwiftNodeSnapshot {
  /// The node `componentID` names in this subtree, depth first.
  func descendant(componentID: Int) -> NativeSwiftNodeSnapshot? {
    if self.componentID == componentID { return self }
    return children.lazy.compactMap { $0.descendant(componentID: componentID) }.first
  }

  /// Every draw command in this subtree.
  var subtreeCommands: [NativeSwiftDrawCommandSnapshot] {
    commands + children.flatMap(\.subtreeCommands)
  }
}
