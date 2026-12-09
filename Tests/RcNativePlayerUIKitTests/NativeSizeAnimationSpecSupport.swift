import CoreGraphics
import Foundation
import ImageIO
import RcNativePlayerTestDocuments
import Testing

@testable import RcNativePlayerCore

/// The documents the host size-animation spec cells open, all `sizeAnimationDocumentSize` large.
enum SizeAnimationSpecDocuments {
  static let widthName = "specWidth"
  static let heightName = "specHeight"
  static let widthID = 590
  static let heightID = 591
  static let measuredWidthID = 592
  static let alphaID = 593
  static let textStringID = 594
  static let imageID = 30
  static let bitmapID = 31
  static let textID = 12
  static let boxID = NativeTestDocuments.boxID
  static let imageSide: Float = 40
  static let bitmapSide = 4
  /// The image's alpha is the box's width over this (AndroidX ImageLayout.java:76 reads it).
  static let alphaPerWidth: Float = 100
  /// Any height that shows the box.
  static let boxHeight: Float = 10
  static let fontSize: Float = 16
  /// Wide enough to show a text grown to `SizeAnimatingTextCell.grownWidth`.
  static let textDocumentSize = CGSize(width: 240, height: 100)
  private static let normalStyle = 0
  private static let normalWeight: Float = 400
  private static let noFontFamily = -1
  private static let noLayoutAnimation = -1
  /// `DIV`: asNan(0x310_000 + 4), AnimatedFloatExpression.java:35,47 and Utils.java:34-35.
  private static let divideOperatorWord: UInt32 = 0xff80_0000 | (0x310_000 + 4)

  /// Box `boxID` as wide as the float named `widthName` (`initialWidth` until written), and image
  /// `imageID`, an opaque black square painted at alpha = the box's measured width / 100.
  static func imageWithAlphaFromABoxWidth(initialWidth: Float) throws -> Data {
    typealias Op = NativeSwiftWireOpcode
    let wire = documentWire()
    declareNamedFloat(wire, widthID, name: widthName, initialValue: initialWidth)
    wire.u8(Op.componentValue).int(NativeSwiftComponentValueType.width).int(boxID)
      .int(measuredWidthID)
    let alphaWords: [NativeTestDocuments.FloatWord] = [
      .variable(measuredWidthID), .literal(alphaPerWidth), .raw(divideOperatorWord),
    ]
    wire.u8(Op.animatedFloat).int(alphaID).int(alphaWords.count)
    for alphaWord in alphaWords { wire.int(alphaWord.bits) }
    wire.inlinePNG(
      id: bitmapID, try opaqueBlackPNG(side: bitmapSide), width: bitmapSide, height: bitmapSide)
    wire.beginRoot()
    wire.box(id: boxID, size: reference(widthID), height: boxHeight)
    wire.u8(Op.layoutImage).int(imageID).int(noLayoutAnimation).int(bitmapID)
      .int(NativeSwiftImageScaleType.fillBounds).float(reference(alphaID))
    exactSize(wire, width: imageSide, height: imageSide)
    wire.end(2)
    return wire.data
  }

  /// Text `textID` showing `content` in black, `alignment`, `overflow`, at most `maximumLines`
  /// lines, as wide as the float named `widthName` and as tall as the one named `heightName`.
  static func text(
    _ content: String, alignment: NativeSwiftTextAlignment, overflow: Int, maximumLines: Int,
    width: Float, height: Float
  ) -> Data {
    typealias Op = NativeSwiftWireOpcode
    let wire = documentWire(size: textDocumentSize)
    wire.u8(Op.dataText).int(textStringID).utf8(content)
    declareNamedFloat(wire, widthID, name: widthName, initialValue: width)
    declareNamedFloat(wire, heightID, name: heightName, initialValue: height)
    wire.beginRoot()
    wire.u8(Op.layoutText).int(textID).int(noLayoutAnimation).int(textStringID)
      .int(NativeTestDocuments.opaqueBlack)
    wire.float(fontSize).int(normalStyle).float(normalWeight).int(noFontFamily)
      .int(alignment.rawValue).int(overflow).int(maximumLines)
    exactSize(wire, width: reference(widthID), height: reference(heightID))
    wire.end(2)
    return wire.data
  }

  /// A PNG `side` x `side`, every pixel opaque black.
  static func opaqueBlackPNG(side: Int) throws -> Data {
    let bytesPerPixel = 4
    let bitsPerComponent = 8
    let opaqueBlackPixel: [UInt8] = [0, 0, 0, 0xff]
    let pixels = Array(repeating: opaqueBlackPixel, count: side * side).flatMap { $0 }
    let provider = try #require(CGDataProvider(data: Data(pixels) as CFData))
    let image = try #require(
      CGImage(
        width: side, height: side, bitsPerComponent: bitsPerComponent,
        bitsPerPixel: bitsPerComponent * bytesPerPixel, bytesPerRow: side * bytesPerPixel,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
        provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
    let png = NSMutableData()
    let destination = try #require(
      CGImageDestinationCreateWithData(png as CFMutableData, "public.png" as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, nil)
    try #require(CGImageDestinationFinalize(destination))
    return png as Data
  }

  /// A float that stands for variable `variableID`'s value wherever the wire takes a float.
  static func reference(_ variableID: Int) -> Float {
    Float(bitPattern: NativeTestWire.floatReferencePrefix | UInt32(variableID))
  }

  private static func documentWire(size: CGSize = sizeAnimationDocumentSize) -> NativeTestWire {
    let wire = NativeTestWire()
    wire.header(width: Int(size.width), height: Int(size.height))
    return wire
  }

  private static func declareNamedFloat(
    _ wire: NativeTestWire, _ variableID: Int, name: String, initialValue: Float
  ) {
    wire.u8(NativeSwiftWireOpcode.dataFloat).int(variableID).float(initialValue)
      .named(variableID, NativeTestWire.NamedType.float, name)
  }

  private static func exactSize(_ wire: NativeTestWire, width: Float, height: Float) {
    wire.u8(NativeSwiftWireOpcode.modifierWidth).int(NativeSwiftDimensionType.exact).float(width)
    wire.u8(NativeSwiftWireOpcode.modifierHeight).int(NativeSwiftDimensionType.exact)
      .float(height)
  }
}

/// A drawing read back as premultiplied RGBA pixels, one per point, rows from the top.
struct RenderedPixels {
  typealias Pixel = (red: UInt8, green: UInt8, blue: UInt8, alpha: UInt8)

  private static let bytesPerPixel = 4
  private static let bitsPerComponent = 8
  /// A channel difference below this is antialiasing noise against the background, not ink.
  private static let inkThreshold = 8
  static let channelMaximum: Float = 255

  let width: Int
  let height: Int
  private let bytes: [UInt8]

  /// Runs `draw` on a transparent `size` bitmap whose user space is y-up, as Core Graphics' is.
  init(size: CGSize, draw: (CGContext) throws -> Void) throws {
    width = Int(size.width.rounded(.up))
    height = Int(size.height.rounded(.up))
    var bitmap = [UInt8](repeating: 0, count: max(width * height, 0) * Self.bytesPerPixel)
    let (width, height) = (width, height)
    try bitmap.withUnsafeMutableBytes { buffer in
      let context = try #require(
        CGContext(
          data: buffer.baseAddress, width: width, height: height,
          bitsPerComponent: Self.bitsPerComponent, bytesPerRow: width * Self.bytesPerPixel,
          space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
      try draw(context)
    }
    bytes = bitmap
  }

  func pixel(column: Int, row: Int) -> Pixel {
    let offset = (row * width + column) * Self.bytesPerPixel
    return (bytes[offset], bytes[offset + 1], bytes[offset + 2], bytes[offset + 3])
  }

  private var allPixels: [Pixel] {
    (0..<height).flatMap { row in (0..<width).map { pixel(column: $0, row: row) } }
  }

  /// The most frequent pixel: what the drawing shows where nothing is painted.
  var background: Pixel {
    let counts = Dictionary(grouping: allPixels, by: Self.key).mapValues(\.count)
    let key = counts.max { $0.value < $1.value }?.key ?? 0
    return (
      UInt8(key >> 24 & 0xff), UInt8(key >> 16 & 0xff), UInt8(key >> 8 & 0xff), UInt8(key & 0xff)
    )
  }

  private static func key(_ pixel: Pixel) -> UInt32 {
    UInt32(pixel.red) << 24 | UInt32(pixel.green) << 16 | UInt32(pixel.blue) << 8
      | UInt32(pixel.alpha)
  }

  private static func differs(_ pixel: Pixel, from background: Pixel) -> Bool {
    let channels = [
      (pixel.red, background.red), (pixel.green, background.green),
      (pixel.blue, background.blue), (pixel.alpha, background.alpha),
    ]
    return channels.contains { abs(Int($0.0) - Int($0.1)) >= inkThreshold }
  }

  /// The box around every pixel that differs from `background`, rows from the top; nil if none.
  func ink(against background: Pixel? = nil) -> CGRect? {
    let background = background ?? self.background
    var columns: [Int] = []
    var rows: [Int] = []
    for row in 0..<height {
      for column in 0..<width where Self.differs(pixel(column: column, row: row), from: background)
      {
        columns.append(column)
        rows.append(row)
      }
    }
    guard let left = columns.min(), let right = columns.max(), let top = rows.min(),
      let bottom = rows.max()
    else { return nil }

    return CGRect(x: left, y: top, width: right + 1 - left, height: bottom + 1 - top)
  }

  /// The box around the opaque black paint inside `region`, rows from the top; nil if none.
  func blackPaint(within region: CGRect) -> CGRect? {
    let columns = max(Int(region.minX), 0)..<min(Int(region.maxX.rounded(.up)), width)
    let rows = max(Int(region.minY), 0)..<min(Int(region.maxY.rounded(.up)), height)
    let painted = rows.flatMap { row in
      columns.filter { Self.isOpaqueBlack(pixel(column: $0, row: row)) }.map {
        (column: $0, row: row)
      }
    }
    guard let left = painted.map(\.column).min(), let right = painted.map(\.column).max(),
      let top = painted.map(\.row).min(), let bottom = painted.map(\.row).max()
    else { return nil }

    return CGRect(x: left, y: top, width: right + 1 - left, height: bottom + 1 - top)
  }

  /// Black paint at more than half coverage: dark and mostly opaque.
  private static func isOpaqueBlack(_ pixel: Pixel) -> Bool {
    let halfCoverage = UInt8(channelMaximum / 2)
    return pixel.alpha > halfCoverage && max(pixel.red, pixel.green, pixel.blue) < halfCoverage
  }

  /// The largest alpha a black paint shows over `background`: from the alpha channel over a
  /// transparent background, else from how far it darkens the background's brightest channel.
  func largestBlackPaintAlpha() throws -> Float {
    let background = self.background
    let backgroundChannels = [background.red, background.green, background.blue]
    let brightest = try #require(
      backgroundChannels.indices.max {
        backgroundChannels[$0] < backgroundChannels[$1]
      })
    let opaqueBackground = background.alpha > 0
    try #require(!opaqueBackground || backgroundChannels[brightest] > 0, "black on black")
    return allPixels.map { pixel in
      if !opaqueBackground { return Float(pixel.alpha) / Self.channelMaximum }
      let channels = [pixel.red, pixel.green, pixel.blue]
      return 1 - Float(channels[brightest]) / Float(backgroundChannels[brightest])
    }.max() ?? 0
  }
}

/// One cell of the size-animating text matrix: AndroidX TextLayout.java:339-381@eea249910d72.
struct SizeAnimatingTextCell: CustomTestStringConvertible, Sendable {
  enum Lines: CaseIterable, Sendable { case one, many }
  enum Axis: CaseIterable, Sendable {
    /// 80 -> 200 wide, 80 tall: read at `widthMidMotionSeconds`.
    case width
    /// 80 wide, 80 -> 0 tall: read at `heightMidMotionSeconds`.
    case height
  }

  let lines: Lines
  let overflow: Int
  let rightToLeft: Bool
  let alignment: NativeSwiftTextAlignment
  let axis: Axis

  static let overflows = [
    NativeSwiftTextOverflow.clip, NativeSwiftTextOverflow.visible, NativeSwiftTextOverflow.ellipsis,
  ]
  static let alignments: [NativeSwiftTextAlignment] = [.start, .center, .end]
  static let all: [SizeAnimatingTextCell] = Lines.allCases.flatMap { lines in
    overflows.flatMap { overflow in
      [false, true].flatMap { rightToLeft in
        alignments.flatMap { alignment in
          Axis.allCases.map {
            SizeAnimatingTextCell(
              lines: lines, overflow: overflow, rightToLeft: rightToLeft, alignment: alignment,
              axis: $0)
          }
        }
      }
    }
  }

  static let initialSide: Float = 80
  static let grownWidth: Float = 200
  static let collapsedHeight: Float = 0
  /// Inside the default 300 ms motion (AnimationSpec.java:43): about 90 wide, about 73 tall.
  static let widthMidMotionSeconds: TimeInterval = 0.05
  /// Late enough that the collapsing box is shorter than two lines.
  static let heightMidMotionSeconds: TimeInterval = 0.15
  /// Glyph side bearings and pixel rounding.
  static let tolerance: CGFloat = 2

  /// Three 16 pt words, one a line at 80 pt and all on one line at 200 pt.
  static let threeLineText = "MMMM MMMM MMMM"
  static let threeLines = 3

  /// One 16 pt word, narrower than every shown width; or words that wrap at 80 pt and fit one
  /// line at 200 pt.
  var content: String {
    switch (lines, rightToLeft) {
    case (.one, false): "MMMM"
    case (.one, true): "שלום"
    case (.many, false): Self.threeLineText
    case (.many, true): "שלום שלום שלום שלום"
    }
  }
  var maximumLines: Int { lines == .one ? 1 : Self.threeLines }
  var midMotionSeconds: TimeInterval {
    axis == .width ? Self.widthMidMotionSeconds : Self.heightMidMotionSeconds
  }
  var written: (name: String, value: Float) {
    axis == .width
      ? (SizeAnimationSpecDocuments.widthName, Self.grownWidth)
      : (SizeAnimationSpecDocuments.heightName, Self.collapsedHeight)
  }

  var document: Data {
    SizeAnimationSpecDocuments.text(
      content, alignment: alignment, overflow: overflow, maximumLines: maximumLines,
      width: Self.initialSide, height: Self.initialSide)
  }

  var testDescription: String {
    let overflowName = [
      NativeSwiftTextOverflow.clip: "clip", NativeSwiftTextOverflow.visible: "visible",
      NativeSwiftTextOverflow.ellipsis: "ellipsis",
    ][overflow, default: "\(overflow)"]
    return "\(lines) \(overflowName) \(rightToLeft ? "RTL" : "LTR") \(alignment) \(axis)"
  }

  /// Whether AndroidX draws this cell as one run: a one-line text, or lines that fit the target
  /// width on one line (TextLayout.java:532: only a text wider than its target wraps).
  var drawsOneRun: Bool { lines == .one || axis == .width }

  /// Where the run or lines whose `reference` ink sat in `referenceBox` go in the shown `box`,
  /// unclipped: laid out once at the target (TextLayout.java:505-570), the run placed by
  /// TextLayout.java:339-353 in the shown content width, by the alignment and not the direction.
  func runInk(reference: CGRect, in referenceBox: CGRect, shownIn box: CGRect) -> CGRect {
    let runStart: CGFloat =
      switch alignment {
      case .center: (box.width - reference.width) / 2
      case .end, .right: box.width - reference.width
      default: 0
      }
    let x = drawsOneRun ? box.minX + runStart : reference.minX - referenceBox.minX + box.minX
    return CGRect(
      x: x, y: reference.minY - referenceBox.minY + box.minY, width: reference.width,
      height: reference.height)
  }

  /// A line's ink is at most this many font sizes tall; two lines are taller.
  static let oneLineInkInFontSizes: CGFloat = 1.5

  /// How the `visible` ink in the shown `box` differs from what TextLayout.java paints there,
  /// given the text's `reference` ink in `referenceBox` on a frame where nothing clips it;
  /// empty when it matches.
  func violations(
    box: CGRect, reference: CGRect?, referenceBox: CGRect, visible: CGRect?
  ) -> [String] {
    guard let reference else { return ["the reference frame inks nothing"] }
    let oneLineHeight = CGFloat(SizeAnimationSpecDocuments.fontSize) * Self.oneLineInkInFontSizes
    if drawsOneRun && reference.height > oneLineHeight {
      return ["the text wraps at its target, a run is expected: \(reference)"]
    }
    let unclipped = runInk(reference: reference, in: referenceBox, shownIn: box)
    guard let visible else { return ["shows nothing, the lines are at \(unclipped)"] }

    let tolerance = Self.tolerance
    if drawsOneRun {
      // TextLayout.java:367-381: a run clips to the shown content box only when wider than it.
      let expected =
        unclipped.width > box.width + tolerance ? unclipped.intersection(box) : unclipped
      let edges = [
        (visible.minX, expected.minX), (visible.maxX, expected.maxX),
        (visible.maxY, expected.maxY),
      ]
      return edges.contains { abs($0.0 - $0.1) > tolerance }
        ? ["shows \(visible), expected \(expected)"] : []
    }
    // TextLayout.java:355-366: wrapped lines clip to the shown box unless VISIBLE.
    if overflow == NativeSwiftTextOverflow.visible {
      return visible.maxY < unclipped.maxY - tolerance
        ? ["VISIBLE lines cut at \(visible.maxY), they reach \(unclipped.maxY)"] : []
    }
    return visible.maxY > box.maxY + tolerance
      ? ["lines reach \(visible.maxY), the box ends at \(box.maxY)"] : []
  }
}
