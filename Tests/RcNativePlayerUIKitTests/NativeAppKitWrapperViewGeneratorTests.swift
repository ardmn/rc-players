#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore

  /// SplitMix64, so a failing seed is the same document on every run.
  private struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
      state &+= 0x9E37_79B9_7F4A_7C15
      var word = state
      word = (word ^ (word >> 30)) &* 0xBF58_476D_1CE4_E5B9
      word = (word ^ (word >> 27)) &* 0x94D0_49BB_1331_11EB
      return word ^ (word >> 31)
    }
  }

  private struct RandomDocument {
    private static let deepestLevel = 2
    private var random: SeededGenerator
    private var nextComponentID = 10
    private var nextWrapperID = 300

    init(seed: UInt64) { random = SeededGenerator(state: seed) }

    mutating func document() -> WrapperDocument {
      let root = component(level: 0)
      // The first update moves every bound offset from 0, the second hides what reads visibility.
      return WrapperScene.document(
        [root], write: .float(variable: WrapperVariables.offsetX, value: WrapperScene.inset),
        back: WrapperScene.hiding.0, measureVersion: Bool.random(using: &random) ? 4 : 5)
    }

    private mutating func chance(_ outOf: Int) -> Bool {
      Int.random(in: 0..<outOf, using: &random) == 0
    }

    private mutating func component(level: Int) -> WrapperItem {
      defer { nextComponentID += 1 }
      let id = nextComponentID
      let sides: [Float] = [20, 40, 90]
      let side = sides.randomElement(using: &random) ?? sides[0]
      var modifiers: [WrapperModifier] = [.size(width: side, height: side)]
      if chance(3) { modifiers.append(.background(color())) }
      if chance(3) { modifiers.append(.click(action: id)) }
      if chance(8) { modifiers.append(.visibility(variable: WrapperVariables.firstVisibility)) }
      if chance(8) { modifiers.append(.padding(4)) }
      if chance(8) { modifiers.append(.semantics(mode: NativeSwiftAccessibilityMode.set)) }
      guard level < Self.deepestLevel else {
        return .node(.box, id: id, modifiers + [.background(color())])
      }

      nextComponentID += 1
      let kinds: [WrapperKind] = [
        .box, .row, .column, .flow, .collapsibleRow, .collapsibleColumn,
      ]
      let kind = kinds.randomElement(using: &random) ?? .box
      let items = content(level: level + 1)
      return .node(kind, id: id, modifiers, items)
    }

    /// Mostly one bare wrapper; sometimes nested, beside another, or with its own operation.
    private mutating func content(level: Int) -> [WrapperItem] {
      var items = [wrapper(level: level)]
      if chance(6) { items.append(wrapper(level: level)) }
      if chance(8) { items.append(component(level: level)) }
      return items
    }

    private mutating func wrapper(level: Int) -> WrapperItem {
      defer { nextWrapperID += 1 }
      let id = nextWrapperID
      nextWrapperID += 1
      var modifiers: [WrapperModifier] = []
      if chance(10) { modifiers = [.boundOffsetX(variable: WrapperVariables.offsetX)] }
      if chance(10) { modifiers = [.background(.gray)] }
      if chance(10) { modifiers = [.visibility(variable: WrapperVariables.firstVisibility)] }
      if chance(4) { return .content(id: id, modifiers, [wrapper(level: level)]) }
      let count = Int.random(in: 0...3, using: &random)
      return .content(id: id, modifiers, (0..<count).map { _ in component(level: level) })
    }

    private mutating func color() -> WrapperColor {
      WrapperColor.allCases.randomElement(using: &random) ?? .red
    }
  }

  /// Seeded random documents behave as the ones whose every wrapper keeps its view.
  @MainActor @Suite struct NativeAppKitWrapperViewGeneratorTests {
    private static let documentsPerBatch: UInt64 = 25

    @Test(arguments: 0..<8)
    func aRandomDocumentBehavesAsWithEveryWrapperKept(batch: Int) throws {
      let first = UInt64(batch) * Self.documentsPerBatch
      for seed in first..<(first + Self.documentsPerBatch) {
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
