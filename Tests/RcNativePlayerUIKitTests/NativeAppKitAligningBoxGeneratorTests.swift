#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore

  private struct RandomBoxDocument {
    private static let deepestLevel = 3
    /// One child is the common case: only such a box has no view.
    private static let childCounts = [1, 1, 2, 3]
    // Each modifier is drawn as one chance in this many.
    private static let commonOdds = 3
    private static let rareOdds = 10
    private var random: SplitMix64
    private var nextComponentID = 10

    init(seed: UInt64) { random = SplitMix64(seed: seed) }

    /// The first change widens every bound box, the last hides what reads the visibility.
    mutating func document() -> WrapperDocument {
      let root = container(level: 0)
      return WrapperScene.document(
        [root],
        write: .float(variable: WrapperVariables.width, newValue: WrapperScene.parentSide),
        back: WrapperScene.hiding.0,
        measureVersion: Bool.random(using: &random)
          ? NativeSwiftMeasureVersion.enforceConstraints : NativeSwiftMeasureVersion.compositional)
    }

    private mutating func chance(_ outOf: Int) -> Bool {
      Int.random(in: 0..<outOf, using: &random) == 0
    }

    private mutating func one<Choice>(of choices: [Choice]) -> Choice {
      choices[Int.random(in: choices.indices, using: &random)]
    }

    private mutating func newID() -> Int {
      defer { nextComponentID += 1 }
      return nextComponentID
    }

    private mutating func item(level: Int) -> WrapperItem {
      level < Self.deepestLevel && !chance(Self.commonOdds)
        ? container(level: level) : leaf()
    }

    /// Mostly a box that only aligns.
    private mutating func container(level: Int) -> WrapperItem {
      let componentID = newID()
      let alignment = one(of: BoxAlignment.all)
      let box = WrapperKind.alignedBox(alignment)
      let kind = one(of: [box, box, box, .row, .column])
      var modifiers = sizing()
      if chance(Self.commonOdds) { modifiers.append(.padding(WrapperScene.inset)) }
      if chance(Self.rareOdds) { modifiers.append(.background(one(of: WrapperColor.allCases))) }
      if chance(Self.rareOdds) { modifiers.append(.click(action: componentID)) }
      if chance(Self.rareOdds) {
        modifiers.append(.semantics(mode: NativeSwiftAccessibilityMode.set))
      }
      if chance(Self.rareOdds) { modifiers.append(.clipRect) }
      let count = one(of: Self.childCounts)
      return .node(
        kind, componentID: componentID, modifiers, (0..<count).map { _ in item(level: level + 1) })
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
      case 2: .node(.textInput, componentID: componentID, [size] + changes)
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

    /// The comparison above says something only about documents with such boxes.
    @Test func mostRandomDocumentsHaveABoxWithoutAView() {
      let documentCount = Self.documentsPerBatch * UInt64(Self.batchCount)

      let withBoxes = (0..<documentCount).filter { seed in
        var random = RandomBoxDocument(seed: seed)
        // The box around the buttons is one too.
        return random.document().leftOutBoxIDs.count > 1
      }

      #expect(withBoxes.count > Int(documentCount) / 2)
    }
  }
#endif
