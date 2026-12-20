import Foundation
import Testing

@testable import RcNativePlayerCore

/// Each cell of `CanvasWireOrderMatrix` paints, frame by frame, the rects AndroidX remote-core
/// painted for the same document and host events. The goldens in `Fixtures/androidx-goldens` come
/// from scripts/canvas-androidx-goldens/generate_goldens.py, which plays the real remote-core.
@Suite struct NativeSwiftCanvasAndroidXDifferentialTests {
  typealias Matrix = CanvasWireOrderMatrix

  /// One AndroidX paint: the box's laid-out (target) and shown widths, nil without a layout, and
  /// each rect as `[left, top, right, bottom, stroke width]`.
  struct GoldenPaint: Decodable {
    let frame: Int
    let timeMs: Int
    let layoutWidth: Float?
    let shownWidth: Float?
    let rects: [[Float]]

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
    /// Label `t`: the generator's stamp sweep changed this cell's AndroidX output, so it depends
    /// on the matrix stamp's float step on a device; it is still compared.
    var stampStepSensitive = false
  }

  /// One golden file: its documents and what produced them. Each fingerprint is `fingerprint(of:)`
  /// of the probe source, the AndroidX patch and `hostEventsScript`, as the generator read them.
  struct Goldens: Decodable {
    let androidxRevision: String
    let probeFingerprint: String
    let patchFingerprint: String
    let hostEventsFingerprint: String
    let documents: [GoldenDocument]
  }

  /// Float32 evaluation order differs between the players; a thousandth of a pixel is far below
  /// anything visible and above float32 rounding of the values here (at most a few thousand).
  static let tolerance: Float = 0.001
  /// The environment variable naming a directory to write every cell's document and events into,
  /// for the golden generator.
  static let documentsDirectoryVariable = "RC_CANVAS_ANDROIDX_DOCUMENTS"
  /// The environment variable naming the file to write the pins into (`pinsFixture`):
  /// `RC_CANVAS_SWIFT_PINS=<repo>/Tests/RcNativePlayerCoreTests/Fixtures/<pinsFixture> swift test
  /// --filter writePinsOfTheKnownIssues`.
  static let pinsFileVariable = "RC_CANVAS_SWIFT_PINS"
  /// What Swift paints today in each listed phase, by cell name and phase.
  static let pinsFixture = "canvas-androidx-swift-pins.json"
  private static let millisecondsPerSecond: Double = 1_000
  private static let probePath = "scripts/canvas-androidx-goldens/CanvasGoldenProbe.java"
  private static let patchPath =
    "scripts/canvas-androidx-goldens/matrix-expression-frame-clock.patch"
  /// FNV-1a 64-bit parameters (http://www.isthe.com/chongo/tech/comp/fnv/#FNV-param).
  private static let fnvOffsetBasis: UInt64 = 0xcbf2_9ce4_8422_2325
  private static let fnvPrime: UInt64 = 0x0000_0100_0000_01b3
  /// Hex digits of a 64-bit hash.
  private static let fingerprintHexDigits = 16
  private static let strokeWidthIndex = 4
  /// The probe's frames (CanvasGoldenProbe's PAINTS and FRAME_MS): frame n paints at
  /// (n - 1) * 16 ms.
  static let frameCount = 28
  static let frameMilliseconds = 16
  /// A stroke width of 0 is a hairline, one pixel at any scale (android.graphics.Paint
  /// setStrokeWidth); the probe plays at density 1, where that pixel is a width of 1.
  static let hairlineWidthAtDensityOne: Float = 1
  /// The in-layout before/after reader pairs of the competing steps: 8 writers x 3 steps x 4
  /// pairs, less paintDataField's 10 (it has only the draw pair, and no stepReadingUnsetID).
  static let competingStepPairCount = 86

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

  /// `rect` with a hairline stroke width as the width it draws at the probe's density.
  static func atDensityOne(_ rect: [Float]) -> [Float] {
    guard rect.indices.contains(strokeWidthIndex), rect[strokeWidthIndex] == 0 else { return rect }
    var drawnRect = rect
    drawnRect[strokeWidthIndex] = hairlineWidthAtDensityOne
    return drawnRect
  }

  /// Whether `drawn` matches the golden rect `expected`, stroke width included.
  static func matches(_ drawn: [Float], _ expected: [Float]) -> Bool {
    drawn.count == expected.count
      && zip(atDensityOne(drawn), atDensityOne(expected)).allSatisfy { abs($0 - $1) <= tolerance }
  }

  /// One phase of a cell as Swift plays it: what each frame draws, and the first frame that
  /// differs from AndroidX (nil when every frame matches).
  struct Phase {
    var frames: [String] = []
    var firstDifference: String?

    /// The phase's output as its pin records it.
    var pinned: String { frames.joined(separator: "; ") }
  }

  /// The pins of the listed phases, by cell name; a phase that is not listed has none.
  typealias Pins = [String: [String: String]]
  static let atRestKey = "atRest"
  static let midMotionKey = "midMotion"

  /// Replays `cell` as the golden's frames: the host events, then a frame laid out at the golden's
  /// laid-out width, compared with the rects AndroidX painted. A function body the decoder refuses
  /// is one refused frame in each phase.
  static func phases(_ cell: Matrix.Cell, _ golden: GoldenDocument) throws -> (
    atRest: Phase, midMotion: Phase
  ) {
    do {
      return try play(cell, golden)
    } catch let refusal where cell.shape == .functionBody {
      let refused = Phase(frames: ["refused: \(refusal)"], firstDifference: "refused: \(refusal)")
      return (refused, refused)
    }
  }

  private static func play(_ cell: Matrix.Cell, _ golden: GoldenDocument) throws -> (
    atRest: Phase, midMotion: Phase
  ) {
    let session = try NativeSwiftDocumentSession.open(data: Matrix.document(cell))
    var atRest = Phase()
    var midMotion = Phase()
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
      let isMatch = drawn.count == paint.rects.count && zip(drawn, paint.rects).allSatisfy(matches)
      let label = golden.stampStepSensitive ? "[t] " : ""
      let difference =
        "\(label)frame \(paint.frame) (layout \(paint.layoutWidth.map { "\($0)" } ?? "-"), shown "
        + "\(paint.shownWidth.map { "\($0)" } ?? "-")): AndroidX \(paint.rects), Swift \(drawn)"
      var phase = paint.isAtRest ? atRest : midMotion
      phase.frames.append("\(paint.frame) \(drawn)")
      if !isMatch { phase.firstDifference = phase.firstDifference ?? difference }
      if paint.isAtRest { atRest = phase } else { midMotion = phase }
    }
    return (atRest, midMotion)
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

  /// Expects `phase` to match AndroidX, or, when the cell lists `group` there, to differ and draw
  /// exactly `pin`: a listed phase that changes in either direction fails.
  static func expectPhase(
    _ phase: Phase, of cell: Matrix.Cell, _ phaseKey: String,
    knownIssue group: CanvasAndroidXKnownIssues.Group?, pin: String?
  ) {
    guard let group else {
      #expect(phase.firstDifference == nil, "\(phase.firstDifference ?? "")")
      return
    }
    #expect(
      phase.firstDifference != nil,
      "\(cell.name) \(phaseKey) is listed (\(group.reason)) but matches AndroidX: update outcomes")
    #expect(
      phase.pinned == pin,
      "\(cell.name) \(phaseKey) (\(group.reason)) changed; if intended, regenerate the pins")
  }

  static let pins: Result<Pins, any Error> = Result {
    try JSONDecoder().decode(Pins.self, from: NativeTestFixtures.data(pinsFixture))
  }

  @Test(arguments: Matrix.cells)
  func aCellPaintsTheRectsAndroidXPaints(_ cell: Matrix.Cell) throws {
    let golden = try #require(try Self.goldens.get()[cell.name], "no golden: regenerate")
    try #require(
      golden.document == Matrix.document(cell).base64EncodedString(),
      "the document changed since the goldens were recorded: regenerate")
    try #require(golden.error == nil, "AndroidX refused the document: \(golden.error ?? "")")
    Self.expectEveryFrame(golden, of: cell)
    let pins = try Self.pins.get()[cell.name] ?? [:]

    let phases = try Self.phases(cell, golden)

    Self.expectPhase(
      phases.atRest, of: cell, Self.atRestKey, knownIssue: CanvasAndroidXKnownIssues.atRest(cell),
      pin: pins[Self.atRestKey])
    Self.expectPhase(
      phases.midMotion, of: cell, Self.midMotionKey,
      knownIssue: CanvasAndroidXKnownIssues.midMotion(cell), pin: pins[Self.midMotionKey])
  }

  /// A listed cell whose output changes to another wrong value.
  static let listedCell = Matrix.Cell(
    writer: .cycle, other: .none, reader: .drawBefore, shape: .canvasInLayout)

  @Test func aListedPhaseThatDrawsAnotherWrongValueFails() throws {
    let golden = try #require(try Self.goldens.get()[Self.listedCell.name])
    let group = try #require(CanvasAndroidXKnownIssues.atRest(Self.listedCell))
    var phase = try Self.phases(Self.listedCell, golden).atRest
    let pin = phase.pinned
    phase.frames[0] += " changed"

    withKnownIssue("the phase no longer draws its pin") {
      Self.expectPhase(phase, of: Self.listedCell, Self.atRestKey, knownIssue: group, pin: pin)
    }
  }

  @Test func aListedPhaseThatMatchesAndroidXFails() throws {
    let golden = try #require(try Self.goldens.get()[Self.listedCell.name])
    let group = try #require(CanvasAndroidXKnownIssues.atRest(Self.listedCell))
    var phase = try Self.phases(Self.listedCell, golden).atRest
    let pin = phase.pinned
    phase.firstDifference = nil

    withKnownIssue("the phase is listed but matches") {
      Self.expectPhase(phase, of: Self.listedCell, Self.atRestKey, knownIssue: group, pin: pin)
    }
  }

  /// Every pin belongs to a listed phase, so a pin left after its issue is fixed is dead.
  @Test func everyPinIsOfAListedPhase() throws {
    let cells = Dictionary(uniqueKeysWithValues: Matrix.cells.map { ($0.name, $0) })

    for (name, phases) in try Self.pins.get() {
      let cell = try #require(cells[name], "\(name)")
      #expect(phases[Self.atRestKey] == nil || CanvasAndroidXKnownIssues.atRest(cell) != nil)
      #expect(phases[Self.midMotionKey] == nil || CanvasAndroidXKnownIssues.midMotion(cell) != nil)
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

  /// Expects `golden` to hold each of the probe's frames once, in order and at its time; a layout
  /// cell's frames are both at rest and mid-motion, a rootless cell's have no layout.
  static func expectEveryFrame(_ golden: GoldenDocument, of cell: Matrix.Cell) {
    let frames = Array(1...frameCount)
    let isRootless = cell.shape == .drawingAtRoot

    #expect(golden.paints.map(\.frame) == frames, "\(cell.name): frames")
    #expect(
      golden.paints.map(\.timeMs) == frames.map { ($0 - 1) * frameMilliseconds },
      "\(cell.name): frame times")
    #expect(
      golden.paints.allSatisfy { ($0.layoutWidth == nil) == isRootless }, "\(cell.name): layout")
    #expect(
      isRootless || Set(golden.paints.map(\.isAtRest)) == [true, false],
      "\(cell.name): a phase has no frames")
  }

  @Test func aGoldenWithoutItsFramesFails() throws {
    let cell = Self.listedCell
    let golden = try #require(try Self.goldens.get()[cell.name])
    let withoutFrames = GoldenDocument(
      name: golden.name, document: golden.document, error: nil, paints: [])
    let withoutMotion = GoldenDocument(
      name: golden.name, document: golden.document, error: nil,
      paints: golden.paints.filter(\.isAtRest))

    withKnownIssue("no frames") { Self.expectEveryFrame(withoutFrames, of: cell) }
    withKnownIssue("no mid-motion frames") { Self.expectEveryFrame(withoutMotion, of: cell) }
  }

  @Test func aGoldenWithTheWrongLayoutFails() throws {
    let rootless = Matrix.Cell(
      writer: .plainStep, other: .none, reader: .drawAfter, shape: .drawingAtRoot)
    let golden = try #require(try Self.goldens.get()[rootless.name])
    let laidOut = golden.paints.map {
      GoldenPaint(
        frame: $0.frame, timeMs: $0.timeMs, layoutWidth: Matrix.rootlessWidth,
        shownWidth: Matrix.rootlessWidth, rects: $0.rects)
    }
    let withLayout = GoldenDocument(
      name: golden.name, document: golden.document, error: nil, paints: laidOut)

    withKnownIssue("a rootless golden with a layout") {
      Self.expectEveryFrame(withLayout, of: rootless)
    }
  }

  /// A width-0 hairline matches Swift's default width 1; any other stroke must be equal.
  @Test func aStrokeMatchesOnlyItsOwnWidthOrTheHairline() {
    let edges: [Float] = [0, 0, Matrix.paintProbeRightEdge, Matrix.componentHeight]
    let hairline = edges + [0]
    let swiftDefault = edges + [Self.hairlineWidthAtDensityOne]
    let otherStep = edges + [Matrix.otherStepValue]

    #expect(Self.matches(swiftDefault, hairline))
    #expect(!Self.matches(otherStep, hairline))
    #expect(!Self.matches(swiftDefault, otherStep))
  }

  @Test func theProbePlaysTheFramesTheGoldensHold() throws {
    let probe = try RepositorySource.text(Self.probePath)

    #expect(
      try RepositorySource.integer(in: probe, matching: #"PAINTS = (\d+),"#) == Self.frameCount)
    #expect(
      try RepositorySource.integer(in: probe, matching: #"FRAME_MS = (\d+),"#)
        == Self.frameMilliseconds)
  }

  /// A competing step and the writer write different values, so after the first frame (which
  /// reads the initial value before the writer) the reads before and after the writer, which see
  /// a different last write, draw differently in AndroidX.
  @Test func aCompetingStepIsToldApartFromTheWriter() throws {
    let cellNames = Set(Matrix.cells.map(\.name))
    let readerPairs: [(Matrix.Reader, Matrix.Reader)] = [
      (.drawBefore, .drawAfter), (.paintDataBefore, .paintDataAfter),
      (.matrixProductBefore, .matrixProductAfter), (.stepBefore, .stepAfter),
    ]
    let competingSteps: [Matrix.OtherWriter] = [.earlierStep, .laterStep, .stepReadingUnsetID]
    var comparedPairs = 0

    for writer in Matrix.WriterKind.allCases {
      for other in competingSteps {
        for (before, after) in readerPairs {
          let cells = [before, after].map {
            Matrix.Cell(writer: writer, other: other, reader: $0, shape: .canvasInLayout)
          }
          guard cells.allSatisfy({ cellNames.contains($0.name) }) else { continue }
          let paints = try cells.map { try #require(try Self.goldens.get()[$0.name]).paints }
          #expect(
            paints[0].dropFirst().map(\.rects) != paints[1].dropFirst().map(\.rects),
            "\(cells[0].name) and \(after) draw the same")
          comparedPairs += 1
        }
      }
    }
    #expect(comparedPairs == Self.competingStepPairCount)
  }

  /// The probe stamps the load and frame 1 apart, as a device whose first draw follows the load
  /// does: a rootless reader matrix applied at load and again at frame 1, after the writer moved
  /// its input, recomputes, so its first frame draws what the reader after the writer draws.
  @Test func theLoadAndTheFirstFrameStampTheMatrixApart() throws {
    let readers: [Matrix.Reader] = [.matrixProductBefore, .matrixProductAfter]
    let paints = try readers.map {
      let cell = Matrix.Cell(writer: .plainStep, other: .none, reader: $0, shape: .drawingAtRoot)
      return try #require(try Self.goldens.get()[cell.name]).paints
    }

    #expect(paints[0].first?.rects == paints[1].first?.rects)
  }

  /// A PaintData write of the target draws a stroke that the default paint (width 0, read as
  /// width 1) cannot, so a lost write shows.
  @Test func aPaintDataReadDrawsAStrokeUnlikeTheDefault() throws {
    let defaultWidths: Set<Float> = [0, Self.hairlineWidthAtDensityOne]
    let readers: Set<Matrix.Reader> = [.paintDataBefore, .paintDataAfter]

    for cell in Matrix.cells where readers.contains(cell.reader) {
      let golden = try #require(try Self.goldens.get()[cell.name])
      let strokes = golden.paints.compactMap { $0.rects.last?[Self.strokeWidthIndex] }
      #expect(strokes.allSatisfy { !defaultWidths.contains($0) }, "\(cell.name): \(strokes)")
    }
  }

  /// The sweep labels the cell whose frame 1 changes when the load and frame 1 share a stamp
  /// (100 h + 5 ms of uptime, a 20 ms load gap), whatever its Swift cause.
  @Test func theStampSweepLabelsALoadAndFirstFrameCollision() throws {
    let cell = Matrix.Cell(
      writer: .inCanvasConstant, other: .none, reader: .matrixProductBefore, shape: .drawingAtRoot)

    #expect(try #require(try Self.goldens.get()[cell.name]).stampStepSensitive)
  }

  /// The FNV-1a 64-bit hash of `bytes` as 16 hex digits, as generate_goldens.py's `fingerprint`.
  static func fingerprint(of bytes: some Sequence<UInt8>) -> String {
    let hash = bytes.reduce(fnvOffsetBasis) { hash, byte in (hash ^ UInt64(byte)) &* fnvPrime }
    let hex = String(hash, radix: 16)
    return String(repeating: "0", count: fingerprintHexDigits - hex.count) + hex
  }

  /// A cell's host events as the generator's `<name>.events` file: `<frame> write <value>` or
  /// `<frame> click` lines.
  static func hostEvents(of cell: Matrix.Cell) -> String {
    let lines = Matrix.eventFrames.flatMap { frame in
      Matrix.events(of: cell, beforeFrame: frame).map { event in
        switch event {
        case .write(let written): "\(frame) write \(written)"
        case .click: "\(frame) click"
        }
      }
    }
    return lines.map { $0 + "\n" }.joined()
  }

  /// Every cell's name and events, by name, as the generator fingerprints the events it played.
  static var hostEventsScript: String {
    // lint-ok: R15 the generator's sorted file order; 632 cells, once per test
    Matrix.cells.sorted { $0.name < $1.name }.map { "\($0.name)\n" + hostEvents(of: $0) }.joined()
  }

  /// Goldens recorded with another probe, patch or host events are stale even when the documents
  /// are the same.
  @Test func everyGoldenFileRecordsTheCurrentProbePatchAndHostEvents() throws {
    let probe = Self.fingerprint(of: Array(try RepositorySource.text(Self.probePath).utf8))
    let patch = Self.fingerprint(of: Array(try RepositorySource.text(Self.patchPath).utf8))
    let hostEvents = Self.fingerprint(of: Array(Self.hostEventsScript.utf8))

    for writer in Matrix.WriterKind.allCases {
      let json = try NativeTestFixtures.data("androidx-goldens/\(writer.rawValue).json")
      let goldens = try JSONDecoder().decode(Goldens.self, from: json)
      #expect(goldens.probeFingerprint == probe, "\(writer): the probe changed: regenerate")
      #expect(goldens.patchFingerprint == patch, "\(writer): the patch changed: regenerate")
      #expect(
        goldens.hostEventsFingerprint == hostEvents,
        "\(writer): the host events changed: regenerate")
    }
  }

  @Test func everyGoldenComesFromTheSameAndroidXRevision() throws {
    let revisions = try Matrix.WriterKind.allCases.map { writer in
      let json = try NativeTestFixtures.data("androidx-goldens/\(writer.rawValue).json")
      return try JSONDecoder().decode(Goldens.self, from: json).androidxRevision
    }

    #expect(Set(revisions) == [CanvasAndroidXKnownIssues.androidxRevision])
  }

  /// Not a check: writes what Swift paints today in each listed phase to the file
  /// `pinsFileVariable` names.
  @Test(.enabled(if: ProcessInfo.processInfo.environment[pinsFileVariable] != nil))
  func writePinsOfTheKnownIssues() throws {
    let file = try #require(ProcessInfo.processInfo.environment[Self.pinsFileVariable])
    var pins = Pins()
    for cell in Matrix.cells {
      let golden = try #require(try Self.goldens.get()[cell.name])
      let phases = try Self.phases(cell, golden)
      var cellPins = [String: String]()
      if CanvasAndroidXKnownIssues.atRest(cell) != nil {
        cellPins[Self.atRestKey] = phases.atRest.pinned
      }
      if CanvasAndroidXKnownIssues.midMotion(cell) != nil {
        cellPins[Self.midMotionKey] = phases.midMotion.pinned
      }
      if !cellPins.isEmpty { pins[cell.name] = cellPins }
    }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
    try encoder.encode(pins).write(to: URL(fileURLWithPath: file))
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
      try Data(Self.hostEvents(of: cell).utf8).write(
        to: directory.appendingPathComponent("\(cell.name).events"))
    }
  }
}

extension NativeSwiftNodeSnapshot {
  /// This node's commands and its descendants', depth first.
  fileprivate var subtreeCommands: [NativeSwiftDrawCommandSnapshot] {
    commands + children.flatMap(\.subtreeCommands)
  }
}
