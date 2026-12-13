import Foundation
import Testing

@testable @_spi(LayoutAnimation) import RcNativePlayerCore

#if canImport(Darwin)
  import Darwin
#endif

/// Host-independent performance evidence for the pure-Swift document core.
///
/// The simulator evidence run measures the UIKit view tree; this measures what both Apple renderers
/// sit on, so a regression in decode, frame resolution, retained-session reuse, or document
/// replacement is attributable to the core rather than to a host. Output is machine-readable and
/// carries the budgets it was judged against, so a run is reviewable without rerunning it.
///
/// Timing on a hosted runner is noisy, so the timing budgets are order-of-magnitude ceilings meant
/// to catch a real regression, not a tuning gate. The structural numbers — node and command
/// counts, retained-frame allocation growth — are the parts that hold exactly.
///
/// Timing only means something in an optimized build, so this runs only when
/// `RC_NATIVE_CORE_BENCHMARK_OUTPUT` names the report to write; `scripts/measure-native-swift-core.sh`
/// sets it and builds the release configuration. An ordinary `swift test` skips it.
@Suite struct NativeSwiftBenchmark {
  private struct FixtureReport: Codable {
    let id: String
    let bytes: Int
    let nodeCount: Int
    let drawCommandCount: Int
    let medianDecodeMilliseconds: Double
    let medianFirstFrameMilliseconds: Double
    let medianSteadyFrameMilliseconds: Double
    let medianReplacementMilliseconds: Double
    let retainedFrameResidentByteGrowth: Int64
  }

  private struct FeedArrivalReport: Codable {
    let fixture: String
    let cardCount: Int
    let iterations: Int
    let medianTotalMilliseconds: Double
    let medianPerCardMilliseconds: Double
  }

  private struct HostValueUpdateReport: Codable {
    let fixture: String
    let mutationsPerUpdate: Int
    let iterations: Int
    let medianMilliseconds: Double
  }

  private struct StaticWallClockReport: Codable {
    let fixture: String
    let frames: Int
    let medianFrameMilliseconds: Double
  }

  /// Steady per-frame cost of value resolution alone, against the number of float expressions: the
  /// base line a change to the session's value resolution is measured against.
  private struct ResolutionCostReport: Codable {
    let shape: NativeSwiftResolutionCostDocument.Shape
    /// n: float expressions for the `floats`-based shapes, integer-float pairs for
    /// `interleavedChain`.
    let size: Int
    /// The frames the median is taken over, after the warm-up.
    let sampledFrames: Int
    let medianFrameMilliseconds: Double
  }

  /// Steady per-frame cost of a document with many texts, one written by a host and one written by
  /// a text step every frame: what `beginFrame`'s text reset costs.
  private struct TextResetCostReport: Codable {
    let textCount: Int
    /// The frames the median is taken over, after the warm-up.
    let sampledFrames: Int
    let medianFrameMilliseconds: Double
  }

  /// Cost of one mid-motion `paintCommands`, which replays the accepted frame at the shown size,
  /// against the number of values the canvas does not read.
  private struct PaintCostReport: Codable {
    let unrelatedValueCount: Int
    /// The paints the median is taken over, after the warm-up.
    let sampledPaints: Int
    let medianPaintMilliseconds: Double
    /// The median of as many resolved frames of the same session, which a paint may not exceed.
    let medianFrameMilliseconds: Double
  }

  /// No unrelated value, then counts a factor of 10 apart. A paint replays the frame, so its cost
  /// grows with the document as a frame's does; `paintCostOverFrame` gates only the paint against
  /// a frame of the same document, and the report shows the growth.
  private static let paintCostUnrelatedValueCounts = [0, 100, 1000]
  /// Where the unrelated float expressions start, clear of `SizeAnimationPaintSpec`'s ids.
  private static let paintCostFirstUnrelatedID = 1000

  /// Text-table sizes a factor of 10 apart, so a per-frame copy of the table shows as growth
  /// while the tracked reset stays flat.
  private static let textResetTextCounts = [100, 1000]
  /// What the host writes over the first text; any value other than the document's.
  private static let textResetHostText = "host"

  /// 100 to 5000, a factor of 50, so a cost that grows faster than n shows; 5000 keeps the run
  /// near 0.25 s.
  private static let resolutionCostSizes = [100, 1000, 5000]
  /// Frames each resolution-cost session renders before timing: the first frames fill the
  /// session's value tables and per-document caches.
  private static let resolutionWarmUpFrames = 20

  private struct Scenarios: Codable {
    let feedArrival: FeedArrivalReport
    let hostValueSingle: HostValueUpdateReport
    let hostValueBurst: HostValueUpdateReport
    let staticWallClockReuse: StaticWallClockReport
    let resolutionCost: [ResolutionCostReport]
    let textReset: [TextResetCostReport]
    let paintCost: [PaintCostReport]
  }

  private struct Budgets: Codable {
    let decodeMilliseconds: Double
    let firstFrameMilliseconds: Double
    let steadyFrameMilliseconds: Double
    let replacementMilliseconds: Double
    /// The most the text reset's frame may cost at the largest of `textResetTextCounts` over the
    /// smallest: the tracked reset measured 1.0x and a whole-table copy per frame 2.7x (M-series).
    let textResetGrowth: Double
    /// The most a mid-motion paint may cost over a resolved frame of the same document: it replays
    /// the frame's walk, so it costs about a frame; the factor is `textResetGrowth`'s.
    let paintCostOverFrame: Double
    let retainedFrameResidentByteGrowth: Int64
  }

  private struct Report: Codable {
    let schemaVersion: Int
    let sourceRevision: String
    let iterations: Int
    let frames: Int
    let budgets: Budgets
    let fixtures: [FixtureReport]
    let syntheticFixtures: [FixtureReport]
    let scenarios: Scenarios
    let overBudget: [String]
    let passed: Bool
  }

  private static let iterations = 9
  private static let frames = 120
  /// The display rate the benchmarks step their animation clock at.
  private static let framesPerSecond: TimeInterval = 60
  private static let feedCardCount = 20
  /// How far a cost may grow over the one it is judged against before it counts as a regression.
  private static let costGrowthFactor: Double = 2
  private static let budgets = Budgets(
    decodeMilliseconds: 50,
    firstFrameMilliseconds: 50,
    // 8ms keeps a 120-frame second inside half a frame budget on a 60Hz host before any drawing.
    steadyFrameMilliseconds: 8,
    replacementMilliseconds: 100,
    textResetGrowth: costGrowthFactor,
    paintCostOverFrame: costGrowthFactor,
    retainedFrameResidentByteGrowth: 16 * 1024 * 1024)

  static let outputPath =
    ProcessInfo.processInfo.environment["RC_NATIVE_CORE_BENCHMARK_OUTPUT"]

  @Test(
    .enabled(
      if: NativeSwiftBenchmark.outputPath != nil,
      "set RC_NATIVE_CORE_BENCHMARK_OUTPUT, or run scripts/measure-native-swift-core.sh"))
  func coreBenchmark() throws {
    let output = try #require(Self.outputPath)

    var fixtures: [FixtureReport] = []
    for name in NativeTestFixtures.comparativeDocuments {
      let url = try NativeTestFixtures.url(name)
      fixtures.append(
        try Self.measure(
          id: url.deletingPathExtension().lastPathComponent,
          data: try Data(contentsOf: url)))
    }

    let denseCardData = Self.makeDenseFeedCard()
    let denseCardReport = try Self.measure(id: "synthetic-dense-feed-card", data: denseCardData)
    let syntheticFixtures = [denseCardReport]

    let scenarios = Scenarios(
      feedArrival: try Self.measureFeedArrival(
        id: "synthetic-dense-feed-card", data: denseCardData, cardCount: Self.feedCardCount),
      hostValueSingle: try Self.measureHostValueUpdates(
        id: "synthetic-dense-feed-card", data: denseCardData, mutationsPerUpdate: 1),
      hostValueBurst: try Self.measureHostValueUpdates(
        id: "synthetic-dense-feed-card", data: denseCardData, mutationsPerUpdate: 10),
      staticWallClockReuse: try Self.measureStaticWallClockReuse(
        id: "synthetic-dense-feed-card", data: denseCardData),
      resolutionCost: try Self.measureResolutionCost(),
      textReset: try Self.measureTextReset(),
      paintCost: try Self.measurePaintCost())

    var overBudget: [String] = []
    for fixture in fixtures + syntheticFixtures {
      func check(_ metric: String, _ value: Double, _ budget: Double) {
        if value > budget { overBudget.append("\(fixture.id).\(metric)=\(value) > \(budget)") }
      }
      let budgets = Self.budgets
      check("decode", fixture.medianDecodeMilliseconds, budgets.decodeMilliseconds)
      check("firstFrame", fixture.medianFirstFrameMilliseconds, budgets.firstFrameMilliseconds)
      check("steadyFrame", fixture.medianSteadyFrameMilliseconds, budgets.steadyFrameMilliseconds)
      check("replacement", fixture.medianReplacementMilliseconds, budgets.replacementMilliseconds)
      if fixture.retainedFrameResidentByteGrowth > budgets.retainedFrameResidentByteGrowth {
        overBudget.append(
          "\(fixture.id).retainedFrameResidentByteGrowth="
            + "\(fixture.retainedFrameResidentByteGrowth)")
      }
    }

    if let smallest = scenarios.textReset.first, let largest = scenarios.textReset.last {
      let growth = largest.medianFrameMilliseconds / smallest.medianFrameMilliseconds
      if growth > Self.budgets.textResetGrowth {
        overBudget.append(
          "textReset n=\(largest.textCount) / n=\(smallest.textCount)=\(growth) "
            + "> \(Self.budgets.textResetGrowth)")
      }
    }

    for cost in scenarios.paintCost {
      let paintOverFrame = cost.medianPaintMilliseconds / cost.medianFrameMilliseconds
      if paintOverFrame > Self.budgets.paintCostOverFrame {
        overBudget.append(
          "paintCost n=\(cost.unrelatedValueCount): paint/frame=\(paintOverFrame) "
            + "> \(Self.budgets.paintCostOverFrame)")
      }
    }

    let report = Report(
      // 2: `scenarios.resolutionCost` added. 3: `scenarios.textReset` added.
      // 4: `budgets.textResetGrowth` added. 5: `scenarios.paintCost` added.
      // 6: `scenarios.paintCost` frame medians and `budgets.paintCostOverFrame` added.
      schemaVersion: 6,
      sourceRevision: ProcessInfo.processInfo.environment["RC_SOURCE_REVISION"] ?? "unknown",
      iterations: Self.iterations,
      frames: Self.frames,
      budgets: Self.budgets,
      fixtures: fixtures,
      syntheticFixtures: syntheticFixtures,
      scenarios: scenarios,
      overBudget: overBudget,
      passed: overBudget.isEmpty)

    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try encoder.encode(report).write(to: URL(fileURLWithPath: output), options: .atomic)

    for fixture in fixtures + syntheticFixtures {
      print(
        String(
          format:
            "%@ (%d nodes): decode %.3fms, first frame %.3fms, steady frame %.4fms, replace %.3fms",
          fixture.id, fixture.nodeCount, fixture.medianDecodeMilliseconds,
          fixture.medianFirstFrameMilliseconds, fixture.medianSteadyFrameMilliseconds,
          fixture.medianReplacementMilliseconds))
    }
    print(
      String(
        format:
          "scenarios: feed(%d)=%.3fms (%.3fms/card), hostSingle=%.4fms, hostBurst(10)=%.4fms, staticWallClock=%.4fms",
        scenarios.feedArrival.cardCount, scenarios.feedArrival.medianTotalMilliseconds,
        scenarios.feedArrival.medianPerCardMilliseconds,
        scenarios.hostValueSingle.medianMilliseconds,
        scenarios.hostValueBurst.medianMilliseconds,
        scenarios.staticWallClockReuse.medianFrameMilliseconds))
    for cost in scenarios.resolutionCost {
      print(
        String(
          format: "resolution %@ n=%d: %.4fms/frame", cost.shape.rawValue, cost.size,
          cost.medianFrameMilliseconds))
    }
    for cost in scenarios.textReset {
      print(
        String(
          format: "text reset n=%d: %.4fms/frame", cost.textCount, cost.medianFrameMilliseconds))
    }
    for cost in scenarios.paintCost {
      print(
        String(
          format: "mid-motion paint, %d unrelated values: %.4fms/paint, %.4fms/frame",
          cost.unrelatedValueCount, cost.medianPaintMilliseconds, cost.medianFrameMilliseconds))
    }
    #expect(
      report.passed,
      "native Swift core benchmark over budget:\n  \(overBudget.joined(separator: "\n  "))")
    print("native Swift core benchmark: \(output)")
  }

  private static func measure(id: String, data: Data) throws -> FixtureReport {
    var decodeSamples: [Double] = []
    var firstFrameSamples: [Double] = []
    var replacementSamples: [Double] = []

    for _ in 0..<iterations {
      var started = ProcessInfo.processInfo.systemUptime
      let session = try NativeSwiftDocumentSession.open(data: data)
      decodeSamples.append(milliseconds(since: started))

      started = ProcessInfo.processInfo.systemUptime
      _ = try session.snapshot()
      firstFrameSamples.append(milliseconds(since: started))

      // Document replacement: a host that swaps documents pays decode plus first frame every time,
      // and must not retain the previous session to do it.
      started = ProcessInfo.processInfo.systemUptime
      _ = try NativeSwiftDocumentSession.open(data: data).snapshot()
      replacementSamples.append(milliseconds(since: started))
    }

    // Steady state: one retained session resolving a second of animation frames.
    let session = try NativeSwiftDocumentSession.open(data: data)
    let snapshot = try session.snapshot()
    var steadySamples: [Double] = []
    let residentBefore = residentBytes()
    for frame in 0..<frames {
      let started = ProcessInfo.processInfo.systemUptime
      _ = try session.snapshot(timeSeconds: TimeInterval(frame) / Self.framesPerSecond)
      steadySamples.append(milliseconds(since: started))
    }
    let residentAfter = residentBytes()

    var nodes = 0
    var commands = 0
    count(snapshot.root, nodes: &nodes, commands: &commands)

    return FixtureReport(
      id: id,
      bytes: data.count,
      nodeCount: nodes,
      drawCommandCount: commands,
      medianDecodeMilliseconds: median(decodeSamples),
      medianFirstFrameMilliseconds: median(firstFrameSamples),
      medianSteadyFrameMilliseconds: median(steadySamples),
      medianReplacementMilliseconds: median(replacementSamples),
      retainedFrameResidentByteGrowth: Int64(residentAfter) - Int64(residentBefore))
  }

  private static func measureFeedArrival(
    id: String, data: Data, cardCount: Int
  ) throws -> FeedArrivalReport {
    var totals: [Double] = []
    for _ in 0..<iterations {
      let started = ProcessInfo.processInfo.systemUptime
      for card in 0..<cardCount {
        let session = try NativeSwiftDocumentSession.open(data: data)
        _ = session.setString("Session \(card)", for: "USER:title_0")
        _ = session.setFloat(Float(card % 5) * 20, for: "USER:metric_0")
        _ = try session.snapshot()
      }
      totals.append(milliseconds(since: started))
    }
    let total = median(totals)
    return FeedArrivalReport(
      fixture: id,
      cardCount: cardCount,
      iterations: iterations,
      medianTotalMilliseconds: total,
      medianPerCardMilliseconds: total / Double(max(cardCount, 1)))
  }

  private static func measureHostValueUpdates(
    id: String, data: Data, mutationsPerUpdate: Int
  ) throws -> HostValueUpdateReport {
    let session = try NativeSwiftDocumentSession.open(data: data)
    _ = try session.snapshot()
    var samples: [Double] = []
    let updateIterations = 30
    for step in 0..<updateIterations {
      let started = ProcessInfo.processInfo.systemUptime
      for slot in 0..<mutationsPerUpdate {
        if slot % 2 == 0 {
          let index = (slot / 2) % 5
          _ = session.setString("Updated \(step)-\(slot)", for: "USER:title_\(index)")
        } else {
          let index = (slot / 2) % 5
          _ = session.setFloat(Float((step + slot) % 100), for: "USER:metric_\(index)")
        }
      }
      _ = try session.snapshot(timeSeconds: TimeInterval(step) / Self.framesPerSecond)
      samples.append(milliseconds(since: started))
    }
    return HostValueUpdateReport(
      fixture: id,
      mutationsPerUpdate: mutationsPerUpdate,
      iterations: updateIterations,
      medianMilliseconds: median(samples))
  }

  private static func measureStaticWallClockReuse(
    id: String, data: Data
  ) throws -> StaticWallClockReport {
    let session = try NativeSwiftDocumentSession.open(data: data)
    let wallClock = NativeSwiftWallClock(
      epochMillis: 1_700_000_000_000, offsetSeconds: 0, timeZone: TimeZone(secondsFromGMT: 0)!)
    _ = try session.snapshot(timeSeconds: 0, wallClock: wallClock)
    var samples: [Double] = []
    let sampleFrames = 60
    for frame in 0..<sampleFrames {
      let started = ProcessInfo.processInfo.systemUptime
      _ = try session.snapshot(
        timeSeconds: TimeInterval(frame) / Self.framesPerSecond, wallClock: wallClock)
      samples.append(milliseconds(since: started))
    }
    return StaticWallClockReport(
      fixture: id,
      frames: sampleFrames,
      medianFrameMilliseconds: median(samples))
  }

  /// Each shape at each size: one session, `frames` snapshots, the median after the warm-up.
  /// O(shapes x sizes x frames x n) resolution work, about 0.25 s in release.
  private static func measureResolutionCost() throws -> [ResolutionCostReport] {
    let cases = NativeSwiftResolutionCostDocument.Shape.allCases.flatMap { shape in
      resolutionCostSizes.map { size in (shape, size) }
    }
    return try cases.map { shape, size in
      let session = try NativeSwiftDocumentSession.open(
        data: NativeSwiftResolutionCostDocument.make(shape: shape, size: size))
      let timed = Array(try frameMilliseconds(session).dropFirst(resolutionWarmUpFrames))
      return ResolutionCostReport(
        shape: shape, size: size, sampledFrames: timed.count,
        medianFrameMilliseconds: median(timed))
    }
  }

  /// Each of `textResetTextCounts` texts with a host write to one: `frames` snapshots, the median
  /// after the warm-up. O(frames x the texts written per frame) with the tracked reset.
  private static func measureTextReset() throws -> [TextResetCostReport] {
    try textResetTextCounts.map { textCount in
      let session = try NativeSwiftDocumentSession.open(
        data: NativeSwiftResolutionCostDocument.makeTexts(count: textCount))
      try #require(
        session.setString(textResetHostText, for: NativeSwiftResolutionCostDocument.hostTextName))
      let timed = Array(try frameMilliseconds(session).dropFirst(resolutionWarmUpFrames))
      return TextResetCostReport(
        textCount: textCount, sampledFrames: timed.count, medianFrameMilliseconds: median(timed))
    }
  }

  /// Per `paintCostUnrelatedValueCounts`: the medians of `frames` resolved frames, then of as many
  /// shown-width paints, of a canvas beside that many values it does not read; O(frames x n), as a
  /// paint replays the frame.
  private static func measurePaintCost() throws -> [PaintCostReport] {
    typealias Spec = SizeAnimationPaintSpec
    return try paintCostUnrelatedValueCounts.map { unrelatedValueCount in
      let frames = try Spec.laidOutSession(
        values: { document in
          for offset in 0..<unrelatedValueCount {
            document.floatExpression(
              paintCostFirstUnrelatedID + offset, [.literal(Float(offset)), .literal(1), .add])
          }
        },
        canvas: { $0.drawRect(widthFrom: Spec.widthID) })
      let laidOutBox = Spec.box(width: Spec.laidOutWidth)
      let frameMilliseconds = try (1...Self.frames).map { frame in
        // Visibility animations turned the other way each frame, untimed, so each frame resolves
        // instead of reusing the still document's snapshot; the document plays none.
        frames.session.setVisibilityAnimationsEnabled(frame.isMultiple(of: 2))
        let started = ProcessInfo.processInfo.systemUptime
        _ = try frames.session.snapshot(
          timeSeconds: TimeInterval(frame) / Self.framesPerSecond, measuredComponents: laidOutBox)
        return milliseconds(since: started)
      }
      let shownBox = Spec.box(width: Spec.shownWidth)
      let paintMilliseconds = try (0..<Self.frames).map { _ in
        let started = ProcessInfo.processInfo.systemUptime
        let painted = try frames.session.paintCommands(shownComponents: shownBox)
        let elapsed = milliseconds(since: started)
        try #require(painted[Spec.canvasID] != nil)
        return elapsed
      }
      let timed = Array(paintMilliseconds.dropFirst(resolutionWarmUpFrames))
      return PaintCostReport(
        unrelatedValueCount: unrelatedValueCount, sampledPaints: timed.count,
        medianPaintMilliseconds: median(timed),
        medianFrameMilliseconds: median(Array(frameMilliseconds.dropFirst(resolutionWarmUpFrames))))
    }
  }

  /// How long each of `frames` consecutive 60 fps snapshots of `session` takes, in milliseconds.
  private static func frameMilliseconds(_ session: NativeSwiftDocumentSession) throws -> [Double] {
    try (0..<frames).map { frame in
      let started = ProcessInfo.processInfo.systemUptime
      _ = try session.snapshot(timeSeconds: TimeInterval(frame) / Self.framesPerSecond)
      return milliseconds(since: started)
    }
  }

  /// A realistic ~65-node feed card with 5 named strings, 5 named floats, float expressions,
  /// nested rows/columns, rounded backgrounds, and text labels — matching the density of real
  /// conference/catalog feed cards rather than the tiny 5–15 node comparative fixtures.
  private static func makeDenseFeedCard() -> Data {
    let writer = Writer()
    writer.header(width: 360, height: 180)
    // 5 named string variables + 5 named float variables + 5 derived float expressions.
    for index in 0..<5 {
      let textID = 100 + index
      writer.text(id: textID, "Session Title \(index)")
      writer.namedVariable(
        id: textID, type: NativeSwiftNamedVariableType.string, name: "USER:title_\(index)")
      let floatID = 200 + index
      writer.u8(NativeSwiftWireOpcode.dataFloat).int(floatID).float(Float(16 + index * 10))
      writer.namedVariable(
        id: floatID, type: NativeSwiftNamedVariableType.float, name: "USER:metric_\(index)")
      // Derived width expression: 80 + metric * 2
      let exprID = 300 + index
      writer.u8(NativeSwiftWireOpcode.animatedFloat).int(exprID).int(5)
        .int(Writer.literal(80))
        .int(Writer.nanReference(floatID))
        .int(Writer.literal(2))
        .int(Writer.floatOperator(NativeSwiftFloatOperator.mul))
        .int(Writer.floatOperator(NativeSwiftFloatOperator.add))
    }

    writer.u8(NativeSwiftWireOpcode.layoutRoot).int(1)
    writer.u8(NativeSwiftWireOpcode.layoutColumn).int(10).int(-1).int(1).int(1).float(6)
    writer.u8(NativeSwiftWireOpcode.modifierPadding).float(12).float(12).float(12).float(12)
    writer.u8(NativeSwiftWireOpcode.modifierRoundedClipRect).float(12).float(12).float(12).float(12)
    writer.u8(NativeSwiftWireOpcode.modifierBackground)
      .float(0).float(0).float(0).float(0)
      .float(0.14).float(0.15).float(0.18).float(1)
      .int(0)
    var nextComponentID = 20
    writer.u8(NativeSwiftWireOpcode.layoutContent).int(nextComponentID)
    nextComponentID += 1

    for row in 0..<5 {
      writer.u8(NativeSwiftWireOpcode.layoutRow).int(nextComponentID).int(-1).int(1).int(2).float(8)
      nextComponentID += 1
      writer.u8(NativeSwiftWireOpcode.modifierPadding).float(4).float(4).float(4).float(4)
      writer.u8(NativeSwiftWireOpcode.layoutContent).int(nextComponentID)
      nextComponentID += 1

      // Badge box with derived width
      writer.u8(NativeSwiftWireOpcode.layoutBox).int(nextComponentID).int(-1).int(2).int(2)
      nextComponentID += 1
      writer.u8(NativeSwiftWireOpcode.modifierWidth).int(NativeSwiftDimensionType.exact)
        .int(Writer.nanReference(300 + row))
      writer.u8(NativeSwiftWireOpcode.modifierHeight).int(NativeSwiftDimensionType.exact).float(24)
      writer.u8(NativeSwiftWireOpcode.modifierBackground)
        .float(0).float(0).float(0).float(0)
        .float(0.22).float(0.45).float(0.85).float(1)
        .int(0)
      writer.u8(NativeSwiftWireOpcode.layoutContent).int(nextComponentID)
      nextComponentID += 1
      writer.textLayout(id: nextComponentID, textID: 100 + row, color: 0xFFFF_FFFF, size: 12)
      nextComponentID += 1
      writer.u8(NativeSwiftWireOpcode.containerEnd)  // box content
      writer.u8(NativeSwiftWireOpcode.containerEnd)  // box

      // Two text columns per row
      writer.u8(NativeSwiftWireOpcode.layoutColumn).int(nextComponentID).int(-1).int(1).int(1)
        .float(2)
      nextComponentID += 1
      writer.u8(NativeSwiftWireOpcode.layoutContent).int(nextComponentID)
      nextComponentID += 1
      writer.textLayout(id: nextComponentID, textID: 100 + row, color: 0xFFFF_FFFF, size: 15)
      nextComponentID += 1
      writer.textLayout(
        id: nextComponentID, textID: 100 + ((row + 1) % 5), color: 0xFFB0_B6C4, size: 12)
      nextComponentID += 1
      writer.u8(NativeSwiftWireOpcode.containerEnd)  // column content
      writer.u8(NativeSwiftWireOpcode.containerEnd)  // column

      writer.u8(NativeSwiftWireOpcode.containerEnd)  // row content
      writer.u8(NativeSwiftWireOpcode.containerEnd)  // row
    }

    writer.u8(NativeSwiftWireOpcode.containerEnd)  // root column content
    writer.u8(NativeSwiftWireOpcode.containerEnd)  // root column
    writer.u8(NativeSwiftWireOpcode.containerEnd)  // root
    return writer.data
  }

  private static func count(
    _ node: NativeSwiftNodeSnapshot, nodes: inout Int, commands: inout Int
  ) {
    nodes += 1
    commands += node.commands.count
    for child in node.children { count(child, nodes: &nodes, commands: &commands) }
  }

  private static func milliseconds(since start: TimeInterval) -> Double {
    (ProcessInfo.processInfo.systemUptime - start) * 1000
  }

  private static func median(_ samples: [Double]) -> Double {
    guard !samples.isEmpty else { return 0 }
    let sorted = samples.sorted()
    return sorted[sorted.count / 2]
  }

  private static func residentBytes() -> UInt64 {
    #if canImport(Darwin)
      var information = task_vm_info_data_t()
      var count = mach_msg_type_number_t(
        MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
      let result = withUnsafeMutablePointer(to: &information) { pointer in
        pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
          task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
        }
      }
      return result == KERN_SUCCESS ? UInt64(information.phys_footprint) : 0
    #else
      return 0
    #endif
  }
}
