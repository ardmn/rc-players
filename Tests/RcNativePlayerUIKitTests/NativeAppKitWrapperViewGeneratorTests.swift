#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore

  /// The shared SplitMix64 as the standard library's source, so a seed is the same document each run.
  extension SplitMix64: RandomNumberGenerator {}

  private struct RandomDocument {
    private static let deepestLevel = 2
    // Each modifier or item is drawn as one chance in this many.
    private static let commonModifierOdds = 3
    private static let rareModifierOdds = 8
    private static let wrapperModifierOdds = 10
    private static let nestedWrapperOdds = 4
    private static let secondWrapperOdds = 6
    private static let componentBesideWrapperOdds = 8
    private static let mostComponentsInAWrapper = 3
    private static let componentPadding: Float = 4
    private var random: SplitMix64
    private var nextComponentID = 10
    private var nextWrapperID = 300

    init(seed: UInt64) { random = SplitMix64(seed: seed) }

    mutating func document() -> WrapperDocument {
      let root = component(level: 0)
      // The first update moves every bound offset from 0, the second hides what reads visibility.
      return WrapperScene.document(
        [root], write: .float(variable: WrapperVariables.offsetX, newValue: WrapperScene.inset),
        back: WrapperScene.hiding.0,
        measureVersion: Bool.random(using: &random)
          ? NativeSwiftMeasureVersion.enforceConstraints : NativeSwiftMeasureVersion.compositional)
    }

    private mutating func chance(_ outOf: Int) -> Bool {
      Int.random(in: 0..<outOf, using: &random) == 0
    }

    private mutating func component(level: Int) -> WrapperItem {
      let componentID = nextComponentID
      nextComponentID += 1
      let sides: [Float] = [20, 40, 90]
      let side = sides.randomElement(using: &random) ?? sides[0]
      var modifiers: [WrapperModifier] = [.size(width: side, height: side)]
      if chance(Self.commonModifierOdds) { modifiers.append(.background(color())) }
      if chance(Self.commonModifierOdds) { modifiers.append(.click(action: componentID)) }
      if chance(Self.rareModifierOdds) {
        modifiers.append(.visibility(variable: WrapperVariables.firstVisibility))
      }
      if chance(Self.rareModifierOdds) { modifiers.append(.padding(Self.componentPadding)) }
      if chance(Self.rareModifierOdds) {
        modifiers.append(.semantics(mode: NativeSwiftAccessibilityMode.set))
      }
      guard level < Self.deepestLevel else {
        return .node(.box, componentID: componentID, modifiers + [.background(color())])
      }

      let kinds: [WrapperKind] = [
        .box, .row, .column, .flow, .collapsibleRow, .collapsibleColumn,
      ]
      let kind = kinds.randomElement(using: &random) ?? .box
      let items = content(level: level + 1)
      return .node(kind, componentID: componentID, modifiers, items)
    }

    /// Mostly one bare wrapper; sometimes nested, beside another, or with its own operation.
    private mutating func content(level: Int) -> [WrapperItem] {
      var items = [wrapper(level: level)]
      if chance(Self.secondWrapperOdds) { items.append(wrapper(level: level)) }
      if chance(Self.componentBesideWrapperOdds) { items.append(component(level: level)) }
      return items
    }

    private mutating func wrapper(level: Int) -> WrapperItem {
      let wrapperID = nextWrapperID
      nextWrapperID += 1
      var modifiers: [WrapperModifier] = []
      if chance(Self.wrapperModifierOdds) {
        modifiers.append(.boundOffsetX(variable: WrapperVariables.offsetX))
      }
      if chance(Self.wrapperModifierOdds) { modifiers.append(.background(.gray)) }
      if chance(Self.wrapperModifierOdds) {
        modifiers.append(.visibility(variable: WrapperVariables.firstVisibility))
      }
      if chance(Self.nestedWrapperOdds) {
        return .content(wrapperID: wrapperID, modifiers, [wrapper(level: level)])
      }
      let count = Int.random(in: 0...Self.mostComponentsInAWrapper, using: &random)
      return .content(
        wrapperID: wrapperID, modifiers, (0..<count).map { _ in component(level: level) })
    }

    private mutating func color() -> WrapperColor {
      WrapperColor.allCases.randomElement(using: &random) ?? .red
    }
  }

  /// Seeded random documents behave as the ones whose every wrapper keeps its view.
  ///
  /// This compares our player with itself, because AndroidX plays both documents alike (see
  /// `WrapperItem`). `NativeAppKitWrapperViewBehaviourTests` checks each part against AndroidX.
  @MainActor @Suite(RemovesWrapperPlayers()) struct NativeAppKitWrapperViewGeneratorTests {
    private static let documentsPerBatch: UInt64 = 25
    /// Batches run as separate cases, 200 documents in all.
    private nonisolated static let batchCount = 8

    @Test(arguments: 0..<batchCount)
    func aRandomDocumentBehavesAsWithEveryWrapperKept(batch: Int) throws {
      let firstSeed = UInt64(batch) * Self.documentsPerBatch
      for seed in firstSeed..<(firstSeed + Self.documentsPerBatch) {
        var random = RandomDocument(seed: seed)
        let coarseGrid = 20
        let twins = try WrapperTwins(random.document(), gridStep: coarseGrid)

        try twins.expectSame("seed \(seed), opened")
        try twins.both { try $0.press(component: WrapperScene.toggle) }
        try twins.expectSame("seed \(seed), first update")
        try twins.both { try $0.press(component: WrapperScene.restore) }

        try twins.expectSame("seed \(seed), second update")
      }
    }
  }
#endif
