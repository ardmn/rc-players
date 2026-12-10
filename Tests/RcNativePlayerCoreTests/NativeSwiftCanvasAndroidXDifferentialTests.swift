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
    /// The texts drawn, for a document that draws any.
    let texts: [String]?
    /// The ids of the paths drawn, for a document that draws any.
    let paths: [Int]?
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

  /// The one deliberate difference (Ardmn, 2026-12-10): AndroidX steps a canvas counter once per
  /// pass, two or three times a frame around a motion (androidx-matrix-cells.md cell 1); Swift once.
  static let r40Reason: Comment = "R40: AndroidX pass-count artifact, not copied"

  /// Whether `cell`'s canvas holds a self-referencing or cyclic step: a counter.
  static func hasCounter(_ cell: Matrix.Cell) -> Bool {
    cell.writer == .selfCounter || cell.writer == .cycle
  }

  /// The cells compared under `r40Reason` on AndroidX's extra-pass frames; every other frame of
  /// them, and every frame of every other cell, matches AndroidX.
  static let r40DeviationCells = Matrix.cells.filter(hasCounter)

  /// The second deliberate difference (coordinator, 2026-12-10).
  static let rootOnceAtLoadReason: Comment =
    "R40: View player applies root ops once at load; AndroidX intent is wire order (b618c2fa5d64, RcPlayerImperativeExpressionTest.kt:84-96)"

  /// Root cells whose View-player golden is frozen at load: each expects its canvasInLayout cell's
  /// rects at rest (a canvas runs its ops in wire order each paint), from the frame those settle.
  static let rootOnceAtLoadCells: Set<String> = [
    "drawingAtRoot-forwardChain-none-matrixProductAfter",
    "drawingAtRoot-forwardChain-none-matrixProductBefore",
    "drawingAtRoot-forwardChain-none-paintDataBefore",
    "drawingAtRoot-imageAttribute-none-matrixProductAfter",
    "drawingAtRoot-imageAttribute-none-matrixProductBefore",
    "drawingAtRoot-imageAttribute-none-paintDataBefore",
    "drawingAtRoot-inCanvasConstant-none-matrixProductBefore",
    "drawingAtRoot-matrixProduct-none-matrixProductBefore",
    "drawingAtRoot-plainStep-laterStep-drawAfter",
    "drawingAtRoot-plainStep-none-matrixProductBefore",
  ]

  /// The wire-order rects of a `rootOnceAtLoadCells` cell at the paint at `index`: its in-layout
  /// golden's last rects before the resize, unchecked (nil) on frames before that golden settles.
  static func rootWireOrderRects(_ layoutPaints: [GoldenPaint], index: Int) -> [[Float?]] {
    guard
      let resize = layoutPaints.firstIndex(where: {
        $0.layoutWidth != layoutPaints.first?.layoutWidth
      })
    else { return [] }
    let atRest = layoutPaints[resize - 1].rects
    let settled = (0..<resize).last { layoutPaints[$0].rects != atRest }.map { $0 + 1 } ?? 0
    return index >= settled ? atRest : atRest.map { $0.map { _ in nil } }
  }

  /// Whether `drawn` matches the golden rect `expected`; a nil stroke width is not compared.
  static func matches(_ drawn: [Float], _ expected: [Float?]) -> Bool {
    drawn.count == expected.count
      && zip(drawn, expected).allSatisfy { drawnNumber, golden in
        golden.map { abs(drawnNumber - $0) <= tolerance } ?? true
      }
  }

  /// `rule(a, b)` per component: nil where either is nil.
  static func combine(
    _ first: [[Float?]], _ second: [[Float?]], _ rule: (Float, Float) -> Float
  ) -> [[Float?]] {
    zip(first, second).map { firstRect, secondRect in
      zip(firstRect, secondRect).map { firstValue, secondValue in
        firstValue.flatMap { firstNumber in secondValue.map { rule(firstNumber, $0) } }
      }
    }
  }

  /// How many times `step` takes the one-pass `atRestStep`, if a whole number of times.
  static func passCount(_ step: [[Float?]], atRestStep: [[Float?]]) -> Int? {
    let pairs = zip(step.joined(), atRestStep.joined()).compactMap { stepNumber, restNumber in
      stepNumber.flatMap { taken in restNumber.map { (taken: taken, once: $0) } }
    }
    guard let moving = pairs.first(where: { $0.once != 0 }) else { return nil }
    let passes = (moving.taken / moving.once).rounded()
    let isWhole = pairs.allSatisfy { abs($0.taken - passes * $0.once) <= tolerance }
    return isWhole ? Int(passes) : nil
  }

  /// Whether AndroidX's `step` is the one-pass `atRestStep` taken two or more times: a frame where
  /// AndroidX ran extra passes (the motion, its landing and the re-measure).
  static func isExtraPassStep(_ step: [[Float?]], atRestStep: [[Float?]]) -> Bool {
    (passCount(step, atRestStep: atRestStep) ?? 0) >= 2
  }

  /// What Swift steps where AndroidX stepped `step`: once (`atRestStep`) on an extra-pass frame.
  static func swiftStep(_ step: [[Float?]], atRestStep: [[Float?]]) -> [[Float?]] {
    isExtraPassStep(step, atRestStep: atRestStep) ? atRestStep : step
  }

  /// AndroidX's rects at `paints[index]`; after the resize a counter cell steps from the previous
  /// frame as AndroidX steps, but once where AndroidX ran extra passes.
  static func expectedRects(
    _ cell: Matrix.Cell, _ paints: [GoldenPaint], index: Int, previousDrawn: [[Float]]?
  ) -> [[Float?]] {
    let paint = paints[index]
    guard hasCounter(cell),
      let resize = paints.firstIndex(where: { $0.layoutWidth != paints[0].layoutWidth }),
      index >= resize, Matrix.events(of: cell, beforeFrame: paint.frame).isEmpty,
      let previousDrawn, let settledAtRest = paints[safe: resize - 1],
      let beforeSettled = paints[safe: resize - 2]
    else { return paint.rects }
    let atRestStep = combine(settledAtRest.rects, beforeSettled.rects, -)
    let step = combine(paint.rects, paints[index - 1].rects, -)
    return combine(
      previousDrawn.map { $0.map(Optional.some) }, swiftStep(step, atRestStep: atRestStep), +)
  }

  /// Replays `cell` as the golden's frames: the host events, a layout at the golden's laid-out
  /// width, then a paint at its shown width; returns the first differing frame, if any.
  static func firstDifference(_ cell: Matrix.Cell, _ golden: GoldenDocument) throws -> String? {
    let session = try NativeSwiftDocumentSession.open(data: Matrix.document(cell))
    var previousDrawn: [[Float]]?
    for (index, paint) in golden.paints.enumerated() {
      let timeSeconds = seconds(of: paint)
      for event in Matrix.events(of: cell, beforeFrame: paint.frame) {
        switch event {
        case .write(let written): _ = session.setFloat(written, for: Matrix.hostVariableName)
        case .click: _ = try session.click(componentID: Matrix.clickBoxID, timeSeconds: timeSeconds)
        }
      }
      let drawn = try rects(frameCommands(session, paint, timeSeconds: timeSeconds))
      let layoutPaints = try layoutGolden(ofRootCell: cell)?.paints
      let expected =
        if let layoutPaints, hasCounter(cell) {
          rootCounterRects(golden.paints, layoutPaints, index: index, previousDrawn: previousDrawn)
        } else if let layoutPaints {
          rootWireOrderRects(layoutPaints, index: index)
        } else {
          expectedRects(cell, golden.paints, index: index, previousDrawn: previousDrawn)
        }
      previousDrawn = drawn
      if drawn.count != expected.count || !zip(drawn, expected).allSatisfy(matches) {
        return "frame \(paint.frame) (layout \(paint.layoutWidth.map { "\($0)" } ?? "-"), shown "
          + "\(paint.shownWidth.map { "\($0)" } ?? "-")): expected \(expected), Swift \(drawn)"
      }
    }
    return nil
  }

  /// A root counter's rects at `index` (R40, as in a canvas): AndroidX's first paint, then one
  /// step a frame, the step its in-layout cell takes at rest. The first step is unchecked where it
  /// leaves a register's marked initial value (a cycle): that jump is no whole number of steps.
  static func rootCounterRects(
    _ rootPaints: [GoldenPaint], _ layoutPaints: [GoldenPaint], index: Int,
    previousDrawn: [[Float]]?
  ) -> [[Float?]] {
    guard let previousDrawn,
      let resize = layoutPaints.firstIndex(where: {
        $0.layoutWidth != layoutPaints.first?.layoutWidth
      }),
      let settledAtRest = layoutPaints[safe: resize - 1],
      let beforeSettled = layoutPaints[safe: resize - 2]
    else { return rootPaints[index].rects }
    let atRestStep = combine(settledAtRest.rects, beforeSettled.rects, -)
    let fromFirstPaint = combine(layoutPaints[0].rects, rootPaints[0].rects, -)
    let leavesAMarkedValue = index == 1 && passCount(fromFirstPaint, atRestStep: atRestStep) == nil
    return leavesAMarkedValue
      ? atRestStep.map { $0.map { _ in nil } }
      : combine(previousDrawn.map { $0.map(Optional.some) }, atRestStep, +)
  }

  /// The in-layout golden a `rootOnceAtLoadCells` cell or a root counter is compared with; nil
  /// for other cells.
  static func layoutGolden(ofRootCell cell: Matrix.Cell) throws -> GoldenDocument? {
    let isRootCounter = cell.shape == .drawingAtRoot && hasCounter(cell)
    guard isRootCounter || rootOnceAtLoadCells.contains(cell.name) else { return nil }
    let layoutCell = Matrix.Cell(
      writer: cell.writer, other: cell.other, reader: cell.reader, shape: .canvasInLayout)
    return try #require(try goldens.get()[layoutCell.name])
  }

  /// The time of `paint`, in seconds.
  static func seconds(of paint: GoldenPaint) -> TimeInterval {
    Double(paint.timeMs) / millisecondsPerSecond
  }

  /// What the frame of `paint` draws: a layout at its laid-out width, then a paint at its shown
  /// width; a document without a layout draws its snapshot.
  static func frameCommands(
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

    let deviation =
      Self.hasCounter(cell)
      ? " (\(Self.r40Reason))"
      : Self.rootOnceAtLoadCells.contains(cell.name) ? " (\(Self.rootOnceAtLoadReason))" : ""
    guard let knownIssue = CanvasAndroidXKnownIssues.group(of: cell.name) else {
      let difference = try Self.firstDifference(cell, golden)

      #expect(difference == nil, "\(difference ?? "")\(deviation)")
      return
    }
    try withKnownIssue(knownIssue.reason) {
      let difference = try Self.firstDifference(cell, golden)

      #expect(difference == nil, "\(difference ?? "")\(deviation)")
    }
  }

  @Test func everyKnownIssueIsACellOfTheMatrix() {
    let cellNames = Set(Matrix.cells.map(\.name))

    #expect(CanvasAndroidXKnownIssues.cellNames.subtracting(cellNames).isEmpty)
  }

  @Test func everyRootOnceAtLoadCellIsACellOfTheMatrix() {
    #expect(Self.rootOnceAtLoadCells.isSubset(of: Set(Matrix.cells.map(\.name))))
  }

  @Test func everyGoldenIsACellOfTheMatrix() throws {
    let cellNames = Set(Matrix.cells.map(\.name))

    #expect(Set(try Self.goldens.get().keys) == cellNames)
  }

  /// Not a check: writes each cell's `<name>.rc` and `<name>.events` (lines `<frame> write
  /// <value>` or `<frame> click`), and each `CanvasAndroidXShapes` document, when the generator
  /// sets `documentsDirectoryVariable`.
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
          case .write(let written): "\(frame) write \(written)"
          case .click: "\(frame) click"
          }
        }
      }
      let events = lines.map { $0 + "\n" }.joined()
      try Data(events.utf8).write(to: directory.appendingPathComponent("\(cell.name).events"))
    }
    for (name, shape) in CanvasAndroidXShapes.documents {
      try shape.write(to: directory.appendingPathComponent("\(name).rc"))
    }
  }
}

extension Array {
  fileprivate subscript(safe index: Int) -> Element? {
    indices.contains(index) ? self[index] : nil
  }
}
