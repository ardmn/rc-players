import Foundation
import Testing

@testable @_spi(Conformance) @_spi(LayoutAnimation) import RcNativePlayerCore

/// Each call script, played on a session, draws per request the rects AndroidX remote-core
/// eea249910d72 drew for it (`Fixtures/frame-fuzz-call-script-goldens.json`, from
/// scripts/frame-fuzz-androidx-goldens/generate_call_script_goldens.py). The probe follows
/// AndroidX's own paints but for the approved deviations: a request that changes nothing is no
/// paint, and a RUN_ACTION counter steps once per new frame.
@Suite struct NativeSwiftFrameFuzzCallScriptAndroidXTests {
  typealias Canvas = NativeSwiftCanvasAndroidXDifferentialTests
  typealias GoldenPaint = Canvas.GoldenPaint
  typealias IDs = FrameFuzzIDs

  struct GoldenScript: Decodable {
    let name: String
    /// The base64 wire bytes and the script the goldens were recorded from.
    let document: String
    let calls: String
    let error: String?
    /// One paint per request, in call order.
    let paints: [GoldenPaint]
  }

  struct Goldens: Decodable {
    let documents: [GoldenScript]
  }

  static let corpusSeeds = 1...400
  static let goldenFixture = "frame-fuzz-call-script-goldens.json"
  static let documentsDirectoryVariable = "RC_FRAME_FUZZ_CALL_SCRIPT_DOCUMENTS"
  /// The seed stream of this corpus, apart from the other fuzzers'.
  static let corpusSalt: UInt64 = 0xCA11_5C21
  static let millisecondsPerSecond: Double = 1_000
  /// A rect's right edge, in the golden's `[left, top, right, bottom, stroke]` layout.
  static let rightEdgeIndex = 2

  static let goldens: Result<[String: GoldenScript], any Error> = Result {
    let json = try NativeTestFixtures.data(goldenFixture)
    let scripts = try JSONDecoder().decode(Goldens.self, from: json).documents
    return Dictionary(scripts.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
  }

  static func name(seed: Int) -> String { "script-\(seed)" }

  static func script(seed: Int) -> FrameFuzzCallScript? {
    FrameFuzzCallScript.generate(seed: seed, salt: corpusSalt)
  }

  /// What the calls before a request did, for the rules `expectedRects` applies.
  struct CallsBefore {
    var requests = 0
    var firstRequestMs: Int?
    var hostFloatWrittenBeforeTheFirstRequest = false
    var hostTextWritten = false

    mutating func record(_ call: FrameFuzzHostCall) {
      switch call {
      case .request(let timeMs, _, _):
        requests += 1
        if firstRequestMs == nil { firstRequestMs = timeMs }
      case .hostFloat: if requests == 0 { hostFloatWrittenBeforeTheFirstRequest = true }
      case .hostText: hostTextWritten = true
      case .firstPaint: break
      }
    }
  }

  /// AndroidX's rects for `paint`, each rect a rule below leaves out matching anything:
  /// - the counter's is the frame count (approved deviation "RUN_ACTION once per frame"; AndroidX
  ///   runs it per paint, RunActionOperation.java:80-98);
  /// - the component-value tween's, after the first paint: AndroidX publishes a component's size in
  ///   layout (Component.java:824-845), after the paint's dirty-variable loop
  ///   (CoreDocument.java:2403-2412), so the tween lags a paint and follows the shown width; Swift
  ///   retargets at the measured size in the same paint (design clarification "refinement retargets",
  ///   R40: no frame of lag);
  /// - the caption's, once the host wrote it: AndroidX never lets a document write replace a host
  ///   override (RemoteComposeState.java:183-195), Swift re-runs the document's `TextFromFloat`
  ///   over it (pre-existing on 5c2e4812, tracked separately);
  /// - the host-float tween's, for its first `tweenSeconds` after a write before the first
  ///   request: AndroidX starts it at load (FloatExpression.java:180-196) and eases to the write,
  ///   Swift starts it at the write (pre-existing on 5c2e4812, tracked separately).
  static func expectedRects(
    _ paint: GoldenPaint, _ recipe: FrameFuzzRecipe, after calls: CallsBefore
  ) -> [[Float?]] {
    var rects = paint.rects
    func leaveOut(_ drawnID: Int) {
      guard let index = recipe.drawnRectIDs.firstIndex(of: drawnID), rects.indices.contains(index)
      else { return }
      rects[index] = rects[index].map { _ in nil }
    }
    if recipe.counter, rects.indices.contains(IDs.hostRectCount) {
      rects[IDs.hostRectCount][rightEdgeIndex] = Float(paint.frame)
    }
    if calls.requests > 0 { leaveOut(IDs.componentTweenID) }
    if calls.hostTextWritten { leaveOut(IDs.captionMergedLengthID) }
    let tweenFromTheFirstWriteEndsMs =
      (calls.firstRequestMs ?? paint.timeMs) + Int(IDs.tweenSeconds * Float(millisecondsPerSecond))
    if calls.hostFloatWrittenBeforeTheFirstRequest, paint.timeMs < tweenFromTheFirstWriteEndsMs {
      leaveOut(IDs.tweenID)
    }
    return rects
  }

  /// What `request` draws in the canvas: a frame at AndroidX's laid-out width, then a paint at
  /// its shown width, as `Canvas.frameCommands` with the request's wall clock.
  static func requestedRects(
    _ session: NativeSwiftDocumentSession, timeMs: Int, epochMillis: Int64, _ paint: GoldenPaint
  ) throws -> [[Float]] {
    let wallClock = NativeSwiftWallClock(epochMillis: epochMillis, offsetSeconds: 0)
    let timeSeconds = Double(timeMs) / millisecondsPerSecond
    let layoutWidth = try #require(paint.layoutWidth, "the corpus documents have a layout")
    let shownWidth = try #require(paint.shownWidth, "the corpus documents have a layout")
    let laidOut = try session.snapshot(
      timeSeconds: timeSeconds, wallClock: wallClock,
      measuredComponents: Canvas.box(width: layoutWidth))
    let shown = try session.paintCommands(shownComponents: Canvas.box(width: shownWidth))
    if let painted = shown[Canvas.Matrix.canvasID] ?? shown[Canvas.Matrix.canvasContentID] {
      return Canvas.rects(painted)
    }
    let canvas = try #require(SizeAnimationPaintSpec.node(Canvas.Matrix.canvasID, in: laidOut.root))
    return Canvas.rects(Canvas.subtreeCommands(canvas))
  }

  /// Plays `script` and names the first request whose rects differ from AndroidX's.
  static func firstDifference(
    _ script: FrameFuzzCallScript, _ golden: GoldenScript
  ) throws -> String? {
    let session = try NativeSwiftDocumentSession.open(data: script.recipe.documentData)
    var paintIndex = 0
    var callsBefore = CallsBefore()
    for (index, call) in script.calls.enumerated() {
      defer { callsBefore.record(call) }
      switch call {
      case .hostFloat(let value): _ = session.setFloat(value, for: IDs.hostFloatName)
      case .hostText(let text): _ = session.setString(text, for: IDs.captionName)
      case .firstPaint(let seconds): session.setFirstPaintTime(TimeInterval(seconds))
      case .request(let timeMs, _, let epochMillis):
        try #require(golden.paints.indices.contains(paintIndex), "fewer paints than requests")
        let paint = golden.paints[paintIndex]
        paintIndex += 1
        let drawn = try requestedRects(session, timeMs: timeMs, epochMillis: epochMillis, paint)
        let expected = expectedRects(paint, script.recipe, after: callsBefore)
        guard drawn.count != expected.count || !zip(drawn, expected).allSatisfy(Canvas.matches)
        else { continue }
        let callsSoFar = script.calls[...index].map(\.description).joined(separator: "; ")
        return "call \(index) [\(callsSoFar)]: Swift \(drawn) AndroidX \(expected)"
      }
    }
    return nil
  }

  @Test(arguments: corpusSeeds)
  func aCallScriptDrawsTheRectsAndroidXDraws(seed: Int) throws {
    guard let script = Self.script(seed: seed) else { return }
    let golden = try #require(
      try Self.goldens.get()[Self.name(seed: seed)], "no golden: regenerate")
    try #require(
      golden.document == script.recipe.documentData.base64EncodedString()
        && golden.calls == script.scriptText,
      "the document or its calls changed since the goldens were recorded: regenerate")
    try #require(golden.error == nil, "AndroidX refused the script: \(golden.error ?? "")")

    let difference = try Self.firstDifference(script, golden)

    #expect(difference == nil, "seed \(seed) recipe \(script.recipe): \(difference ?? "")")
  }

  /// Not a check: writes each script as `script-<seed>.rc` and `.calls` for the golden generator.
  @Test(.enabled(if: ProcessInfo.processInfo.environment[documentsDirectoryVariable] != nil))
  func writeScriptsForTheGoldenGenerator() throws {
    let directory = URL(
      fileURLWithPath: try #require(
        ProcessInfo.processInfo.environment[Self.documentsDirectoryVariable]))
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    for seed in Self.corpusSeeds {
      guard let script = Self.script(seed: seed) else { continue }
      let base = directory.appendingPathComponent(Self.name(seed: seed))
      try script.recipe.documentData.write(to: base.appendingPathExtension("rc"))
      try Data(script.scriptText.utf8).write(to: base.appendingPathExtension("calls"))
    }
  }
}
