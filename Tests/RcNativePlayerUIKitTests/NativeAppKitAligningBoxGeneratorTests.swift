#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore

  private struct RandomBoxDocument {
    private static let deepestLevel = 3
    /// One child is the common case: only such a box has no view.
    private static let childCounts = [1, 1, 1, 1, 2, 3]
    // Each modifier is drawn as one chance in this many.
    private static let commonOdds = 3
    private static let rareOdds = 10
    private var random: SplitMix64
    private var nextComponentID = 10

    init(seed: UInt64) { random = SplitMix64(seed: seed) }

    /// The first change widens every bound box, the last hides what reads the visibility.
    mutating func document() -> WrapperDocument {
      let root = container(level: 0)
      var document = WrapperScene.document(
        [root],
        write: .float(variable: WrapperVariables.width, newValue: WrapperScene.parentSide),
        back: WrapperScene.hiding.0,
        measureVersion: Bool.random(using: &random)
          ? NativeSwiftMeasureVersion.enforceConstraints : NativeSwiftMeasureVersion.compositional)
      document.integers[WrapperVariables.stateIndex] = Int.random(in: 0...1, using: &random)
      return document
    }

    private mutating func chance(_ outOf: Int) -> Bool {
      Int.random(in: 0..<outOf, using: &random) == 0
    }

    /// Never on the first container, so that most documents have a box without a view.
    private mutating func rarely(_ level: Int) -> Bool {
      level > 0 && chance(Self.rareOdds)
    }

    private mutating func one<Choice>(of choices: [Choice]) -> Choice {
      choices[Int.random(in: choices.indices, using: &random)]
    }

    private mutating func newID() -> Int {
      defer { nextComponentID += 1 }
      return nextComponentID
    }

    private mutating func item(level: Int) -> WrapperItem {
      guard level < Self.deepestLevel else { return leaf() }
      // A wrapper has no view of its own unless it has a padding.
      if chance(Self.rareOdds) {
        let modifiers: [WrapperModifier] = chance(Self.commonOdds) ? [.padding(0)] : []
        return .content(wrapperID: newID(), modifiers, items(level: level))
      }
      return chance(Self.commonOdds) ? leaf() : container(level: level)
    }

    private mutating func items(level: Int) -> [WrapperItem] {
      let count = one(of: Self.childCounts)
      return (0..<count).map { _ in item(level: level + 1) }
    }

    /// Mostly a box that only aligns.
    private mutating func container(level: Int) -> WrapperItem {
      let componentID = newID()
      let alignment = one(of: BoxAlignment.all)
      let box = WrapperKind.alignedBox(alignment)
      // Mostly boxes, beside each kind of container that places, chooses or hides one. The first
      // one places its children.
      let placing = [box, box, box, box, box, box, .row, .column]
      let kind = one(of: level == 0 ? placing : placing + [.flow, .fitBox, .state])
      var modifiers = sizing()
      if chance(Self.commonOdds) { modifiers.append(.padding(WrapperScene.inset)) }
      if rarely(level) { modifiers.append(.background(one(of: WrapperColor.allCases))) }
      if rarely(level) { modifiers.append(.click(action: componentID)) }
      if rarely(level) {
        modifiers.append(.semantics(mode: NativeSwiftAccessibilityMode.set))
      }
      if rarely(level) { modifiers.append(.clipRect) }
      if rarely(level) { modifiers.append(.horizontalScroll) }
      // Never starts, so that both players show the same moment.
      if rarely(level) {
        modifiers.append(
          .marquee(velocity: 1, initialDelayMillis: HiddenLabelTimes.longerThanAnyTest))
      }
      return .node(kind, componentID: componentID, modifiers, items(level: level))
    }

    private mutating func sizing() -> [WrapperModifier] {
      let side = one(of: [WrapperScene.childSide, WrapperScene.parentSide])
      return one(of: [
        [], [.size(width: side, height: side)],
        [.operation(.fillWidth)], [.operation(.fillWidth), .operation(.fillHeight)],
        [.operation(.weightWidth)],
        [.boundWidth(variable: WrapperVariables.width, height: side)],
        [.operation(.limits(minimum: WrapperScene.inset, maximum: side))],
      ])
    }

    private mutating func leaf() -> WrapperItem {
      let componentID = newID()
      let size = BoxScene.size(BoxScene.childSize)
      let hidden = WrapperModifier.visibility(variable: WrapperVariables.firstVisibility)
      let changes = chance(Self.commonOdds) ? [hidden] : []
      return switch Int.random(in: 0...3, using: &random) {
      case 0: .node(.text, componentID: componentID, changes)
      case 1: .node(.image, componentID: componentID, [size] + changes)
      // Rare: no box around an input goes without its view.
      case 2 where chance(Self.rareOdds):
        .node(.textInput, componentID: componentID, [size] + changes)
      default:
        BoxScene.painted(
          componentID, one(of: WrapperColor.allCases), size: BoxScene.childSize,
          movedBy: chance(Self.commonOdds)
            ? CGPoint(x: BoxScene.childSize.width, y: BoxScene.childSize.height) : .zero,
          changes)
      }
    }
  }

  /// Seeded random documents behave as the ones whose every box keeps its view.
  @MainActor @Suite(RemovesWrapperPlayers()) struct NativeAppKitAligningBoxGeneratorTests {
    private static let documentsPerBatch: UInt64 = 8
    /// Batches run as separate cases, 64 documents in all: one takes more than half a second.
    private nonisolated static let batchCount = 8

    @Test(arguments: 0..<batchCount)
    func aRandomDocumentBehavesAsWithEveryBoxKept(batch: Int) throws {
      let firstSeed = UInt64(batch) * Self.documentsPerBatch
      let coarseGrid = 20
      let wider = CGSize(width: WrapperDocument.side * 3 / 2, height: WrapperDocument.side)
      for seed in firstSeed..<(firstSeed + Self.documentsPerBatch) {
        var random = RandomBoxDocument(seed: seed)
        let twins = try BoxTwins(random.document(), gridStep: coarseGrid)

        try twins.expectSame("seed \(seed), opened")
        try twins.expectSame(after: "seed \(seed), written") {
          try $0.press(component: WrapperScene.toggle)
        }
        try twins.expectSame(after: "seed \(seed), wider") { $0.resizeWithoutAFrame(wider) }
        try twins.expectSame(after: "seed \(seed), hidden") {
          try $0.press(component: WrapperScene.restore)
        }
      }
    }

    /// The list was recorded when the decoder still chose these boxes (commit 3c0060449).
    @Test func theSameComponentsHaveNoViewAsRecorded() throws {
      let documentCount = Self.documentsPerBatch * UInt64(Self.batchCount)

      for seed in 0..<documentCount {
        var random = RandomBoxDocument(seed: seed)
        let document = random.document()
        let player = try WrapperPlayer(document)
        let leftOut = document.componentIDs.filter { player.viewCount(of: $0) == 0 }

        #expect(leftOut == LeftOutComponents.recorded[Int(seed)], "seed \(seed)")
      }
    }

    /// The comparison above says something only about documents with such boxes.
    @Test func mostRandomDocumentsHaveABoxWithoutAView() throws {
      let documentCount = Self.documentsPerBatch * UInt64(Self.batchCount)

      let withBoxes = try (0..<documentCount).filter { seed in
        var random = RandomBoxDocument(seed: seed)
        let document = random.document()
        let player = try WrapperPlayer(document)
        // The box around the buttons never has a view.
        return document.componentIDs.filter { player.viewCount(of: $0) == 0 }.count > 1
      }

      #expect(withBoxes.count > Int(documentCount) / 2, "\(withBoxes.count) of \(documentCount)")
    }
  }
#endif
