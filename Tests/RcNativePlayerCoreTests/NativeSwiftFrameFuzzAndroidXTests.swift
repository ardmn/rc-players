import Foundation
import Testing

@testable @_spi(Conformance) @_spi(LayoutAnimation) import RcNativePlayerCore

/// The frame fuzzer's differential oracle: seeded corpus documents, played through new-time frames,
/// paint the rects AndroidX remote-core eea249910d72 painted (`Fixtures/frame-fuzz-goldens.json`).
/// The corpus leaves out what an approved deviation decides (frame-model design, Clarification 2 of f).
@Suite struct NativeSwiftFrameFuzzAndroidXTests {
  typealias Canvas = NativeSwiftCanvasAndroidXDifferentialTests
  typealias Golden = Canvas.GoldenDocument

  static let corpusSeeds = 1...60
  static let goldenFixture = "frame-fuzz-goldens.json"
  static let documentsDirectoryVariable = "RC_FRAME_FUZZ_ANDROIDX_DOCUMENTS"
  /// The paints a settling forward read may lag on frame 1 and after the motion ends
  /// (`NativeSwiftCanvasAndroidXDifferentialTests.longestChainLag`).
  static let forwardReadLagFrames = Canvas.longestChainLag
  /// The seed stream of the corpus, apart from the main fuzzer's.
  static let corpusSalt: UInt64 = 0xA11D_0C0D

  /// The corpus document of `seed`, nil when its steps form a cycle (an approved deviation).
  static func recipe(seed: Int) -> FrameFuzzRecipe? {
    var random = SplitMix64(seed: UInt64(seed) ^ corpusSalt)
    let recipe = FrameFuzzRecipe.random(using: &random, differentialOnly: true)
    return recipe.hasStepCycle ? nil : recipe
  }

  static let goldens: Result<[String: Golden], any Error> = Result {
    let json = try NativeTestFixtures.data(goldenFixture)
    let documents = try JSONDecoder().decode(Canvas.Goldens.self, from: json).documents
    return Dictionary(documents.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
  }

  static func name(seed: Int) -> String { "fuzz-\(seed)" }

  /// Whether frame `index` of `golden` is compared for `recipe` (see the suite's comment).
  static func isCompared(_ index: Int, of golden: Golden, _ recipe: FrameFuzzRecipe) -> Bool {
    guard recipe.hasForwardReadIntoACanvas else { return true }
    guard index >= forwardReadLagFrames else { return false }
    guard let resize = Canvas.resizeIndex(golden.paints) else { return true }
    let atRest = golden.paints.indices.first { candidate in
      candidate >= resize
        && golden.paints[candidate...].allSatisfy { $0.layoutWidth == $0.shownWidth }
    }
    return index < resize || index >= (atRest ?? golden.paints.count) + forwardReadLagFrames
  }

  /// The first compared frame whose rects differ from AndroidX's, nil when every one matches.
  static func firstDifference(_ recipe: FrameFuzzRecipe, _ golden: Golden) throws -> String? {
    let session = try NativeSwiftDocumentSession.open(data: recipe.documentData)
    for (index, paint) in golden.paints.enumerated() {
      let drawn = Canvas.rects(
        try Canvas.frameCommands(session, paint, timeSeconds: Canvas.seconds(of: paint)))
      guard isCompared(index, of: golden, recipe) else { continue }
      let matches =
        drawn.count == paint.rects.count && zip(drawn, paint.rects).allSatisfy(Canvas.matches)
      if !matches {
        return
          "frame \(paint.frame) (t \(paint.timeMs) ms, box \(paint.layoutWidth.map(String.init(describing:)) ?? "-")/"
          + "\(paint.shownWidth.map(String.init(describing:)) ?? "-")): Swift \(drawn) AndroidX \(paint.rects)"
      }
    }
    return nil
  }

  @Test(arguments: corpusSeeds)
  func aFuzzDocumentPaintsTheRectsAndroidXPaints(seed: Int) throws {
    guard let recipe = Self.recipe(seed: seed) else { return }
    let golden = try #require(
      try Self.goldens.get()[Self.name(seed: seed)], "no golden: regenerate")
    try #require(
      golden.document == recipe.documentData.base64EncodedString(),
      "the document changed since the goldens were recorded: regenerate")
    try #require(golden.error == nil, "AndroidX refused the document: \(golden.error ?? "")")

    let difference = try Self.firstDifference(recipe, golden)

    #expect(difference == nil, "seed \(seed) recipe \(recipe): \(difference ?? "")")
  }

  /// Not a check: writes each corpus document as `fuzz-<seed>.rc` for the golden generator.
  @Test(.enabled(if: ProcessInfo.processInfo.environment[documentsDirectoryVariable] != nil))
  func writeDocumentsForTheGoldenGenerator() throws {
    let directory = URL(
      fileURLWithPath: try #require(
        ProcessInfo.processInfo.environment[Self.documentsDirectoryVariable]))
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    for seed in Self.corpusSeeds {
      guard let recipe = Self.recipe(seed: seed) else { continue }
      try recipe.documentData.write(
        to: directory.appendingPathComponent("\(Self.name(seed: seed)).rc"))
    }
  }
}

extension FrameFuzzRecipe {
  /// Each step's place in wire order: the steps before the root first, then the canvas's.
  private var wireOrder: [Int: Int] {
    let order =
      steps.indices.filter { !steps[$0].inCanvas } + steps.indices.filter { steps[$0].inCanvas }
    return Dictionary(uniqueKeysWithValues: order.enumerated().map { ($0.element, $0.offset) })
  }

  /// The steps step `index` reads, by index.
  private func readSteps(of index: Int) -> [Int] {
    [steps[index].left, steps[index].right].compactMap { operand in
      guard case .value(let valueID) = operand else { return nil }
      let stepIndex = valueID - IDs.firstStepID
      return steps.indices.contains(stepIndex) ? stepIndex : nil
    }
  }

  /// Whether a step reads itself, directly or through other steps.
  var hasStepCycle: Bool {
    func reaches(_ start: Int, from index: Int, seen: Set<Int>) -> Bool {
      readSteps(of: index).contains { read in
        read == start
          || (!seen.contains(read) && reaches(start, from: read, seen: seen.union([read])))
      }
    }
    return steps.indices.contains { reaches($0, from: $0, seen: []) }
  }

  /// Whether a step reads one written later in wire order that reads the box's width, directly or
  /// through other steps. AndroidX publishes the width in layout (Component.java:824-845), after
  /// the paint's dirty-variable loop (CoreDocument.java:2403-2412), so such a read lags a paint;
  /// Swift settles it at the measured size (R40, canvas design "chains settle, no lag").
  var hasForwardReadOfTheWidth: Bool {
    func readsTheWidth(_ index: Int, seen: Set<Int>) -> Bool {
      [steps[index].left, steps[index].right].contains(.value(Spec.widthID))
        || readSteps(of: index).contains { read in
          !seen.contains(read) && readsTheWidth(read, seen: seen.union([read]))
        }
    }
    let order = wireOrder
    return steps.indices.contains { reader in
      readSteps(of: reader).contains { read in
        (order[read] ?? 0) > (order[reader] ?? 0) && readsTheWidth(read, seen: [read])
      }
    }
  }

  /// Whether a step reads one written later in wire order, either of them inside the canvas.
  var hasForwardReadIntoACanvas: Bool {
    let order = wireOrder
    return steps.indices.contains { reader in
      readSteps(of: reader).contains { read in
        (order[read] ?? 0) > (order[reader] ?? 0)
          && (steps[read].inCanvas || steps[reader].inCanvas)
      }
    }
  }
}
