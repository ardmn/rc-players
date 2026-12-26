#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// After a layout VoiceOver reads only what is displayed: a child its container does not show is
  /// not in a button's label, is not an element of its own and its action is not run.
  @MainActor @Suite struct NativeAppKitHiddenLabelTests {
    @Test(arguments: HiddenItemCase.all)
    func onlyWhatIsDisplayedIsReadAndPressed(testCase: HiddenItemCase) async throws {
      let player = try OpenPlayer(testCase)

      player.live(testCase.history)

      let expected = testCase.expected
      #expect(player.labels() == expected.labels)
      #expect(player.actionsOfPressingEveryElement() == expected.actions)

      try await player.showNextFrame()

      #expect(player.labels() == expected.labels, "after one more frame")
      #expect(player.actionsOfPressingEveryElement() == expected.actions, "after one more frame")
    }

    @Test(arguments: HiddenItemCase.buttonAboveContainer(.madeSmall))
    func aReadBetweenTwoLayoutsAnswersForWhatIsDisplayed(testCase: HiddenItemCase) throws {
      let player = try OpenPlayer(testCase)
      let shownBefore = player.labels()

      player.changeSideWithoutLayout(testCase.smallSide)
      #expect(player.labels() == shownBefore, "before the layout")

      player.layout()
      #expect(player.labels() == testCase.expected.labels, "after the layout")
    }

    @Test(arguments: HiddenItemCase.buttonAboveContainer(.openedWithItemHidden))
    func aReadBeforeTheFirstLayoutLeavesNothingStale(testCase: HiddenItemCase) throws {
      let player = try OpenPlayer(testCase, laidOut: false)
      _ = player.labels()

      player.layout()

      #expect(player.labels() == testCase.expected.labels)
    }

    @Test(arguments: HiddenItemCase.buttonAboveResizedContainer)
    func anElementKeptFromBeforeTheHidingRunsNoHiddenAction(testCase: HiddenItemCase) throws {
      let player = try OpenPlayer(testCase)
      let button = try player.button()

      player.live(testCase.history)

      #expect(player.actions(ofPressing: button) == testCase.expected.actions)
    }

    @Test(arguments: HiddenItemCase.buttonAboveResizedContainer)
    func anElementKeptAcrossAnUpdateAnswersForTheNewFrame(testCase: HiddenItemCase) async throws {
      let player = try OpenPlayer(testCase)
      let button = try player.button()

      player.live(testCase.history)
      try await player.showNextFrame()

      #expect(try player.button() === button)
      #expect(testCase.expected.labels.contains(button.accessibilityLabel() ?? ""))
      #expect(player.actions(ofPressing: button) == testCase.expected.actions)
    }

    @Test func anElementWhosePlayerIsGoneSaysAndDoesNothing() throws {
      let testCase = HiddenItemCase.buttonAboveContainer(.madeSmall)[0]
      let button = try autoreleasepool { try OpenPlayer(testCase).button() }

      #expect(!button.isAccessibilityElement())
      #expect(button.accessibilityLabel() == nil)
      #expect(!button.accessibilityPerformPress())
    }
  }

  // MARK: - Matrix

  /// What shows only some of its children.
  enum HidingContainer: CaseIterable {
    case collapsibleRow, collapsibleColumn, flowOfOneLine, fitBox
    /// A collapsible row too small for any child, which therefore hides itself.
    case emptiedCollapsibleRow
  }

  /// Where the hidden item and the merging button are.
  enum ButtonPlacement: CaseIterable {
    // A wrapper between container and item cannot be the button of an item with no wrapper.
    case containerOfDirectItem, ancestorOfDirectItem
    case containerOfWrappedItem, ancestorOfWrappedItem, wrapperOfItem

    var wrapsItem: Bool {
      self != .containerOfDirectItem && self != .ancestorOfDirectItem
    }

    var buttonIsContainer: Bool {
      self == .containerOfDirectItem || self == .containerOfWrappedItem
    }

    var buttonIsAncestor: Bool {
      self == .ancestorOfDirectItem || self == .ancestorOfWrappedItem
    }
  }

  /// The sizes the one player has had, the first being the one it opened with.
  enum ResizeHistory: CaseIterable {
    case openedWithItemHidden, madeSmall, madeSmallThenLargeAgain

    var endsHidden: Bool { self != .madeSmallThenLargeAgain }
  }

  struct HiddenItemCase: CustomTestStringConvertible {
    let container: HidingContainer
    let placement: ButtonPlacement
    let history: ResizeHistory
    let measureVersion: Int

    var testDescription: String {
      "\(container), \(placement), \(history), measure version \(measureVersion)"
    }

    // Every container here exists under both versions, so no cell is left out for version 4.
    static let all: [HiddenItemCase] = HidingContainer.allCases.flatMap { container in
      ButtonPlacement.allCases.flatMap { placement in
        ResizeHistory.allCases.flatMap { history in
          [
            NativeSwiftMeasureVersion.enforceConstraints, NativeSwiftMeasureVersion.compositional,
          ].map {
            HiddenItemCase(
              container: container, placement: placement, history: history, measureVersion: $0)
          }
        }
      }
    }

    /// The cells of one history whose button stays listed whatever its container shows.
    static func buttonAboveContainer(_ history: ResizeHistory) -> [HiddenItemCase] {
      all.filter { $0.placement == .ancestorOfWrappedItem && $0.history == history }
    }

    /// Those whose player opens showing every item and is resized after.
    static let buttonAboveResizedContainer =
      buttonAboveContainer(.madeSmall) + buttonAboveContainer(.madeSmallThenLargeAgain)

    /// The player's side when it shows every item.
    var largeSide: Int { Side.large }

    /// The player's side when the container hides the item.
    var smallSide: Int {
      container == .emptiedCollapsibleRow ? Side.tooSmallForAnyItem : Side.smallForOneItem
    }

    /// The labels of every element, sorted, and what pressing them all sends.
    var expected: (labels: [String], actions: [RemoteComposeNativePlayerEvent]) {
      let hidden = history.endsHidden
      let emptied = hidden && container == .emptiedCollapsibleRow
      // A FitBox shows one alternative: the large one, or else the one kept.
      let kept = container == .fitBox && !hidden ? [] : emptied ? [] : [Label.kept]
      let extra = hidden ? [] : [Label.extra]
      var labels: [String]
      if placement.buttonIsContainer {
        labels = emptied ? [] : [(kept + extra).joined(separator: ", ")]
      } else if placement.buttonIsAncestor {
        labels = [([Label.always] + kept + extra).joined(separator: ", ")]
      } else {
        labels = kept + extra
      }
      labels.append(Label.nextFrame)
      return (labels.sorted(), hidden ? [] : [.action(id: ID.extra)])
    }
  }

  private enum Side {
    static let item: Float = 40
    /// FitBox's first alternative: it fits `large` and neither smaller side.
    static let largeAlternative: Float = 80
    /// Room for two items on either axis.
    static let large = 100
    /// Room for one item, not two.
    static let smallForOneItem = 60
    static let tooSmallForAnyItem = 30
    /// The box whose width tells that a frame arrived, before and after.
    static let witness: Float = 10
    static let witnessInNextFrame: Float = 20
  }

  private enum ID {
    static let button = 10
    static let container = 11
    static let wrapper = 12
    static let kept = 13
    static let extra = 14
    static let always = 15
    static let nextFrame = 16
    static let witness = 17
    static let witnessWidth = 500
  }

  private enum Label {
    static let kept = "Kept"
    static let extra = "Extra"
    static let always = "Always"
    static let nextFrame = "Next frame"
    /// The data id of each label's text.
    static let dataIDs = [kept: 42, extra: 43, always: 44, nextFrame: 45]
  }

  // MARK: - Document

  private struct HiddenItemDocument {
    /// AndroidX's operation codes (`RcOpcodes`).
    private enum Operation {
      static let fitBox = 176
      static let collapsibleRow = 230
      static let collapsibleColumn = 233
      static let flow = 240
    }

    private typealias Op = NativeSwiftWireOpcode
    private let wire = NativeTestWire()
    private let testCase: HiddenItemCase

    static func data(_ testCase: HiddenItemCase, openingSide: Int) -> Data {
      let document = HiddenItemDocument(testCase: testCase)
      document.write(openingSide: openingSide)
      return document.wire.data
    }

    private func write(openingSide: Int) {
      let headerEntries = 3
      wire.u8(Op.header).int(nativeSwiftHeaderMagic | 1).int(0).int(0).int(headerEntries)
      for (key, value) in [
        (NativeSwiftHeaderKey.documentWidth, openingSide),
        (NativeSwiftHeaderKey.documentHeight, openingSide),
        (NativeSwiftHeaderKey.featureMeasureVersion, testCase.measureVersion),
      ] {
        wire.u16(key).u16(MemoryLayout<Int32>.size).int(value)
      }
      for (label, dataID) in Label.dataIDs.sorted(by: { $0.value < $1.value }) {
        wire.u8(Op.dataText).int(dataID).utf8(label)
      }
      wire.u8(Op.dataFloat).int(ID.witnessWidth).float(Side.witness)
      wire.beginRoot()
      if testCase.placement.buttonIsAncestor {
        beginBox(ID.button)
        mergeSemantics()
        beginContent(ID.button)
        item(ID.always, Label.always, side: Side.item)
        container()
        wire.end(2)
      } else {
        container()
      }
      nextFrameControl()
      wire.end()
    }

    private func container() {
      let isButton = testCase.placement.buttonIsContainer
      let start = NativeSwiftPositioning.start
      let top = NativeSwiftPositioning.top
      let opcode =
        switch testCase.container {
        case .collapsibleRow, .emptiedCollapsibleRow: Operation.collapsibleRow
        case .collapsibleColumn: Operation.collapsibleColumn
        case .flowOfOneLine: Operation.flow
        case .fitBox: Operation.fitBox
        }
      wire.u8(opcode).int(ID.container).int(NativeTestWire.noAnimationID).int(start).int(top)
      switch testCase.container {
      case .fitBox: break
      case .flowOfOneLine:
        // AndroidX counts a line full at this many items, so zero would hide every item.
        let (spacing, unlimitedItems, lines) = (Float(0), Int(Int32.max), 1)
        wire.float(spacing).int(unlimitedItems).int(lines)
      case .collapsibleRow, .collapsibleColumn, .emptiedCollapsibleRow:
        wire.float(0)
      }
      if isButton { mergeSemantics() }
      beginContent(ID.container)
      // A FitBox takes the first alternative that fits, so the one to hide comes first.
      if testCase.container == .fitBox {
        extraItem(side: Side.largeAlternative)
        item(ID.kept, Label.kept, side: Side.item)
      } else {
        item(ID.kept, Label.kept, side: Side.item)
        extraItem(side: Side.item)
      }
      wire.end(2)
    }

    /// The item the container hides, under the wrapper the case asks for.
    private func extraItem(side: Float) {
      guard testCase.placement.wrapsItem else {
        item(ID.extra, Label.extra, side: side, clickable: true)
        return
      }

      beginBox(ID.wrapper)
      if testCase.placement == .wrapperOfItem { mergeSemantics() }
      beginContent(ID.wrapper)
      item(ID.extra, Label.extra, side: side, clickable: true)
      wire.end(2)
    }

    private func nextFrameControl() {
      beginBox(ID.nextFrame)
      size(width: Side.witness, height: Side.witness)
      semantics(label: Label.nextFrame, mode: NativeSwiftAccessibilityMode.set, clickable: true)
      wire.u8(Op.modifierClick).u8(Op.valueFloatChangeAction).int(ID.witnessWidth)
        .float(Side.witnessInNextFrame)
      wire.end()
      beginContent(ID.nextFrame)
      wire.end(2)
      beginBox(ID.witness)
      wire.u8(Op.modifierWidth).int(NativeSwiftDimensionType.exact)
        .int(NativeTestWire.reference(ID.witnessWidth))
      wire.u8(Op.modifierHeight).int(NativeSwiftDimensionType.exact).float(Side.witness)
      beginContent(ID.witness)
      wire.end(2)
    }

    private func item(_ id: Int, _ label: String, side: Float, clickable: Bool = false) {
      beginBox(id)
      size(width: side, height: side)
      semantics(label: label, mode: NativeSwiftAccessibilityMode.set, clickable: clickable)
      if clickable {
        wire.u8(Op.modifierClick).u8(Op.hostAction).int(id)
        wire.end()
      }
      beginContent(id)
      wire.end(2)
    }

    private func beginBox(_ id: Int) {
      wire.u8(Op.layoutBox).int(id).int(NativeTestWire.noAnimationID)
        .int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.top)
    }

    private func beginContent(_ id: Int) {
      wire.u8(Op.layoutContent).int(id + NativeTestWire.contentIDOffset)
    }

    private func size(width: Float, height: Float) {
      wire.u8(Op.modifierWidth).int(NativeSwiftDimensionType.exact).float(width)
      wire.u8(Op.modifierHeight).int(NativeSwiftDimensionType.exact).float(height)
    }

    /// A button that takes its label and action from inside.
    private func mergeSemantics() {
      semantics(label: nil, mode: NativeSwiftAccessibilityMode.merge, clickable: false)
    }

    private func semantics(label: String?, mode: Int, clickable: Bool) {
      let none = 0
      let labelID = label.flatMap { Label.dataIDs[$0] } ?? none
      // Content description, role, text, state description, mode, enabled, clickable.
      wire.u8(Op.accessibilitySemantics).int(labelID).u8(NativeSwiftAccessibilityRole.button)
        .int(none).int(none).u8(mode).u8(1).u8(clickable ? 1 : 0)
    }
  }

  // MARK: - Player

  /// One player view without a window, resized by its frame.
  @MainActor private final class OpenPlayer {
    private final class EventLog {
      var events: [RemoteComposeNativePlayerEvent] = []
    }

    private let testCase: HiddenItemCase
    private let log = EventLog()
    private let view: NSView

    init(_ testCase: HiddenItemCase, laidOut: Bool = true) throws {
      self.testCase = testCase
      let openingSide =
        testCase.history == .openedWithItemHidden ? testCase.smallSide : testCase.largeSide
      let log = log
      view = try NativeAppKitWindowController.makeView(
        data: HiddenItemDocument.data(testCase, openingSide: openingSide),
        onEvent: { log.events.append($0) })
      if laidOut { resize(openingSide) } else { changeSideWithoutLayout(openingSide) }
    }

    func live(_ history: ResizeHistory) {
      switch history {
      case .openedWithItemHidden: break
      case .madeSmall: resize(testCase.smallSide)
      case .madeSmallThenLargeAgain:
        resize(testCase.smallSide)
        resize(testCase.largeSide)
      }
    }

    func changeSideWithoutLayout(_ side: Int) {
      view.frame = NSRect(x: 0, y: 0, width: side, height: side)
    }

    func layout() {
      view.needsLayout = true
      view.layoutSubtreeIfNeeded()
    }

    private func resize(_ side: Int) {
      changeSideWithoutLayout(side)
      layout()
    }

    /// The merging button above the container.
    func button() throws -> any NSAccessibilityProtocol {
      try #require(elements().first { $0.accessibilityLabel()?.contains(Label.always) == true })
    }

    func actions(ofPressing element: any NSAccessibilityProtocol)
      -> [RemoteComposeNativePlayerEvent]
    {
      log.events = []
      _ = element.accessibilityPerformPress()
      return log.events
    }

    /// Every element VoiceOver can reach that says something.
    private func elements() -> [any NSAccessibilityProtocol] {
      func reachable(from parent: any NSAccessibilityProtocol) -> [any NSAccessibilityProtocol] {
        (parent.accessibilityChildren() ?? [])
          .compactMap { $0 as? any NSAccessibilityProtocol }
          .filter { ($0 as? NSView)?.isHiddenOrHasHiddenAncestor != true }
          .flatMap { [$0] + reachable(from: $0) }
      }
      return reachable(from: view).filter { $0.accessibilityLabel()?.isEmpty == false }
    }

    func labels() -> [String] {
      elements().compactMap { $0.accessibilityLabel() }.sorted()
    }

    func actionsOfPressingEveryElement() -> [RemoteComposeNativePlayerEvent] {
      log.events = []
      for element in elements() where element.accessibilityLabel() != Label.nextFrame {
        _ = element.accessibilityPerformPress()
      }
      return log.events
    }

    /// Changes a width no container depends on, and waits until the player draws it.
    func showNextFrame() async throws {
      let control = try #require(elements().first { $0.accessibilityLabel() == Label.nextFrame })
      #expect(control.accessibilityPerformPress())
      try await waitUntil("the next frame is shown") {
        view.layoutSubtreeIfNeeded()
        return view.componentView(withID: ID.witness)?.frame.width
          == CGFloat(Side.witnessInNextFrame)
      }
    }
  }
#endif
