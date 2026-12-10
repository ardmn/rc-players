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
    /// What the host saw before this paint: `["named", name, value]`, `["id", id, metadata]` or
    /// `["event", status]`, for a document that sends any.
    let actions: [[String]]?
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
  /// The environment variable naming a directory to write each cell's result into, one
  /// `<name>.result` file a cell (`match` or the first difference), so a run lists every cell.
  static let resultsDirectoryVariable = "RC_CANVAS_ANDROIDX_RESULTS"
  /// What a `<name>.result` file holds for a cell that matches AndroidX on every frame.
  static let matchResult = "match"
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

  /// The first deliberate difference (Ardmn, 2026-12-10): AndroidX steps a canvas counter once per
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
    guard let resize = resizeIndex(layoutPaints) else { return [] }
    let atRest = layoutPaints[resize - 1].rects
    let settled = (0..<resize).last { layoutPaints[$0].rects != atRest }.map { $0 + 1 } ?? 0
    return index >= settled ? atRest : atRest.map { $0.map { _ in nil } }
  }

  /// The third deliberate difference (Ardmn, 2026-12-10, "no jerks"): mid-motion AndroidX shows a
  /// chain of forward writes one or more frames late; Swift shows it settled at the shown width.
  static let settledChainReason: Comment =
    "R40: AndroidX's chain lag is a pass-count artifact, not copied"

  /// The cells whose golden, from the resize on, is its at-rest line some frames late
  /// (`isLateRestLine`): each expects that line at the frame's shown width from the resize on.
  static let settledChainCells: Set<String> = [
    "canvasInLayout-forwardChain-earlierStep-drawAfter",
    "canvasInLayout-forwardChain-earlierStep-matrixProductAfter",
    "canvasInLayout-forwardChain-earlierStep-paintDataAfter",
    "canvasInLayout-forwardChain-earlierStep-stepAfter",
    "canvasInLayout-forwardChain-laterStep-drawAfter",
    "canvasInLayout-forwardChain-laterStep-matrixProductAfter",
    "canvasInLayout-forwardChain-laterStep-paintDataAfter",
    "canvasInLayout-forwardChain-laterStep-stepAfter",
    "canvasInLayout-forwardChain-none-drawAfter",
    "canvasInLayout-forwardChain-none-drawBefore",
    "canvasInLayout-forwardChain-none-matrixProductAfter",
    "canvasInLayout-forwardChain-none-matrixProductBefore",
    "canvasInLayout-forwardChain-none-paintDataAfter",
    "canvasInLayout-forwardChain-none-paintDataBefore",
    "canvasInLayout-forwardChain-none-stepAfter",
    "canvasInLayout-forwardChain-none-stepBefore",
    "canvasInLayout-forwardChain-stepReadingUnsetID-drawAfter",
    "canvasInLayout-forwardChain-stepReadingUnsetID-matrixProductAfter",
    "canvasInLayout-forwardChain-stepReadingUnsetID-paintDataAfter",
    "canvasInLayout-forwardChain-stepReadingUnsetID-stepAfter",
    "canvasInLayout-matrixProduct-none-drawBefore",
    "canvasInLayout-matrixProduct-none-matrixProductBefore",
    "canvasInLayout-matrixProduct-none-paintDataBefore",
    "canvasInLayout-matrixProduct-none-stepBefore",
    "functionBody-forwardChain-none-drawAfter",
    "functionBody-forwardChain-none-drawBefore",
    "functionBody-forwardChain-none-matrixProductAfter",
    "functionBody-forwardChain-none-matrixProductBefore",
    "functionBody-forwardChain-none-paintDataAfter",
    "functionBody-forwardChain-none-paintDataBefore",
    "functionBody-forwardChain-none-stepAfter",
    "functionBody-forwardChain-none-stepBefore",
    "functionBody-matrixProduct-none-drawBefore",
    "functionBody-matrixProduct-none-matrixProductBefore",
    "functionBody-matrixProduct-none-paintDataBefore",
    "functionBody-matrixProduct-none-stepBefore",
    "functionBody-plainStep-none-drawBefore",
    "functionBody-plainStep-none-matrixProductBefore",
    "functionBody-plainStep-none-paintDataBefore",
    "functionBody-plainStep-none-stepBefore",
  ]

  /// The fourth deliberate difference (Ardmn, 2026-12-11, "forward reads settle without lag"):
  /// AndroidX's first frames show a forward chain before its later links write; Swift settled.
  static let settledFirstFramesReason: Comment =
    "R40: AndroidX's unsettled first frame is a pass-count artifact, not copied"

  /// The forward-chain cells whose golden shows the chain unsettled on its first frames: each
  /// expects, before its first host event and the resize, the rects it settles to there.
  static let settledFirstFramesCells: Set<String> = [
    "canvasInLayout-forwardChain-clickAction-drawAfter",
    "canvasInLayout-forwardChain-clickAction-drawBefore",
    "canvasInLayout-forwardChain-clickAction-matrixProductAfter",
    "canvasInLayout-forwardChain-clickAction-matrixProductBefore",
    "canvasInLayout-forwardChain-clickAction-paintDataAfter",
    "canvasInLayout-forwardChain-clickAction-paintDataBefore",
    "canvasInLayout-forwardChain-clickAction-stepAfter",
    "canvasInLayout-forwardChain-clickAction-stepBefore",
    "canvasInLayout-forwardChain-earlierStep-drawAfter",
    "canvasInLayout-forwardChain-earlierStep-matrixProductAfter",
    "canvasInLayout-forwardChain-earlierStep-paintDataAfter",
    "canvasInLayout-forwardChain-earlierStep-stepAfter",
    "canvasInLayout-forwardChain-laterStep-drawAfter",
    "canvasInLayout-forwardChain-laterStep-matrixProductAfter",
    "canvasInLayout-forwardChain-laterStep-paintDataAfter",
    "canvasInLayout-forwardChain-laterStep-stepAfter",
    "canvasInLayout-forwardChain-none-drawAfter",
    "canvasInLayout-forwardChain-none-drawBefore",
    "canvasInLayout-forwardChain-none-matrixProductAfter",
    "canvasInLayout-forwardChain-none-matrixProductBefore",
    "canvasInLayout-forwardChain-none-paintDataAfter",
    "canvasInLayout-forwardChain-none-paintDataBefore",
    "canvasInLayout-forwardChain-none-stepAfter",
    "canvasInLayout-forwardChain-none-stepBefore",
    "canvasInLayout-forwardChain-stepReadingUnsetID-drawAfter",
    "canvasInLayout-forwardChain-stepReadingUnsetID-matrixProductAfter",
    "canvasInLayout-forwardChain-stepReadingUnsetID-paintDataAfter",
    "canvasInLayout-forwardChain-stepReadingUnsetID-stepAfter",
  ]

  /// The cell `cell` draws as until its first host event: `cell` without its click's write.
  static func beforeItsFirstEvent(_ cell: Matrix.Cell) -> Matrix.Cell {
    guard cell.other == .clickAction else { return cell }

    return Matrix.Cell(writer: cell.writer, other: .none, reader: cell.reader, shape: cell.shape)
  }

  /// Whether the paint at `index` of `cell`'s golden comes before both its first host event and
  /// the resize at `resize`.
  static func isBeforeEventsAndResize(_ cell: Matrix.Cell, _ paints: [GoldenPaint], index: Int)
    -> Bool
  {
    guard let resize = resizeIndex(paints), index < resize else { return false }

    return paints[...index].allSatisfy { Matrix.events(of: cell, beforeFrame: $0.frame).isEmpty }
  }

  /// How many times AndroidX steps a canvas counter on its first frame: its load-time DATA pass,
  /// its layout pass and its paint (androidx-matrix-cells.md cell 1); Swift steps it once.
  static let androidXFirstFramePasses: Float = 3

  /// The readers that read the target before its writer runs.
  static let readersBeforeTheWriter: Set<Matrix.Reader> = [
    .drawBefore, .paintDataBefore, .matrixProductBefore, .stepBefore,
  ]

  /// Whether `cell`'s first frame reads its cycle's target before any pass writes it: the first
  /// pass jumps from the initial value to the seed's, so no AndroidX paint shows that value.
  static func readsTheCyclesInitialValue(_ cell: Matrix.Cell) -> Bool {
    cell.writer == .cycle && beforeItsFirstEvent(cell).other == .none
      && readersBeforeTheWriter.contains(cell.reader)
  }

  /// A counter's one-pass step at rest: the last two paints before the resize.
  static func atRestStep(_ paints: [GoldenPaint]) -> [[Float?]]? {
    guard let resize = resizeIndex(paints), let settledAtRest = paints[safe: resize - 1],
      let beforeSettled = paints[safe: resize - 2]
    else { return nil }

    return combine(settledAtRest.rects, beforeSettled.rects, -)
  }

  /// The longest lag `isLateRestLine` looks for: a chain in a function body lags three frames.
  static let longestChainLag = 4

  /// The index of the first paint laid out at the second width.
  static func resizeIndex(_ paints: [GoldenPaint]) -> Int? {
    paints.firstIndex { $0.layoutWidth != paints.first?.layoutWidth }
  }

  /// The rects at rest as a function of the box width: per component, the line through the last
  /// paint before the resize and the last paint, both at rest; nil where either is nil.
  static func restLine(_ paints: [GoldenPaint]) -> ((Float) -> [[Float?]])? {
    guard let resize = resizeIndex(paints), let last = paints.last,
      let firstWidth = paints[resize - 1].layoutWidth, let secondWidth = last.layoutWidth
    else { return nil }
    let slopes = combine(last.rects, paints[resize - 1].rects) {
      ($0 - $1) / (secondWidth - firstWidth)
    }
    return { width in
      combine(paints[resize - 1].rects, slopes) { atFirstWidth, slope in
        atFirstWidth + slope * (width - firstWidth)
      }
    }
  }

  /// Whether `golden`, on every frame from the resize on, is its rest line at the width shown a
  /// fixed number of frames earlier, and not at this frame's: the chain lag. The lagged frames are
  /// the points beyond the two rest points that check the line.
  static func isLateRestLine(_ golden: GoldenDocument) -> Bool {
    let paints = golden.paints
    guard let resize = resizeIndex(paints), let line = restLine(paints),
      paints.allSatisfy({ $0.rects.count == paints[resize - 1].rects.count })
    else { return false }
    let isLine = { (lag: Int) in
      (resize..<paints.count).allSatisfy { index in
        paints[index - lag].shownWidth.map { equalRects(paints[index].rects, line($0)) } ?? false
      }
    }
    return !isLine(0) && (1...longestChainLag).contains(where: isLine)
  }

  /// Whether two golden rect lists are equal within `tolerance`, nil only matching nil.
  static func equalRects(_ first: [[Float?]], _ second: [[Float?]]) -> Bool {
    first.count == second.count
      && zip(first, second).allSatisfy { firstRect, secondRect in
        firstRect.count == secondRect.count
          && zip(firstRect, secondRect).allSatisfy { firstValue, secondValue in
            switch (firstValue, secondValue) {
            case (nil, nil): true
            case (let firstNumber?, let secondNumber?): abs(firstNumber - secondNumber) <= tolerance
            default: false
            }
          }
      }
  }

  /// A `settledChainCells` cell's rects at `paints[index]`: AndroidX's before the resize, then its
  /// rest line at the frame's shown width.
  static func settledChainRects(_ paints: [GoldenPaint], index: Int) -> [[Float?]] {
    guard let resize = resizeIndex(paints), index >= resize, let line = restLine(paints),
      let shownWidth = paints[index].shownWidth
    else { return paints[index].rects }
    return line(shownWidth)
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

  /// AndroidX's rects at `paints[index]`. A counter cell steps once a frame: before its first
  /// host event and the resize, AndroidX's less its first frame's extra passes at
  /// `firstFrameStep` (unchecked where the frame reads a cycle's initial value); after the resize,
  /// from the previous frame as AndroidX steps, but once where AndroidX ran extra passes.
  static func expectedRects(
    _ cell: Matrix.Cell, _ paints: [GoldenPaint], index: Int, previousDrawn: [[Float]]?,
    firstFrameStep: [[Float?]]?
  ) -> [[Float?]] {
    let paint = paints[index]
    guard hasCounter(cell), Matrix.events(of: cell, beforeFrame: paint.frame).isEmpty,
      let resize = resizeIndex(paints), let atRestStep = atRestStep(paints)
    else { return paint.rects }
    if isBeforeEventsAndResize(cell, paints, index: index), let firstFrameStep {
      guard index > 0 || !readsTheCyclesInitialValue(cell) else {
        return paint.rects.map { $0.map { _ in nil } }
      }

      return combine(paint.rects, firstFrameStep) { $0 - (androidXFirstFramePasses - 1) * $1 }
    }
    guard index >= resize, let previousDrawn else { return paint.rects }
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
        _ = try CanvasAndroidXShapes.apply(event, to: session, timeSeconds: timeSeconds)
      }
      let drawn = try rects(frameCommands(session, paint, timeSeconds: timeSeconds))
      let layoutPaints = try layoutGolden(ofRootCell: cell)?.paints
      let expected =
        if let layoutPaints, hasCounter(cell) {
          rootCounterRects(layoutPaints, index: index)
        } else if let layoutPaints {
          rootWireOrderRects(layoutPaints, index: index)
        } else if settledFirstFramesCells.contains(cell.name),
          isBeforeEventsAndResize(cell, golden.paints, index: index)
        {
          try settledBeforeTheResize(beforeItsFirstEvent(cell))
        } else if settledChainCells.contains(cell.name) {
          settledChainRects(golden.paints, index: index)
        } else {
          expectedRects(
            cell, golden.paints, index: index, previousDrawn: previousDrawn,
            firstFrameStep: try goldens.get()[beforeItsFirstEvent(cell).name]
              .flatMap { atRestStep($0.paints) })
        }
      previousDrawn = drawn
      if drawn.count != expected.count || !zip(drawn, expected).allSatisfy(matches) {
        return "frame \(paint.frame) (layout \(paint.layoutWidth.map { "\($0)" } ?? "-"), shown "
          + "\(paint.shownWidth.map { "\($0)" } ?? "-")): expected \(expected), Swift \(drawn)"
      }
    }
    return nil
  }

  /// The rects `cell`'s golden shows at rest before the resize.
  static func settledBeforeTheResize(_ cell: Matrix.Cell) throws -> [[Float?]] {
    let paints = try #require(try goldens.get()[cell.name]).paints
    let resize = try #require(resizeIndex(paints))

    return paints[resize - 1].rects
  }

  /// A root counter's rects (R40, wire order each frame): its in-layout frame 1 less the layout
  /// pass's step (CoreDocument.java:2414 at eea249910d72), then one at-rest step a frame.
  static func rootCounterRects(_ layoutPaints: [GoldenPaint], index: Int) -> [[Float?]] {
    guard let atRestStep = atRestStep(layoutPaints) else { return [] }
    let stepsAfterLayoutPass = Float(index - 1)
    let stepsSinceFirstPaint = atRestStep.map { rect in
      rect.map { $0.map { $0 * stepsAfterLayoutPass } }
    }
    return combine(layoutPaints[0].rects, stepsSinceFirstPaint, +)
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
  /// width; a document without a layout draws its snapshot. `hostCall` runs after the frame's
  /// snapshot, before its paint.
  static func frameCommands(
    _ session: NativeSwiftDocumentSession, _ paint: GoldenPaint, timeSeconds: TimeInterval,
    beforeThePaint hostCall: () throws -> Void = {}
  ) throws -> [NativeSwiftDrawCommandSnapshot] {
    guard let layoutWidth = paint.layoutWidth, let shownWidth = paint.shownWidth else {
      let commands = try session.snapshot(timeSeconds: timeSeconds, measuredComponents: [:])
        .allDrawCommands
      try hostCall()
      return commands
    }
    let laidOut = try session.snapshot(
      timeSeconds: timeSeconds, measuredComponents: box(width: layoutWidth))
    try hostCall()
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

  /// The measured box `width` wide, as the golden's layout sizes it.
  static func box(width: Float) -> [Int: NativeSwiftMeasuredSize] {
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
      if Self.hasCounter(cell) {
        " (\(Self.r40Reason))"
      } else if Self.rootOnceAtLoadCells.contains(cell.name) {
        " (\(Self.rootOnceAtLoadReason))"
      } else if Self.settledFirstFramesCells.contains(cell.name) {
        " (\(Self.settledFirstFramesReason))"
      } else if Self.settledChainCells.contains(cell.name) {
        " (\(Self.settledChainReason))"
      } else {
        ""
      }
    guard let knownIssue = CanvasAndroidXKnownIssues.group(of: cell.name) else {
      let difference = try Self.recordedFirstDifference(cell, golden)

      #expect(difference == nil, "\(difference ?? "")\(deviation)")
      return
    }
    try withKnownIssue(knownIssue.reason) {
      let difference = try Self.recordedFirstDifference(cell, golden)

      #expect(difference == nil, "\(difference ?? "")\(deviation)")
    }
  }

  /// `firstDifference`, also written to `<name>.result` (`match`, the difference or the error)
  /// when `resultsDirectoryVariable` is set: the console drops lines under parallel output.
  static func recordedFirstDifference(_ cell: Matrix.Cell, _ golden: GoldenDocument) throws
    -> String?
  {
    let outcome = Result { try firstDifference(cell, golden) }
    if let path = ProcessInfo.processInfo.environment[resultsDirectoryVariable] {
      let directory = URL(fileURLWithPath: path)
      let text =
        switch outcome {
        case .success(let difference): difference ?? matchResult
        case .failure(let error): "threw \(error)"
        }
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      try Data(text.utf8).write(to: directory.appendingPathComponent("\(cell.name).result"))
    }
    return try outcome.get()
  }

  @Test func everyKnownIssueIsACellOfTheMatrix() {
    let cellNames = Set(Matrix.cells.map(\.name))

    #expect(CanvasAndroidXKnownIssues.cellNames.subtracting(cellNames).isEmpty)
  }

  @Test func everySettledFirstFramesCellIsACellOfTheMatrix() {
    #expect(Self.settledFirstFramesCells.isSubset(of: Set(Matrix.cells.map(\.name))))
  }

  @Test func everyRootOnceAtLoadCellIsACellOfTheMatrix() {
    #expect(Self.rootOnceAtLoadCells.isSubset(of: Set(Matrix.cells.map(\.name))))
  }

  @Test func theSettledChainCellsAreTheCellsWhoseGoldenIsItsRestLineLate() throws {
    let goldens = try Self.goldens.get()

    let late = Matrix.cells.filter { cell in
      !Self.hasCounter(cell) && goldens[cell.name].map(Self.isLateRestLine) ?? false
    }

    #expect(Set(late.map(\.name)) == Self.settledChainCells)
  }

  @Test func everyGoldenIsACellOfTheMatrix() throws {
    let cellNames = Set(Matrix.cells.map(\.name))

    #expect(Set(try Self.goldens.get().keys) == cellNames)
  }

  /// Not a check: writes each cell's `<name>.rc` and `<name>.events` (see `eventsFile`), and each
  /// `CanvasAndroidXShapes` document, when the generator sets `documentsDirectoryVariable`.
  @Test(.enabled(if: ProcessInfo.processInfo.environment[documentsDirectoryVariable] != nil))
  func writeDocumentsForTheGoldenGenerator() throws {
    let directory = URL(
      fileURLWithPath: try #require(
        ProcessInfo.processInfo.environment[Self.documentsDirectoryVariable]))
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    for cell in Matrix.cells {
      try Matrix.document(cell).write(to: directory.appendingPathComponent("\(cell.name).rc"))
      let events = Self.eventsFile(frames: Matrix.eventFrames) {
        Matrix.events(of: cell, beforeFrame: $0)
      }
      try Data(events.utf8).write(to: directory.appendingPathComponent("\(cell.name).events"))
    }
    for (name, shape) in CanvasAndroidXShapes.documents {
      try shape.write(to: directory.appendingPathComponent("\(name).rc"))
      let events = Self.eventsFile(frames: try Self.goldenProbeFrames()) {
        CanvasAndroidXShapes.hostEvents(name, beforeFrame: $0)
      }
      if !events.isEmpty {
        try Data(events.utf8).write(to: directory.appendingPathComponent("\(name).events"))
      }
    }
  }

  /// The frames the golden probe paints a document, as the recorded shapes show them.
  static func goldenProbeFrames() throws -> [Int] {
    let recorded = try CanvasAndroidXShapes.goldens.get().values.map { $0.paints.map(\.frame) }
    return try #require(recorded.max { $0.count < $1.count })
  }

  /// The golden probe's `<name>.events` text: a line `<frame> write <value>`, `<frame> click` or
  /// `<frame> event <type> <metadata> <data>...` for each of `events(frame)` over `frames`.
  static func eventsFile(
    frames: [Int], _ events: (Int) -> [Matrix.HostEvent]
  ) -> String {
    frames.flatMap { frame in
      events(frame).map { event in
        switch event {
        case .write(let written): "\(frame) write \(written)\n"
        case .click: "\(frame) click\n"
        case .event(let type, let metadata, let eventData):
          "\(frame) event \(type) \(metadata)\(eventData.map { " \($0)" }.joined())\n"
        }
      }
    }.joined()
  }
}

extension Array {
  fileprivate subscript(safe index: Int) -> Element? {
    indices.contains(index) ? self[index] : nil
  }
}
