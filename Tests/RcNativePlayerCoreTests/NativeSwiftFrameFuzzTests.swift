import Foundation
import Testing

@testable @_spi(Conformance) @_spi(LayoutAnimation) import RcNativePlayerCore

/// Frame-semantics fuzzing: seeded documents and host-call sequences, checked against the frame rules
/// and twins; each failure class is shrunk to a repro in `RC_FRAME_FUZZ_OUT`.
/// `RC_FRAME_FUZZ_SEEDS` and `RC_FRAME_FUZZ_FIRST_SEED` choose the seeds.
@Suite struct NativeSwiftFrameFuzzTests {
  static let defaultSeedCount = 100
  static let seedCountVariable = "RC_FRAME_FUZZ_SEEDS"
  static let firstSeedVariable = "RC_FRAME_FUZZ_FIRST_SEED"
  static let outputVariable = "RC_FRAME_FUZZ_OUT"

  static func environmentInt(_ name: String) -> Int? {
    ProcessInfo.processInfo.environment[name].flatMap { Int($0) }
  }

  /// The recipe and the call sequence seed `seed` draws.
  static func generated(seed: UInt64) -> (FrameFuzzRecipe, [FrameFuzzCall]) {
    var random = SplitMix64(seed: seed)
    let recipe = FrameFuzzRecipe.random(using: &random)
    return (recipe, FrameFuzzCall.randomSequence(for: recipe, using: &random))
  }

  @Test func everyHostSequenceKeepsTheFrameRules() throws {
    let seedCount = Self.environmentInt(Self.seedCountVariable) ?? Self.defaultSeedCount
    let firstSeed = Self.environmentInt(Self.firstSeedVariable) ?? 1
    var repros: [String: FrameFuzzRepro] = [:]
    var seedsPerClass: [String: Int] = [:]
    let started = ProcessInfo.processInfo.systemUptime

    for seed in firstSeed..<(firstSeed + seedCount) {
      let (recipe, calls) = Self.generated(seed: UInt64(seed))
      let classes = Dictionary(
        FrameFuzzCheck.violations(recipe, calls).map { ($0.classKey, $0) },
        uniquingKeysWith: { first, _ in first })
      for (key, violation) in classes {
        seedsPerClass[key, default: 0] += 1
        if repros[key] == nil {
          repros[key] = FrameFuzzRepro.shrink(
            seed: UInt64(seed), recipe: recipe, calls: calls, violation: violation)
        }
      }
    }

    let elapsed = ProcessInfo.processInfo.systemUptime - started
    let directory = try Self.writeRepros(repros, seedsPerClass: seedsPerClass)
    print(
      "frame fuzz: \(seedCount) seeds from \(firstSeed), \(String(format: "%.2f", elapsed)) s, "
        + "\(repros.count) failure classes, repros in \(directory.path)")
    for (key, repro) in repros.sorted(by: { $0.key < $1.key }) {
      Issue.record(
        "\(key): \(seedsPerClass[key] ?? 0) seeds; minimal repro \(directory.path)/\(key).txt\n\(repro)"
      )
    }
  }

  /// Writes one `<class>.txt` per failure class and a `summary.txt`; returns the directory.
  static func writeRepros(
    _ repros: [String: FrameFuzzRepro], seedsPerClass: [String: Int]
  ) throws -> URL {
    let directory =
      ProcessInfo.processInfo.environment[outputVariable].map { URL(fileURLWithPath: $0) }
      ?? FileManager.default.temporaryDirectory.appendingPathComponent("rc-frame-fuzz")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    var summary: [String] = []
    for (key, repro) in repros.sorted(by: { $0.key < $1.key }) {
      try "\(repro)\n".write(
        to: directory.appendingPathComponent("\(key).txt"), atomically: true, encoding: .utf8)
      summary.append("\(key)\t\(seedsPerClass[key] ?? 0) seeds\t\(repro.calls.count) calls")
    }
    try (summary.joined(separator: "\n") + "\n").write(
      to: directory.appendingPathComponent("summary.txt"), atomically: true, encoding: .utf8)
    return directory
  }

  /// The seed where theme A->B->A between two particle queries walked the document again.
  static let themeWriteBackBetweenParticleQueriesSeed: UInt64 = 4838
  /// Seeds that once found a failure class, kept so the default run checks them.
  static let seedsThatFoundAClass = [themeWriteBackBetweenParticleQueriesSeed]

  @Test(arguments: seedsThatFoundAClass)
  func aSeedThatFoundAClassKeepsTheFrameRules(seed: UInt64) {
    let (recipe, calls) = Self.generated(seed: seed)

    let violations = FrameFuzzCheck.violations(recipe, calls)

    #expect(violations.isEmpty, "\(violations.map(\.classKey))")
  }

  // MARK: The harness itself

  /// A sequence of new-time frames on a plain document breaks no rule: the harness's model
  /// accepts what every head before the frame-state work already did.
  @Test func newTimeFramesAloneBreakNoRule() {
    let recipe = FrameFuzzRecipe(counter: true, counterSound: true)
    let calls: [FrameFuzzCall] = [
      .frame(millis: 0, boxWidth: 40), .frame(millis: 16, boxWidth: 40),
      .frame(millis: 100, boxWidth: 60),
    ]

    #expect(FrameFuzzCheck.violations(recipe, calls).isEmpty)
  }

  /// The shrinker keeps the failure: ddmin reduces calls to those the predicate needs.
  @Test func ddminKeepsOnlyTheCallsTheFailureNeeds() {
    let needed: [FrameFuzzCall] = [.tap, .probe]
    let calls: [FrameFuzzCall] = [.refused, .tap, .paint(boxWidth: 40), .rewriteFloat, .probe]

    let minimal = FrameFuzzRepro.minimalCalls(calls) { candidate in
      needed.allSatisfy(candidate.contains)
    }

    #expect(minimal == needed)
  }

  /// A seed draws the same recipe and calls every time, so a printed seed reproduces.
  @Test func aSeedDrawsTheSameCaseEveryTime() {
    let first = Self.generated(seed: 42)
    let second = Self.generated(seed: 42)

    #expect(first.0 == second.0)
    #expect(first.1 == second.1)
  }
}
