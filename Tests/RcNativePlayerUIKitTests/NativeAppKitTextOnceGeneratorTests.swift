#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore

  /// Random lines of texts and random steps, the same for a seed in each run. Autosized texts have
  /// `NativeAppKitTextOnceResizeTests`.
  private struct RandomTextDocument {
    /// A marquee is drawn as one chance in this many.
    private static let marqueeOdds = 8
    private static let mostLines = 4
    private static let sizes: [Float] = [9, 16, 23]
    private static let weights: [Float] = [300, 400, 700]
    private static let families = [TextOnceValues.systemFamily, "serif", "monospace"]
    private static let fixedWidths: [Float] = [25, 70, 120, 210]
    private static let opacities: [Float] = [0.3, 0.6, 1]
    private static let counters: [Float] = [1, 2, 8]
    private static let widths = 0...300
    private var random: SplitMix64

    init(seed: UInt64) { random = SplitMix64(seed: seed) }

    mutating func document() -> TextOnceDocument {
      let lineCount = random.int(in: 1...Self.mostLines)
      return TextOnceDocument(
        words(), lines: (0..<lineCount).map { _ in line() },
        measureVersion: random.element(of: [
          NativeSwiftMeasureVersion.enforceConstraints, NativeSwiftMeasureVersion.compositional,
        ]),
        changes: changes())
    }

    private mutating func words() -> String { random.element(of: TextOnceWords.allCases).rawValue }

    private mutating func line() -> TextOnceLine {
      var line = TextOnceLine(
        ownWords: random.element(of: [nil, words()]),
        limit: random.element(of: TextOnceLine.limits),
        overflow: random.element(of: TextOnceLine.overflows),
        container: random.element(of: TextOnceLine.Container.allCases),
        room: random.element(of: TextOnceLine.Room.allCases),
        neighbour: random.element(of: [.box, .counter]))
      if random.int(in: 1...Self.marqueeOdds) == 1 { line.marquee = .waiting }
      return line
    }

    /// One of each kind, and a second text.
    private mutating func changes() -> [TextOnceChange] {
      [
        .words(words()), .words(words()), .size(random.element(of: Self.sizes)),
        .weight(random.element(of: Self.weights)), .family(random.element(of: Self.families)),
        .fixedWidth(random.element(of: Self.fixedWidths)),
        .opacity(random.element(of: Self.opacities)), .counter(random.element(of: Self.counters)),
      ]
    }

    enum Step {
      case resize(Int)
      case press(Int)
    }

    mutating func step(in document: TextOnceDocument) -> Step {
      let isResize = random.int(in: 0...1) == 0
      return isResize
        ? .resize(random.int(in: Self.widths))
        : .press(random.int(in: 0...document.changes.count - 1))
    }

    mutating func width() -> CGFloat { CGFloat(random.int(in: Self.widths)) }
  }

  /// Random texts are, after each of their random steps, as in a player opened anew.
  @MainActor @Suite(RemovesWrapperPlayers()) struct NativeAppKitTextOnceGeneratorTests {
    private static let documentsPerBatch: UInt64 = 25
    /// Batches run as separate cases, 200 documents in all.
    private nonisolated static let batchCount = 8
    private static let stepCount = 8

    @Test(arguments: 0..<batchCount)
    func aRandomDocumentIsAfterEachStepAsInANewPlayer(batch: Int) throws {
      let firstSeed = UInt64(batch) * Self.documentsPerBatch
      for seed in firstSeed..<(firstSeed + Self.documentsPerBatch) {
        var random = RandomTextDocument(seed: seed)
        let document = random.document()
        let player = try TextOncePlayer(document, width: random.width())
        defer { player.view.removeFromSuperview() }

        for number in 1...Self.stepCount {
          let step = random.step(in: document)
          switch step {
          case .resize(let width): player.resize(width: CGFloat(width))
          case .press(let change): try player.press(change)
          }

          try player.expectAsOpenedAnew("seed \(seed), step \(number): \(step)")
        }
      }
    }
  }
#endif
