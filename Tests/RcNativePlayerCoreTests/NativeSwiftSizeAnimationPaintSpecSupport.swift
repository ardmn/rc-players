import Foundation
import Testing

@testable @_spi(Conformance) @_spi(LayoutAnimation) import RcNativePlayerCore

/// A document whose box `boxID` the host measures, `ComponentValue` writing its width into
/// `widthID`, and canvas `canvasID`: the frame a size animation paints, laid out at one width and
/// shown at another (AndroidX Component.java:822-846@eea249910d72).
enum SizeAnimationPaintSpec {
  static let boxID = 5
  static let canvasID = 16
  static let widthID = 90
  /// Any box height: the specs move widths.
  static let boxHeight: Float = 40
  /// The width the box is laid out at (the motion's target) and the width it shows mid-motion.
  static let laidOutWidth: Float = 40
  static let shownWidth: Float = 60

  static func box(width: Float) -> [Int: NativeSwiftMeasuredSize] {
    [boxID: NativeSwiftMeasuredSize(width: width, height: boxHeight)]
  }

  /// A session over `values`, then a root holding the box, a canvas of `draws` and what `beside`
  /// writes, laid out once with the box `laidOutWidth` wide.
  static func laidOutSession(
    values: (Writer) -> Void, canvas draws: (Writer) -> Void,
    besideTheCanvas beside: (Writer) -> Void = { _ in }
  ) throws -> NativeSwiftDocumentSession {
    let session = try NativeSwiftDocumentSession.open(
      data: ResolutionTestDocument.data(side: ResolutionTestDocument.largeSide) { document in
        document.componentWidth(of: boxID, into: widthID)
        values(document)
        document.root { root in
          root.box(componentID: boxID)
          root.canvas(componentID: canvasID, draws)
          beside(root)
        }
      })
    _ = try session.snapshot(measuredComponents: box(width: laidOutWidth))
    return session
  }

  /// The commands `componentID` draws when the frame shows the box `width` wide, as a host draws
  /// them: the paint pass's commands, else the laid-out ones.
  static func hostPaint(
    _ session: NativeSwiftDocumentSession, of componentID: Int = canvasID, boxWidth width: Float
  ) throws -> [NativeSwiftDrawCommandSnapshot] {
    let painted = try session.paintCommands(shownComponents: box(width: width))
    return try painted[componentID] ?? laidOutCommands(session, of: componentID)
  }

  /// The commands `componentID` draws in a layout of `session` at the laid-out width.
  static func laidOutCommands(
    _ session: NativeSwiftDocumentSession, of componentID: Int = canvasID
  ) throws -> [NativeSwiftDrawCommandSnapshot] {
    let snapshot = try session.snapshot(measuredComponents: box(width: laidOutWidth))
    return try #require(node(componentID, in: snapshot.root)).commands
  }

  static func node(_ componentID: Int, in root: NativeSwiftNodeSnapshot) -> NativeSwiftNodeSnapshot?
  {
    root.componentID == componentID
      ? root : root.children.lazy.compactMap { node(componentID, in: $0) }.first
  }

  /// The right edges of the rects drawn from x 0: the registers each rect reads.
  static func rectRightEdges(_ commands: [NativeSwiftDrawCommandSnapshot]) -> [Float] {
    let rightEdge = 2
    return commands.filter { $0.kind == NativeSwiftDrawKind.rect }.map { $0.values[rightEdge] }
  }
}

extension Writer {
  /// `PathData` `pathID`: a move to `points[0]`, then a line to each later point; each line carries
  /// the two legacy padding words AndroidX writes before its arguments.
  func polyline(_ pathID: Int, through points: [(x: Float, y: Float)]) {
    let legacyPadding = [0, 0]
    var words: [Int] = []
    for (index, point) in points.enumerated() {
      let command = index == 0 ? NativeSwiftPathCommand.move : NativeSwiftPathCommand.line
      words.append(Writer.nanReference(command))
      if command != NativeSwiftPathCommand.move { words += legacyPadding }
      words += [Writer.literal(point.x), Writer.literal(point.y)]
    }
    u8(NativeSwiftWireOpcode.dataPath).int(pathID).int(words.count)
    for word in words { int(word) }
  }

  /// `DrawPath` of the path whose id the integer at `selectorID` holds (PaintOperation.java:88-94).
  func drawPath(selectedBy selectorID: Int) {
    u8(NativeSwiftWireOpcode.drawPath)
      .int(NativeSwiftPaintOperationID.pointerDereference | selectorID)
  }

  /// An inline RAW8888 bitmap `bitmapID`, `side` x `side`, every pixel opaque black.
  func opaqueBitmap(_ bitmapID: Int, side: Int) {
    let halfWordBits = 16
    let opaqueBlackPixel: [UInt8] = [0, 0, 0, 0xff]
    let pixels = Array(repeating: opaqueBlackPixel, count: side * side).flatMap { $0 }
    u8(NativeSwiftWireOpcode.dataBitmap).int(bitmapID)
      .int(NativeSwiftBitmapType.raw8888 << halfWordBits | side).int(side)
      .int(pixels.count).raw(Data(pixels))
  }

  /// `DrawBitmapScaled` of all of `bitmapID` into `destination` (`[left, top, right, bottom]`)
  /// with the text at `descriptionID` as its content description.
  func drawScaledBitmap(
    _ bitmapID: Int, side: Float, into destination: [FloatWord], describedBy descriptionID: Int
  ) {
    let wholeSource: [FloatWord] = [.literal(0), .literal(0), .literal(side), .literal(side)]
    let noScaleFactor: Float = 1
    u8(NativeSwiftWireOpcode.drawBitmapScaled).int(bitmapID)
    for edge in wholeSource + destination { int(edge.wireWord) }
    int(NativeSwiftImageScaleType.fillBounds).float(noScaleFactor).int(descriptionID)
  }

  /// `ImageLayout` `componentID` of `bitmapID`, scaled to fill a `width` x `height` box, painted
  /// at the alpha `alpha` gives (ImageLayout.java:299-305@eea249910d72).
  func image(componentID: Int, bitmapID: Int, alpha: FloatWord, width: Float, height: Float) {
    container({ image in
      image.width(.literal(width))
      image.height(.literal(height))
    }) {
      $0.u8(NativeSwiftWireOpcode.layoutImage).int(componentID)
        .int(ResolutionTestDocument.noLayoutAnimation).int(bitmapID)
        .int(NativeSwiftImageScaleType.fillBounds).int(alpha.wireWord)
    }
  }
}

/// A seeded SplitMix64 generator, so a failing generated case replays from its seed.
struct SeededGenerator: RandomNumberGenerator {
  private var state: UInt64

  init(seed: UInt64) { state = seed }

  mutating func next() -> UInt64 {
    let (golden, mixFirst, mixSecond): (UInt64, UInt64, UInt64) = (
      0x9E37_79B9_7F4A_7C15, 0xBF58_476D_1CE4_E5B9, 0x94D0_49BB_1331_11EB
    )
    state &+= golden
    var mixed = state
    mixed = (mixed ^ (mixed >> 30)) &* mixFirst
    mixed = (mixed ^ (mixed >> 27)) &* mixSecond
    return mixed ^ (mixed >> 31)
  }
}
