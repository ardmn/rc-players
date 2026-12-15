import Foundation
import Testing

@testable import RcNativePlayerCore

/// Each cell of `CanvasWireOrderMatrix` paints, frame by frame, the rects AndroidX remote-core
/// painted for the same document and host events. The goldens in `Fixtures/androidx-goldens` come
/// from scripts/canvas-androidx-goldens/generate_goldens.py, which plays the real remote-core.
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

    /// Whether AndroidX shows the box at its laid-out width: every frame of a rootless document,
    /// and every frame of a layout outside its size animation.
    var isAtRest: Bool { layoutWidth == shownWidth }
  }

  struct GoldenDocument: Decodable {
    let name: String
    /// The base64 wire bytes the goldens were recorded from.
    let document: String
    /// What remote-core threw, if it refused the document.
    let error: String?
    let paints: [GoldenPaint]
    /// Whether AndroidX paints the document by wall time: a MatrixVectorMath reads a matrix id that
    /// MatrixExpression sets to `System.nanoTime()` (MatrixExpression.java:212@eea249910d72).
    let intermittent: Bool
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
  private static let probePath = "scripts/canvas-androidx-goldens/CanvasGoldenProbe.java"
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

  /// Whether `drawn` matches the golden rect `expected`; a nil stroke width (no PaintData yet) is
  /// not compared, and a nil edge matches nothing.
  static func matches(_ drawn: [Float], _ expected: [Float?]) -> Bool {
    drawn.count == expected.count
      && zip(drawn, expected).enumerated().allSatisfy { index, pair in
        guard let golden = pair.1 else { return index == strokeWidthIndex }
        return abs(pair.0 - golden) <= tolerance
      }
  }

  /// The first frame at rest and the first frame mid-motion where Swift draws other rects than
  /// AndroidX, each nil when every such frame matches.
  struct Differences {
    var atRest: String?
    var midMotion: String?
  }

  /// Replays `cell` as the golden's frames: the host events, then a frame laid out at the golden's
  /// laid-out width, compared with the rects AndroidX painted.
  static func differences(_ cell: Matrix.Cell, _ golden: GoldenDocument) throws -> Differences {
    let session = try NativeSwiftDocumentSession.open(data: Matrix.document(cell))
    var differences = Differences()
    for paint in golden.paints {
      let timeSeconds = Double(paint.timeMs) / millisecondsPerSecond
      for event in Matrix.events(of: cell, beforeFrame: paint.frame) {
        switch event {
        case .write(let written):
          try #require(session.setFloat(written, for: Matrix.hostVariableName))
        case .click:
          try #require(try session.click(componentID: Matrix.clickBoxID, timeSeconds: timeSeconds))
        }
      }
      let drawn = try rects(frameCommands(session, paint, timeSeconds: timeSeconds))
      guard drawn.count != paint.rects.count || !zip(drawn, paint.rects).allSatisfy(matches) else {
        continue
      }
      let difference =
        "frame \(paint.frame) (layout \(paint.layoutWidth.map { "\($0)" } ?? "-"), shown "
        + "\(paint.shownWidth.map { "\($0)" } ?? "-")): AndroidX \(paint.rects), Swift \(drawn)"
      if paint.isAtRest {
        differences.atRest = differences.atRest ?? difference
      } else {
        differences.midMotion = differences.midMotion ?? difference
      }
    }
    return differences
  }

  /// What the frame of `paint` draws in the canvas: a snapshot laid out at its laid-out width, or
  /// with nothing measured for a document without a layout.
  static func frameCommands(
    _ session: NativeSwiftDocumentSession, _ paint: GoldenPaint, timeSeconds: TimeInterval
  ) throws -> [NativeSwiftDrawCommandSnapshot] {
    guard let layoutWidth = paint.layoutWidth else {
      return try session.snapshot(timeSeconds: timeSeconds).allDrawCommands
    }
    let measuredBox = [
      Matrix.boxID: NativeSwiftMeasuredSize(width: layoutWidth, height: Matrix.componentHeight)
    ]
    let laidOut = try session.snapshot(timeSeconds: timeSeconds, measuredComponents: measuredBox)
    return try #require(laidOut.root.node(withComponentID: Matrix.canvasID)).subtreeCommands
  }

  /// Expects `difference` to be nil, as a known issue of `group` when the cell has one there.
  static func expectNoDifference(
    _ difference: String?, knownIssue group: CanvasAndroidXKnownIssues.Group?
  ) {
    guard let group else {
      #expect(difference == nil, "\(difference ?? "")")
      return
    }
    withKnownIssue(group.reason) {
      #expect(difference == nil, "\(difference ?? "")")
    }
  }

  @Test(arguments: Matrix.cells)
  func aCellPaintsTheRectsAndroidXPaints(_ cell: Matrix.Cell) throws {
    let golden = try #require(try Self.goldens.get()[cell.name], "no golden: regenerate")
    try #require(
      golden.document == Matrix.document(cell).base64EncodedString(),
      "the document changed since the goldens were recorded: regenerate")
    try #require(golden.error == nil, "AndroidX refused the document: \(golden.error ?? "")")

    try Self.expectPaintsMatch(cell, golden)
  }

  /// The reason an intermittent golden is not compared.
  static let intermittentReason: Comment = "AndroidX paints this document by wall time"

  /// Expects `cell` to paint `golden`'s rects in each phase, or that phase's known issue; a golden
  /// that is intermittent is not compared, and says so as a known issue.
  static func expectPaintsMatch(_ cell: Matrix.Cell, _ golden: GoldenDocument) throws {
    guard !golden.intermittent else {
      withKnownIssue(intermittentReason) { Issue.record(intermittentReason) }
      return
    }
    let differences: Differences
    do {
      differences = try Self.differences(cell, golden)
    } catch where cell.shape == .functionBody {
      differences = Differences(atRest: "refused: \(error)", midMotion: "refused: \(error)")
    }

    expectNoDifference(differences.atRest, knownIssue: CanvasAndroidXKnownIssues.atRest(cell))
    expectNoDifference(
      differences.midMotion, knownIssue: CanvasAndroidXKnownIssues.midMotion(cell))
  }

  /// A matching cell's golden with every right edge moved by `offset`, marked intermittent or not.
  static func shiftedGolden(
    of cell: Matrix.Cell, byRightEdge offset: Float, intermittent: Bool
  ) throws -> GoldenDocument {
    let rightEdgeIndex = 2
    let golden = try #require(try goldens.get()[cell.name])
    let paints = golden.paints.map { paint in
      GoldenPaint(
        frame: paint.frame, timeMs: paint.timeMs, layoutWidth: paint.layoutWidth,
        shownWidth: paint.shownWidth,
        rects: paint.rects.map { rect in
          rect.enumerated().map { index, value in
            index == rightEdgeIndex ? value.map { $0 + offset } : value
          }
        })
    }
    return GoldenDocument(
      name: golden.name, document: golden.document, error: golden.error, paints: paints,
      intermittent: intermittent)
  }

  /// A cell that matches AndroidX on every frame.
  static let matchingCell = Matrix.Cell(
    writer: .plainStep, other: .none, reader: .drawAfter, shape: .drawingAtRoot)
  static let wrongRightEdgeOffset: Float = 1

  @Test func anIntermittentGoldenIsNotCompared() throws {
    let wrongGolden = try Self.shiftedGolden(
      of: Self.matchingCell, byRightEdge: Self.wrongRightEdgeOffset, intermittent: true)

    try Self.expectPaintsMatch(Self.matchingCell, wrongGolden)
  }

  @Test func aSteadyGoldenIsCompared() throws {
    let wrongGolden = try Self.shiftedGolden(
      of: Self.matchingCell, byRightEdge: Self.wrongRightEdgeOffset, intermittent: false)

    withKnownIssue("the shifted golden must not match") {
      try Self.expectPaintsMatch(Self.matchingCell, wrongGolden)
    }
  }

  /// Rootless cells whose MatrixVectorMath reads a matrix stamp; six AndroidX runs painted each of
  /// them 2 to 6 ways, while two runs often agreed.
  static let rootlessStampCells = [
    Matrix.Cell(writer: .cycle, other: .none, reader: .matrixProductBefore, shape: .drawingAtRoot),
    Matrix.Cell(writer: .selfCounter, other: .none, reader: .matrixProductAfter, shape: .drawingAtRoot),
    Matrix.Cell(
      writer: .selfCounter, other: .none, reader: .matrixProductBefore, shape: .drawingAtRoot),
    Matrix.Cell(writer: .plainStep, other: .none, reader: .matrixProductBefore, shape: .drawingAtRoot),
  ]

  @Test(arguments: rootlessStampCells)
  func aCellThatReadsAMatrixStampIsIntermittent(_ cell: Matrix.Cell) throws {
    let golden = try #require(try Self.goldens.get()[cell.name])

    #expect(golden.intermittent)
  }

  /// An intermittent cell is never compared, so a cause listed for it would be dead.
  @Test func anIntermittentCellHasNoKnownIssue() throws {
    let goldens = try Self.goldens.get()
    let intermittentCells = Matrix.cells.filter { cell in
      cell.shape != .functionBody && goldens[cell.name]?.intermittent == true
    }

    #expect(!intermittentCells.isEmpty)
    for cell in intermittentCells {
      #expect(CanvasAndroidXKnownIssues.atRest(cell) == nil, "\(cell.name)")
      #expect(CanvasAndroidXKnownIssues.midMotion(cell) == nil, "\(cell.name)")
    }
  }

  @Test func everyKnownIssueRowCodesEachReaderOfAMatrixRow() {
    typealias KnownIssues = CanvasAndroidXKnownIssues
    let cellNames = Set(Matrix.cells.map(\.name))
    let absentPair = String(repeating: KnownIssues.absentCode, count: 2)

    for (row, codes) in KnownIssues.outcomes {
      let pairs = codes.split(separator: " ")
      #expect(pairs.count == Matrix.Reader.allCases.count, "\(row)")
      #expect(pairs.contains { $0.contains { KnownIssues.Group(rawValue: $0) != nil } }, "\(row)")
      for (reader, pair) in zip(Matrix.Reader.allCases, pairs) {
        let isCell = cellNames.contains("\(row)-\(reader.rawValue)")
        let isCode = { (code: Character) in
          code == KnownIssues.matchCode || KnownIssues.Group(rawValue: code) != nil
        }
        let isValid = isCell ? pair.count == 2 && pair.allSatisfy(isCode) : pair == absentPair
        #expect(isValid, "\(row) \(reader): \(pair)")
      }
    }
  }

  /// The probe plays the documents with its own copies of the matrix's box id, host name and
  /// click point; a drift would show up as a player difference.
  @Test func theProbeUsesTheMatrixBoxHostNameAndClickBox() throws {
    let probe = try RepositorySource.text(Self.probePath)
    let clickPoint = try #require(
      try RepositorySource.integer(in: probe, matching: #"CLICK_X = (\d+)f, CLICK_Y = \1f"#))

    #expect(try RepositorySource.integer(in: probe, matching: #"BOX_ID = (\d+);"#) == Matrix.boxID)
    #expect(probe.contains(#"HOST_NAME = "\#(Matrix.hostVariableName)";"#))
    #expect((0..<Int(Matrix.clickBoxSide)).contains(clickPoint))
  }

  @Test func everyGoldenIsACellOfTheMatrix() throws {
    let cellNames = Set(Matrix.cells.map(\.name))

    #expect(Set(try Self.goldens.get().keys) == cellNames)
  }

  @Test func everyGoldenComesFromTheSameAndroidXRevision() throws {
    let revisions = try Matrix.WriterKind.allCases.map { writer in
      let json = try NativeTestFixtures.data("androidx-goldens/\(writer.rawValue).json")
      return try JSONDecoder().decode(Goldens.self, from: json).androidxRevision
    }

    #expect(Set(revisions) == [CanvasAndroidXKnownIssues.androidxRevision])
  }

  /// Not a check: writes each cell's `<name>.rc` and `<name>.events` (lines `<frame> write
  /// <value>` or `<frame> click`) when the golden generator sets `documentsDirectoryVariable`.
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
  }
}

extension NativeSwiftNodeSnapshot {
  /// This node's commands and its descendants', depth first.
  fileprivate var subtreeCommands: [NativeSwiftDrawCommandSnapshot] {
    commands + children.flatMap(\.subtreeCommands)
  }
}
