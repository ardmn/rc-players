import Foundation
import Testing

@testable @_spi(Conformance) @_spi(LayoutAnimation) import RcNativePlayerCore

/// Each cell of `CanvasWireOrderMatrix` paints, frame by frame, the rects AndroidX remote-core
/// painted for the same document and host inputs. The goldens in `Fixtures/androidx-goldens` come
/// from scripts/canvas-androidx-goldens/generate_goldens.py, which runs the real remote-core.
@Suite struct NativeSwiftCanvasAndroidXDifferentialTests {
  typealias Matrix = CanvasWireOrderMatrix

  /// One AndroidX paint: the box's laid-out (target) and shown widths, nil without a layout, and
  /// each rect as `[left, top, right, bottom, stroke width or nil before any PaintData]`.
  struct GoldenPaint: Decodable {
    let frame: Int
    let timeMs: Int
    let layoutWidth: Float?
    let shownWidth: Float?
    let rects: [[Float?]]
  }

  struct GoldenDocument: Decodable {
    let name: String
    /// The base64 wire bytes the goldens were recorded from.
    let document: String
    /// What remote-core threw, if it refused the document.
    let error: String?
    let paints: [GoldenPaint]
  }

  struct Goldens: Decodable {
    let androidxRevision: String
    let documents: [GoldenDocument]
  }

  /// Float32 evaluation order differs between the players; a thousandth of a pixel is far below
  /// anything visible and above float32 rounding of the values here (at most a few thousand).
  static let tolerance: Float = 0.001
  /// The environment variable naming a directory to write every cell's document and events into,
  /// for the golden generator.
  static let documentsDirectoryVariable = "RC_CANVAS_ANDROIDX_DOCUMENTS"
  private static let millisecondsPerSecond: Double = 1_000
  private static let strokeWidthIndex = 4

  /// The goldens of every writer kind, by cell name.
  static let goldens: Result<[String: GoldenDocument], any Error> = Result {
    try Matrix.WriterKind.allCases.reduce(into: [:]) { byName, writer in
      let json = try NativeTestFixtures.data("androidx-goldens/\(writer.rawValue).json")
      for golden in try JSONDecoder().decode(Goldens.self, from: json).documents {
        byName[golden.name] = golden
      }
    }
  }

  /// What a Swift frame drew, in the golden's rect layout.
  static func rects(_ commands: [NativeSwiftDrawCommandSnapshot]) -> [[Float]] {
    commands.filter { $0.kind == NativeSwiftDrawKind.rect }.map {
      Array($0.values.prefix(strokeWidthIndex)) + [$0.strokeWidth]
    }
  }

  /// The two classes of cells where the Swift player deliberately differs from AndroidX in motion
  /// (model M', approved by Ardmn 2026-12-10). Both are AndroidX pass-count artifacts: remote-core
  /// evaluates a canvas once per layout or paint pass, so a frame mid-motion runs it two or three
  /// times (review-kit/research/androidx-matrix-cells.md, cell 1).
  enum R40Deviation {
    /// A self-referencing or cyclic step steps once per frame, by AndroidX's growth per frame at
    /// rest, where AndroidX steps once per pass.
    case counterStepsOncePerFrame
    /// A chain of two forward writes draws its value settled at the shown width, where AndroidX
    /// needs three paints to settle at rest and lags a frame in motion.
    case chainDrawsItsSettledValue

    static let reason: Comment = "R40: AndroidX pass-count artifact, not copied"

    init?(_ cell: Matrix.Cell) {
      switch cell.writer {
      case .selfCounter, .cycle: self = .counterStepsOncePerFrame
      case .forwardChain: self = .chainDrawsItsSettledValue
      default: return nil
      }
    }
  }

  /// The cells compared by their `R40Deviation` instead of exactly.
  static let r40DeviationCells = Matrix.cells.filter { R40Deviation($0) != nil }

  /// Whether `drawn` matches the golden rect `expected`; a nil stroke width is not compared.
  static func matches(_ drawn: [Float], _ expected: [Float?]) -> Bool {
    drawn.count == expected.count
      && zip(drawn, expected).allSatisfy { value, golden in
        golden.map { abs(value - $0) <= tolerance } ?? true
      }
  }

  /// `[a, b]` per component: nil where either is nil.
  private static func combine(
    _ first: [[Float?]], _ second: [[Float?]], _ rule: (Float, Float) -> Float
  ) -> [[Float?]] {
    zip(first, second).map { firstRect, secondRect in
      zip(firstRect, secondRect).map { firstValue, secondValue in
        firstValue.flatMap { value in secondValue.map { rule(value, $0) } }
      }
    }
  }

  /// What the Swift player draws at `paints[index]`; nil when the frame is not compared: in an
  /// `R40Deviation` cell, a frame after a host event in motion, where AndroidX's value is the
  /// pass-count artifact itself.
  static func expectedRects(
    _ cell: Matrix.Cell, _ paints: [GoldenPaint], index: Int, previousDrawn: [[Float]]?
  ) -> [[Float?]]? {
    let paint = paints[index]
    guard let deviation = R40Deviation(cell) else { return paint.rects }
    let hasEvents = !Matrix.events(of: cell, beforeFrame: Matrix.eventFrames[0]).isEmpty
    guard let resize = paints.firstIndex(where: { $0.layoutWidth != paints[0].layoutWidth }),
      let settledAtRest = paints[safe: resize - 1], let finalPaint = paints.last
    else {
      return deviation == .chainDrawsItsSettledValue ? paints.last?.rects : paint.rects
    }
    switch deviation {
    case .counterStepsOncePerFrame:
      if index < resize { return paint.rects }
      if hasEvents && paint.frame >= Matrix.eventFrames[1] { return nil }
      guard let previousDrawn, let beforeSettled = paints[safe: resize - 2] else { return nil }
      let growth = combine(settledAtRest.rects, beforeSettled.rects, -)
      return combine(previousDrawn.map { $0.map(Optional.some) }, growth, +)
    case .chainDrawsItsSettledValue:
      if hasEvents {
        return (Matrix.eventFrames[0]..<paints[resize].frame).contains(paint.frame)
          ? settledAtRest.rects : nil
      }
      guard let shown = paint.shownWidth, let restWidth = settledAtRest.shownWidth,
        let finalWidth = finalPaint.shownWidth
      else { return nil }
      // The chain is affine in the width, so two settled AndroidX paints give every width.
      let fraction = (shown - restWidth) / (finalWidth - restWidth)
      return combine(settledAtRest.rects, finalPaint.rects) { atRest, atFinal in
        atRest + (atFinal - atRest) * fraction
      }
    }
  }

  /// Replays `cell` as the golden's frames: the host events, a layout at the golden's laid-out
  /// width, then a paint at its shown width; returns the first differing frame, if any.
  static func firstDifference(_ cell: Matrix.Cell, _ golden: GoldenDocument) throws -> String? {
    let session = try NativeSwiftDocumentSession.open(data: Matrix.document(cell))
    var previousDrawn: [[Float]]?
    for (index, paint) in golden.paints.enumerated() {
      let timeSeconds = Double(paint.timeMs) / millisecondsPerSecond
      for event in Matrix.events(of: cell, beforeFrame: paint.frame) {
        switch event {
        case .write(let value): _ = session.setFloat(value, for: Matrix.hostVariableName)
        case .click: _ = try session.click(componentID: Matrix.clickBoxID, timeSeconds: timeSeconds)
        }
      }
      let drawn = try rects(frameCommands(session, paint, timeSeconds: timeSeconds))
      let expected = expectedRects(
        cell, golden.paints, index: index, previousDrawn: previousDrawn)
      previousDrawn = drawn
      guard let expected else { continue }
      if drawn.count != expected.count || !zip(drawn, expected).allSatisfy(matches) {
        return "frame \(paint.frame) (layout \(paint.layoutWidth.map { "\($0)" } ?? "-"), shown "
          + "\(paint.shownWidth.map { "\($0)" } ?? "-")): expected \(expected), Swift \(drawn)"
      }
    }
    return nil
  }

  private static func frameCommands(
    _ session: NativeSwiftDocumentSession, _ paint: GoldenPaint, timeSeconds: TimeInterval
  ) throws -> [NativeSwiftDrawCommandSnapshot] {
    guard let layoutWidth = paint.layoutWidth, let shownWidth = paint.shownWidth else {
      return try session.snapshot(timeSeconds: timeSeconds, measuredComponents: [:])
        .allDrawCommands
    }
    let laidOut = try session.snapshot(
      timeSeconds: timeSeconds, measuredComponents: box(width: layoutWidth))
    let shown = try session.paintCommands(shownComponents: box(width: shownWidth))
    if let painted = shown[Matrix.canvasID] ?? shown[Matrix.canvasContentID] { return painted }
    let canvas = try #require(SizeAnimationPaintSpec.node(Matrix.canvasID, in: laidOut.root))
    return subtreeCommands(canvas)
  }

  /// The canvas's commands and those of the content node it holds, depth first.
  private static func subtreeCommands(
    _ node: NativeSwiftNodeSnapshot
  ) -> [NativeSwiftDrawCommandSnapshot] {
    node.commands + node.children.flatMap(subtreeCommands)
  }

  private static func box(width: Float) -> [Int: NativeSwiftMeasuredSize] {
    [Matrix.boxID: NativeSwiftMeasuredSize(width: width, height: Matrix.componentHeight)]
  }

  @Test(arguments: Matrix.cells)
  func aCellPaintsTheRectsAndroidXPaints(_ cell: Matrix.Cell) throws {
    let golden = try #require(try Self.goldens.get()[cell.name], "no golden: regenerate")
    try #require(
      golden.document == Matrix.document(cell).base64EncodedString(),
      "the document changed since the goldens were recorded: regenerate")
    try #require(golden.error == nil, "AndroidX refused the document: \(golden.error ?? "")")

    let difference = try Self.firstDifference(cell, golden)

    let deviation = R40Deviation(cell).map { _ in " (\(R40Deviation.reason))" } ?? ""
    #expect(difference == nil, "\(difference ?? "")\(deviation)")
  }

  /// A chain's expected values interpolate two settled AndroidX paints: the last at rest before
  /// the motion and the last one.
  @Test(arguments: r40DeviationCells.filter { R40Deviation($0) == .chainDrawsItsSettledValue })
  func aChainGoldenSettlesBeforeTheMotionAndAfterIt(_ cell: Matrix.Cell) throws {
    let paints = try #require(try Self.goldens.get()[cell.name]).paints
    let resize = paints.firstIndex { $0.layoutWidth != paints[0].layoutWidth } ?? paints.count

    #expect(paints[resize - 1].rects == paints[resize - 2].rects)
    #expect(paints[paints.count - 1].rects == paints[paints.count - 2].rects)
  }

  @Test func everyGoldenIsACellOfTheMatrix() throws {
    let cellNames = Set(Matrix.cells.map(\.name))

    #expect(Set(try Self.goldens.get().keys) == cellNames)
  }

  /// Not a check: writes each cell's `<name>.rc` and `<name>.events` (lines `<frame> write
  /// <value>` or `<frame> click`) when the generator sets `documentsDirectoryVariable`.
  @Test(.enabled(if: ProcessInfo.processInfo.environment[documentsDirectoryVariable] != nil))
  func writeDocumentsForTheGoldenGenerator() throws {
    let directory = URL(
      fileURLWithPath: try #require(
        ProcessInfo.processInfo.environment[Self.documentsDirectoryVariable]))
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    for cell in Matrix.cells {
      try Matrix.document(cell).write(to: directory.appendingPathComponent("\(cell.name).rc"))
      let lines = Matrix.eventFrames.flatMap { frame in
        Matrix.events(of: cell, beforeFrame: frame).map { event in
          switch event {
          case .write(let value): "\(frame) write \(value)"
          case .click: "\(frame) click"
          }
        }
      }
      let events = lines.map { $0 + "\n" }.joined()
      try Data(events.utf8).write(to: directory.appendingPathComponent("\(cell.name).events"))
    }
  }
}

extension Array {
  fileprivate subscript(safe index: Int) -> Element? {
    indices.contains(index) ? self[index] : nil
  }
}
