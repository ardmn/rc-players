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
    func onlyWhatIsDisplayedIsReadAndPressed(testCase: HiddenItemCase) throws {
      let player = try OpenPlayer(testCase)

      player.live(testCase.history)

      let expected = testCase.expected
      #expect(player.labels() == expected.labels)
      #expect(player.pressesOfEveryElement() == expected.presses)

      try player.showNextFrame()

      #expect(player.labels() == expected.labels, "after one more frame")
      #expect(player.pressesOfEveryElement() == expected.presses, "after one more frame")
    }

    @Test(arguments: HiddenItemCase.keptAcrossAResize)
    func aReadBetweenANewSizeAndItsLayoutAnswersAsAfterTheLayout(testCase: HiddenItemCase) throws {
      let player = try OpenPlayer(testCase)
      let kept = try player.elementFromBeforeTheResize()

      player.live(testCase.history, layingOutTheLastSize: false)

      player.expectAnswers(of: kept, "before the layout")
      player.layout()
      player.expectAnswers(of: kept, "after the layout")
    }

    @Test(arguments: HiddenItemCase.buttonAboveContainer(.openedWithItemHidden))
    func aReadBeforeTheFirstLayoutLeavesNothingStale(testCase: HiddenItemCase) throws {
      let player = try OpenPlayer(testCase, laidOut: false)
      #expect(player.labels() == testCase.expected.labels, "before the layout")

      player.layout()

      #expect(player.labels() == testCase.expected.labels)
    }

    @Test(arguments: HiddenItemCase.buttonAboveResizedContainer)
    func anElementKeptFromBeforeTheHidingRunsNoHiddenAction(testCase: HiddenItemCase) throws {
      let player = try OpenPlayer(testCase)
      let button = try player.button()

      player.live(testCase.history)

      #expect(player.press(button) == testCase.expectedPressOfKeptElement)
    }

    @Test(arguments: HiddenItemCase.buttonAboveResizedContainer)
    func anElementKeptAcrossAnUpdateAnswersForTheNewFrame(testCase: HiddenItemCase) throws {
      let player = try OpenPlayer(testCase)
      let button = try player.button()

      player.live(testCase.history)
      try player.showNextFrame()

      #expect(try player.button() === button)
      #expect(testCase.expected.labels.contains(button.accessibilityLabel() ?? ""))
      #expect(player.press(button) == testCase.expectedPressOfKeptElement)
    }

    @Test(arguments: HiddenItemCase.elementsOfTheHiddenItem)
    func anElementKeptForTheHiddenItemAnswersForWhatIsDisplayed(testCase: HiddenItemCase) throws {
      let player = try OpenPlayer(testCase)
      let item = try player.element(labelled: Label.extra)

      player.live(testCase.history)

      #expect(item.isAccessibilityElement() == testCase.keptElementIsAnElement)
      #expect(player.press(item) == testCase.expectedPressOfKeptElement)
    }

    @Test(arguments: HiddenItemCase.keptAcrossAResize)
    func aReadBetweenAFrameAndItsLayoutAnswersAsAfterTheLayout(testCase: HiddenItemCase) throws {
      let player = try OpenPlayer(testCase)
      let kept = try player.elementFromBeforeTheResize()
      player.live(testCase.history)

      try player.pressNextFrame()

      player.expectAnswers(of: kept, "before the layout")
      player.layout()
      #expect(player.showsTheNextFrame)
      player.expectAnswers(of: kept, "after the layout")
    }

    @Test(arguments: HiddenItemCase.buttonsWithoutARole)
    func aButtonWithoutARoleTakesTheRoleOfItsDisplayedChild(testCase: HiddenItemCase) throws {
      let player = try OpenPlayer(testCase)
      let kept = try player.onlyButton()

      player.live(testCase.history)

      #expect(kept.roleAndSubrole == testCase.expectedRoleOfButton)
      #expect(try player.onlyButton().roleAndSubrole == testCase.expectedRoleOfButton)
    }

    @Test(arguments: HiddenItemCase.buttonsWithoutARole)
    func theRoleBetweenAFrameAndItsLayoutIsTheDisplayedChilds(testCase: HiddenItemCase) throws {
      let player = try OpenPlayer(testCase)
      let kept = try player.onlyButton()
      player.live(testCase.history)

      try player.pressNextFrame()

      #expect(kept.roleAndSubrole == testCase.expectedRoleOfButton, "before the layout")
      #expect(try player.onlyButton().roleAndSubrole == testCase.expectedRoleOfButton)
    }

    @Test func elementsKeptAcrossAStateChangeAnswerForTheNewBranchAtOnce() throws {
      let player = try OpenPlayer.stateLayout()
      let branchA = try player.element(labelled: Label.branchA)
      let go = try player.element(labelled: Label.go)

      #expect(go.accessibilityPerformPress())

      #expect(go.isAccessibilityElement())
      #expect(go.accessibilityLabel() == Label.go)
      #expect(player.press(go) == Press(performed: true, actions: [.action(id: ID.go)]))
      #expect(!branchA.isAccessibilityElement())
      #expect(branchA.accessibilityLabel() == nil)
      #expect(player.press(branchA) == .of(performed: false))
      #expect(player.labels() == [Label.branchB, Label.go])
    }

    @Test func elementsKeptAcrossAStateChangeStillAnswerAfterTheFade() async throws {
      let player = try OpenPlayer.stateLayout(fadeDuration: 0)
      let branchA = try player.element(labelled: Label.branchA)
      let go = try player.element(labelled: Label.go)

      #expect(go.accessibilityPerformPress())
      try await player.waitUntilHidden(ID.branchA)

      try player.expectDisplayedButton(go, Label.go, component: ID.go, action: ID.go)
      #expect(!branchA.isAccessibilityElement())
      #expect(branchA.accessibilityLabel() == nil)
      #expect(player.press(branchA) == .of(performed: false))
      #expect(player.labels() == [Label.branchB, Label.go])
    }

    @Test func elementsKeptAcrossTwoStateChangesInOneFadeAnswerAsDisplayedOnes() async throws {
      let player = try OpenPlayer.stateLayout(extraButtons: .back, fadeDuration: 0)
      let branchA = try player.element(labelled: Label.branchA)
      let go = try player.element(labelled: Label.go)

      #expect(go.accessibilityPerformPress())
      #expect(try player.element(labelled: Label.back).accessibilityPerformPress())
      try await player.waitUntilHidden(ID.branchB)

      try player.expectDisplayedButton(go, Label.go, component: ID.go, action: ID.go)
      try player.expectDisplayedButton(
        branchA, Label.branchA, component: ID.branchA, action: ID.branchA)
      #expect(player.labels() == [Label.branchA, Label.back, Label.go])
    }

    @Test func aKeptElementOfTwoWithOneComponentIDStaysItsOwn() async throws {
      let player = try OpenPlayer.stateLayout(extraButtons: .twins, fadeDuration: 0)
      let second = try player.element(labelled: Label.second)
      let go = try player.element(labelled: Label.go)
      let secondPress = Press(performed: true, actions: [.action(id: ID.secondTwinAction)])

      #expect(go.accessibilityPerformPress())

      #expect(second.accessibilityLabel() == Label.second, "during the fade")
      #expect(player.press(second) == secondPress, "during the fade")

      try await player.waitUntilHidden(ID.branchA)

      #expect(second.isAccessibilityElement())
      #expect(second.accessibilityLabel() == Label.second)
      #expect(player.press(second) == secondPress)
      #expect(try player.element(labelled: Label.second) === second)
    }

    @Test(arguments: [false, true])
    func aKeptButtonWhoseDrawingStartsOrStopsStillAnswers(isDrawnAtFirst: Bool) throws {
      let player = try OpenPlayer.conditionalDrawing(isDrawnAtFirst: isDrawnAtFirst)
      let kept = try player.element(labelled: Label.drawing)
      #expect(try player.paintsTheMiddle(ofComponent: ID.drawing) == isDrawnAtFirst)

      #expect(try player.element(labelled: Label.toggle).accessibilityPerformPress())
      player.layout()

      #expect(try player.paintsTheMiddle(ofComponent: ID.drawing) == !isDrawnAtFirst)
      try player.expectDisplayedButton(
        kept, Label.drawing, component: ID.drawing, action: ID.drawing)
      #expect(player.labels() == [Label.drawing, Label.toggle])
    }

    @Test(arguments: MergingGroup.allCases)
    func aMergingGroupIsListedForWhatItsDisplayedChildrenSay(group: MergingGroup) throws {
      let player = try OpenPlayer.mergingGroup(group)

      #expect(player.labels() == group.expectedLabels)
      if group.expectedLabels == [""] {
        let element = try player.element(labelled: "")
        #expect(element.accessibilityValue() as? String == group.expectedValue)
        #expect(element.isAccessibilityEnabled() == (group != .childIsDisabled))
        #expect(player.press(element).performed == (group == .childIsClickable))
      }
    }

    @Test(arguments: HiddenItemCase.directItemElements)
    func theHitTestFindsOnlyDisplayedButtons(testCase: HiddenItemCase) throws {
      let player = try OpenPlayer(testCase)
      let item = try player.element(labelled: Label.extra)
      let placeOfItem = item.accessibilityFrame().middle

      player.live(testCase.history)

      let found = player.hit(at: placeOfItem)
      #expect((found === item) == !testCase.history.endsHidden)
      if testCase.history.endsHidden {
        #expect(found.map { player.press($0).actions } ?? [] == [])
      }
      if testCase.keepsTheShownItem {
        let shown = try player.element(labelled: Label.kept)
        #expect(player.hit(at: shown.accessibilityFrame().middle) === shown)
      }
    }

    @Test(arguments: HiddenItemCase.directItemElements)
    func anElementFromBeforeAResizeHasTheFrameOfWhatIsDisplayed(testCase: HiddenItemCase) throws {
      let player = try OpenPlayer(testCase)
      let item = try player.element(labelled: Label.extra)

      player.live(testCase.history)

      if testCase.history.endsHidden {
        #expect(item.accessibilityFrame().isEmpty)
      } else {
        #expect(item.accessibilityFrame() == (try player.screenFrame(ofComponent: ID.extra)))
      }
    }

    @Test(arguments: HiddenItemCase.buttonsOverADisabledStatefulItem)
    func enabledAndValueComeFromDisplayedChildren(testCase: HiddenItemCase) throws {
      let player = try OpenPlayer(testCase)
      let kept = try player.onlyButton()

      player.live(testCase.history)

      let hidden = testCase.history.endsHidden
      #expect(kept.isAccessibilityEnabled() == hidden)
      #expect(kept.accessibilityValue() as? String == (hidden ? nil : Label.state))
    }

    @Test func anElementWhosePlayerIsGoneSaysAndDoesNothing() throws {
      let testCase = HiddenItemCase.buttonAboveContainer(.madeSmall)[0]
      let button = try autoreleasepool { try OpenPlayer(testCase).button() }

      #expect(!button.isAccessibilityElement())
      #expect(button.accessibilityLabel() == nil)
      #expect(!button.accessibilityPerformPress())
    }
  }

  /// What a state layout document has beside the button Go.
  enum ExtraButtons {
    case none
    /// Back, which shows branch A again.
    case back
    /// Two buttons with one component ID.
    case twins
  }

  /// A merging group without a label of its own, by what its children say.
  enum MergingGroup: CaseIterable {
    /// Blank, invisible and cleared children, then a labelled one.
    case labelAfterSilentChildren
    case nothingSaid, childHasState, childIsDisabled, childIsClickable

    var expectedLabels: [String] {
      switch self {
      case .labelAfterSilentChildren: [Label.last]
      case .nothingSaid: []
      case .childHasState, .childIsDisabled, .childIsClickable: [""]
      }
    }

    var expectedValue: String? { self == .childHasState ? Label.state : nil }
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
    /// No merging button, so the item has an element of its own.
    case noButtonAboveDirectItem, noButtonAboveWrappedItem

    static let withMergingButton: [ButtonPlacement] = [
      .containerOfDirectItem, .ancestorOfDirectItem, .containerOfWrappedItem,
      .ancestorOfWrappedItem, .wrapperOfItem,
    ]

    /// Those where the hidden item, or its wrapper, is an element of its own.
    static let withElementOfTheHiddenItem: [ButtonPlacement] = [
      .wrapperOfItem, .noButtonAboveDirectItem, .noButtonAboveWrappedItem,
    ]

    var wrapsItem: Bool {
      self != .containerOfDirectItem && self != .ancestorOfDirectItem
        && self != .noButtonAboveDirectItem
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

  /// The role a document gives a component.
  enum WireRole {
    case none, button, toggleSwitch, tab

    var byte: Int {
      switch self {
      case .none: NativeSwiftAccessibilityRole.unknown
      case .button: NativeSwiftAccessibilityRole.button
      case .toggleSwitch: NativeSwiftAccessibilityRole.switchRole
      case .tab: NativeSwiftAccessibilityRole.tab
      }
    }

    /// What VoiceOver on the Mac is told; `none` here is a component without a click.
    var onTheMac: RoleAndSubrole {
      switch self {
      case .none: RoleAndSubrole(role: .staticText, subrole: nil)
      case .button: RoleAndSubrole(role: .button, subrole: nil)
      case .toggleSwitch:
        RoleAndSubrole(role: .checkBox, subrole: NSAccessibility.Subrole(rawValue: "AXSwitch"))
      case .tab:
        RoleAndSubrole(
          role: .radioButton, subrole: NSAccessibility.Subrole(rawValue: "AXTabButton"))
      }
    }
  }

  struct RoleAndSubrole: Equatable {
    let role: NSAccessibility.Role?
    let subrole: NSAccessibility.Subrole?
  }

  /// The roles the document gives the merging button and the two items.
  struct DocumentRoles {
    let mergingButton: WireRole
    let alwaysShownItem: WireRole
    let hiddenItem: WireRole

    static let allButtons = DocumentRoles(
      mergingButton: .button, alwaysShownItem: .button, hiddenItem: .button)
  }

  /// What a press returns and sends.
  struct Press: Equatable {
    let performed: Bool
    let actions: [RemoteComposeNativePlayerEvent]

    static func of(performed: Bool) -> Press {
      Press(performed: performed, actions: performed ? [.action(id: ID.extra)] : [])
    }
  }

  struct HiddenItemCase: CustomTestStringConvertible {
    let container: HidingContainer
    let placement: ButtonPlacement
    let history: ResizeHistory
    let measureVersion: Int
    let roles: DocumentRoles
    /// The item to be hidden is disabled and has a state description.
    var hiddenItemIsDisabledAndStateful = false

    var testDescription: String {
      "\(container), \(placement), \(history), measure version \(measureVersion), "
        + "shown item's role \(roles.alwaysShownItem)"
    }

    private static let measureVersions = [
      NativeSwiftMeasureVersion.enforceConstraints, NativeSwiftMeasureVersion.compositional,
    ]

    // Every container here exists under both versions, so no cell is left out for version 4.
    static let all = cells(
      containers: HidingContainer.allCases, placements: ButtonPlacement.withMergingButton,
      histories: ResizeHistory.allCases)

    private static func cells(
      containers: [HidingContainer], placements: [ButtonPlacement], histories: [ResizeHistory],
      roles: DocumentRoles = .allButtons
    ) -> [HiddenItemCase] {
      containers.flatMap { container in
        placements.flatMap { placement in
          histories.flatMap { history in
            measureVersions.map {
              HiddenItemCase(
                container: container, placement: placement, history: history, measureVersion: $0,
                roles: roles)
            }
          }
        }
      }
    }

    static let elementsOfTheHiddenItem = cells(
      containers: HidingContainer.allCases,
      placements: ButtonPlacement.withElementOfTheHiddenItem,
      histories: [.madeSmall, .madeSmallThenLargeAgain])

    /// The container merges and has no role; the item it hides is a switch.
    static let buttonsWithoutARole = [WireRole.tab, .none].flatMap { shownRole in
      cells(
        containers: [.fitBox, .collapsibleRow], placements: [.containerOfDirectItem],
        histories: ResizeHistory.allCases,
        roles: DocumentRoles(
          mergingButton: .none, alwaysShownItem: shownRole, hiddenItem: .toggleSwitch))
    }.filter { !$0.showsTwoRoles }

    static let directItemElements = elementsOfTheHiddenItem.filter {
      $0.placement == .noButtonAboveDirectItem
    }

    static let buttonsOverADisabledStatefulItem = cells(
      containers: [.fitBox, .collapsibleRow], placements: [.containerOfDirectItem],
      histories: ResizeHistory.allCases
    ).map {
      var testCase = $0
      testCase.hiddenItemIsDisabledAndStateful = true
      return testCase
    }

    /// A FitBox shows one alternative, and the emptied row none.
    var keepsTheShownItem: Bool {
      !history.endsHidden ? container != .fitBox : container != .emptiedCollapsibleRow
    }

    /// Whether two displayed children have a role: which of them the button takes is no matter of
    /// what is displayed.
    private var showsTwoRoles: Bool {
      container != .fitBox && !history.endsHidden && roles.alwaysShownItem != .none
    }

    /// The cells of one history whose button stays listed whatever its container shows.
    static func buttonAboveContainer(_ history: ResizeHistory) -> [HiddenItemCase] {
      all.filter { $0.placement == .ancestorOfWrappedItem && $0.history == history }
    }

    /// Those whose player opens showing every item and is resized after.
    static let buttonAboveResizedContainer =
      buttonAboveContainer(.madeSmall) + buttonAboveContainer(.madeSmallThenLargeAgain)

    /// Those with an element to keep, which open showing every item and are resized after.
    static let keptAcrossAResize = buttonAboveResizedContainer + elementsOfTheHiddenItem

    /// The player's side when it shows every item.
    var largeSide: Int { Side.large }

    /// The player's side when the container hides the item.
    var smallSide: Int {
      container == .emptiedCollapsibleRow ? Side.tooSmallForAnyItem : Side.smallForOneItem
    }

    /// A kept button stays an element; an element of the hidden item only while it is shown.
    var keptElementIsAnElement: Bool { placement.buttonIsAncestor || !history.endsHidden }

    var expectedPressOfKeptElement: Press { .of(performed: !history.endsHidden) }

    /// The role of the one displayed child that has a role.
    var expectedRoleOfButton: RoleAndSubrole {
      (history.endsHidden ? roles.alwaysShownItem : roles.hiddenItem).onTheMac
    }

    /// The labels of every element, sorted, and the press of each but the next-frame control.
    var expected: (labels: [String], presses: [String: [Press]]) {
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
      // Only what is labelled with the clickable item has something to press.
      let presses = labels.map { label in
        let pressable = label.components(separatedBy: ", ").contains(Label.extra)
        return (label, [Press.of(performed: pressable)])
      }
      labels.append(Label.nextFrame)
      return (labels.sorted(), Dictionary(presses, uniquingKeysWith: +))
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
    static let stateLayout = 18
    static let branchA = 19
    static let branchB = 20
    static let go = 21
    static let branchIndex = 501
    static let back = 22
    static let twins = 23
    static let firstTwinAction = 24
    static let secondTwinAction = 25
    static let group = 26
    static let blankChild = 27
    static let invisibleChild = 28
    static let clearingChild = 29
    static let clearedChild = 30
    static let lastChild = 31
    static let invisibility = 502
    static let drawing = 32
    static let toggle = 33
    static let isDrawn = 503
  }

  private enum Label {
    static let kept = "Kept"
    static let extra = "Extra"
    static let always = "Always"
    static let nextFrame = "Next frame"
    static let state = "On"
    static let branchA = "A"
    static let branchB = "B"
    static let go = "Go"
    static let back = "Back"
    static let first = "One"
    static let second = "Two"
    static let last = "Last"
    static let blank = ""
    static let invisible = "Invisible"
    static let cleared = "Cleared"
    static let drawing = "Drawing"
    static let toggle = "Toggle"
    /// The data id of each label's text.
    static let dataIDs = [
      kept: 42, extra: 43, always: 44, nextFrame: 45, state: 46, branchA: 47, branchB: 48, go: 49,
      back: 50, first: 51, second: 52, last: 53, blank: 54, invisible: 55, cleared: 56,
      drawing: 57, toggle: 58,
    ]
  }

  extension NSAccessibilityProtocol {
    fileprivate var roleAndSubrole: RoleAndSubrole {
      RoleAndSubrole(
        role: accessibilityRole(), subrole: accessibilitySubrole())
    }
  }

  extension NSRect {
    fileprivate var middle: NSPoint { NSPoint(x: midX, y: midY) }
  }

  /// Keeps the player at its top left corner while it is resized.
  private final class TopLeftContainer: NSView {
    override var isFlipped: Bool { true }
  }

  // MARK: - Document

  private struct HiddenItemDocument {
    private typealias Op = NativeSwiftWireOpcode
    private let wire = NativeTestWire()
    private let testCase: HiddenItemCase

    static func data(_ testCase: HiddenItemCase, openingSide: Int) -> Data {
      let document = HiddenItemDocument(testCase: testCase)
      document.write(openingSide: openingSide)
      return document.wire.data
    }

    /// A `StateLayout` showing A or B, beside the button Go that switches it to B. Its cross-fade
    /// takes `fadeDuration`, or AndroidX's default time when nil.
    static func stateLayoutData(
      _ testCase: HiddenItemCase, extraButtons: ExtraButtons, fadeDuration: Float?
    ) -> Data {
      let document = HiddenItemDocument(testCase: testCase)
      document.writeStateLayout(extraButtons: extraButtons, fadeDuration: fadeDuration)
      return document.wire.data
    }

    private func writeStateLayout(extraButtons: ExtraButtons, fadeDuration: Float?) {
      // Any id but `noAnimationID` leaves the old branch fading out.
      let animated = 0
      writeHeader(side: Side.large)
      wire.u8(Op.dataInt).int(ID.branchIndex).int(0)
      wire.beginRoot()
      wire.u8(Op.layoutState).int(ID.stateLayout).int(animated)
        .int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.top).int(ID.branchIndex)
      fade(lasting: fadeDuration)
      beginContent(ID.stateLayout)
      for (id, label) in [(ID.branchA, Label.branchA), (ID.branchB, Label.branchB)] {
        button(id, label, action: id, animationID: animated, fadeDuration: fadeDuration)
      }
      wire.end(2)
      button(ID.go, Label.go, action: ID.go, showingBranch: 1)
      switch extraButtons {
      case .none: break
      case .back: button(ID.back, Label.back, action: ID.back, showingBranch: 0)
      case .twins:
        button(ID.twins, Label.first, action: ID.firstTwinAction)
        button(ID.twins, Label.second, action: ID.secondTwinAction)
      }
      wire.end()
    }

    private func fade(lasting duration: Float?) {
      guard let duration else { return }

      let easing = Int(NativeSwiftFloatEasingType.cubicLinear.rawValue)
      let animationSpecID = 1
      // Id, motion duration and easing, visibility duration and easing, enter and exit.
      wire.u8(Op.animationSpec).int(animationSpecID).float(duration).int(easing).float(duration)
        .int(easing).int(NativeSwiftLayoutAnimation.fadeIn).int(NativeSwiftLayoutAnimation.fadeOut)
    }

    private func button(
      _ id: Int, _ label: String, action: Int, showingBranch branch: Int? = nil,
      animationID: Int = NativeTestWire.noAnimationID, fadeDuration: Float? = nil,
      setting write: (variable: Int, value: Float)? = nil, fillingWhileOne fillFlag: Int? = nil
    ) {
      beginBox(id, animationID: animationID)
      size(width: Side.item, height: Side.item)
      semantics(
        label: label, role: .button, mode: NativeSwiftAccessibilityMode.set, clickable: true)
      wire.u8(Op.modifierClick).u8(Op.hostAction).int(action)
      if let branch {
        wire.u8(Op.valueIntegerChangeAction).int(ID.branchIndex).int(branch)
      }
      if let write {
        wire.u8(Op.valueFloatChangeAction).int(write.variable).float(write.value)
      }
      wire.end()
      if let fillFlag { fill(whileOne: fillFlag) }
      fade(lasting: fadeDuration)
      beginContent(id)
      wire.end(2)
    }

    /// A button that fills itself only while a variable is 1, beside the button Toggle that
    /// changes it.
    static func conditionalDrawingData(_ testCase: HiddenItemCase, isDrawnAtFirst: Bool) -> Data {
      let document = HiddenItemDocument(testCase: testCase)
      document.writeConditionalDrawing(isDrawnAtFirst: isDrawnAtFirst)
      return document.wire.data
    }

    private func writeConditionalDrawing(isDrawnAtFirst: Bool) {
      let (drawn, notDrawn): (Float, Float) = (1, 0)
      writeHeader(side: Side.large)
      wire.u8(Op.dataFloat).int(ID.isDrawn).float(isDrawnAtFirst ? drawn : notDrawn)
      wire.beginRoot()
      button(ID.drawing, Label.drawing, action: ID.drawing, fillingWhileOne: ID.isDrawn)
      button(
        ID.toggle, Label.toggle, action: ID.toggle,
        setting: (ID.isDrawn, isDrawnAtFirst ? notDrawn : drawn))
      wire.end()
    }

    /// A canvas block that fills the component while `variable` is 1.
    private func fill(whileOne variable: Int) {
      let (colorPairWords, filled) = (2, Float(1))
      wire.u8(Op.canvasOperations)
      wire.u8(Op.paintValues).int(colorPairWords)
      wire.int(NativeTestWire.PaintKey.color).int(NativeTestDocuments.opaqueBlack)
      wire.u8(Op.conditionalOperations).u8(NativeSwiftConditionalType.equal)
        .int(NativeTestWire.reference(variable)).float(filled)
      wire.u8(Op.drawRect).float(0).float(0).float(Side.item).float(Side.item)
      wire.end(2)
    }

    static func mergingGroupData(_ testCase: HiddenItemCase, _ group: MergingGroup) -> Data {
      let document = HiddenItemDocument(testCase: testCase)
      document.writeMergingGroup(group)
      return document.wire.data
    }

    private func writeMergingGroup(_ group: MergingGroup) {
      writeHeader(side: Side.large)
      wire.u8(Op.dataInt).int(ID.invisibility).int(NativeSwiftVisibility.invisible)
      wire.beginRoot()
      beginBox(ID.group)
      mergeSemantics()
      beginContent(ID.group)
      switch group {
      case .labelAfterSilentChildren:
        silentChildren()
        item(ID.lastChild, Label.last, side: Side.item, role: .none)
      case .nothingSaid: silentChildren()
      case .childHasState: unlabelledChild(hasState: true)
      case .childIsDisabled: unlabelledChild(isEnabled: false)
      case .childIsClickable: unlabelledChild(clickable: true)
      }
      wire.end(2)
      wire.end()
    }

    private func silentChildren() {
      item(ID.blankChild, Label.blank, side: Side.item, role: .none)

      beginBox(ID.invisibleChild)
      wire.u8(Op.modifierVisibility).int(ID.invisibility)
      semantics(
        label: Label.invisible, role: .none, mode: NativeSwiftAccessibilityMode.set,
        clickable: false)
      beginContent(ID.invisibleChild)
      wire.end(2)

      beginBox(ID.clearingChild)
      semantics(
        label: nil, role: .none, mode: NativeSwiftAccessibilityMode.clearAndSet, clickable: false)
      beginContent(ID.clearingChild)
      item(ID.clearedChild, Label.cleared, side: Side.item, role: .none)
      wire.end(2)
    }

    private func unlabelledChild(
      hasState: Bool = false, isEnabled: Bool = true, clickable: Bool = false
    ) {
      beginBox(ID.lastChild)
      size(width: Side.item, height: Side.item)
      semantics(
        label: nil, role: .none, mode: NativeSwiftAccessibilityMode.set, clickable: clickable,
        hasState: hasState, isEnabled: isEnabled)
      if clickable {
        wire.u8(Op.modifierClick).u8(Op.hostAction).int(ID.lastChild)
        wire.end()
      }
      beginContent(ID.lastChild)
      wire.end(2)
    }

    private func writeHeader(side: Int) {
      let headerEntries = 3
      wire.u8(Op.header).int(nativeSwiftHeaderMagic | 1).int(0).int(0).int(headerEntries)
      for (key, value) in [
        (NativeSwiftHeaderKey.documentWidth, side),
        (NativeSwiftHeaderKey.documentHeight, side),
        (NativeSwiftHeaderKey.featureMeasureVersion, testCase.measureVersion),
      ] {
        wire.u16(key).u16(MemoryLayout<Int32>.size).int(value)
      }
      for (label, dataID) in Label.dataIDs.sorted(by: { $0.value < $1.value }) {
        wire.u8(Op.dataText).int(dataID).utf8(label)
      }
    }

    private func write(openingSide: Int) {
      writeHeader(side: openingSide)
      wire.u8(Op.dataFloat).int(ID.witnessWidth).float(Side.witness)
      wire.beginRoot()
      if testCase.placement.buttonIsAncestor {
        beginBox(ID.button)
        mergeSemantics()
        beginContent(ID.button)
        item(ID.always, Label.always, side: Side.item, role: .button)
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
        case .collapsibleRow, .emptiedCollapsibleRow: Op.layoutCollapsibleRow
        case .collapsibleColumn: Op.layoutCollapsibleColumn
        case .flowOfOneLine: Op.layoutFlow
        case .fitBox: Op.layoutFitBox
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
        alwaysShownItem()
      } else {
        alwaysShownItem()
        extraItem(side: Side.item)
      }
      wire.end(2)
    }

    private func alwaysShownItem() {
      item(ID.kept, Label.kept, side: Side.item, role: testCase.roles.alwaysShownItem)
    }

    /// The item the container hides, under the wrapper the case asks for.
    private func extraItem(side: Float) {
      guard testCase.placement.wrapsItem else {
        clickableExtraItem(side: side)
        return
      }

      beginBox(ID.wrapper)
      if testCase.placement == .wrapperOfItem { mergeSemantics() }
      beginContent(ID.wrapper)
      clickableExtraItem(side: side)
      wire.end(2)
    }

    private func clickableExtraItem(side: Float) {
      item(
        ID.extra, Label.extra, side: side, role: testCase.roles.hiddenItem, clickable: true,
        isDisabledAndStateful: testCase.hiddenItemIsDisabledAndStateful)
    }

    private func nextFrameControl() {
      beginBox(ID.nextFrame)
      size(width: Side.witness, height: Side.witness)
      semantics(
        label: Label.nextFrame, role: .button, mode: NativeSwiftAccessibilityMode.set,
        clickable: true)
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

    private func item(
      _ id: Int, _ label: String, side: Float, role: WireRole, clickable: Bool = false,
      animationID: Int = NativeTestWire.noAnimationID, isDisabledAndStateful: Bool = false
    ) {
      beginBox(id, animationID: animationID)
      size(width: side, height: side)
      semantics(
        label: label, role: role, mode: NativeSwiftAccessibilityMode.set, clickable: clickable,
        hasState: isDisabledAndStateful, isEnabled: !isDisabledAndStateful)
      if clickable {
        wire.u8(Op.modifierClick).u8(Op.hostAction).int(id)
        wire.end()
      }
      beginContent(id)
      wire.end(2)
    }

    private func beginBox(_ id: Int, animationID: Int = NativeTestWire.noAnimationID) {
      wire.u8(Op.layoutBox).int(id).int(animationID)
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
      semantics(
        label: nil, role: testCase.roles.mergingButton, mode: NativeSwiftAccessibilityMode.merge,
        clickable: false)
    }

    private func semantics(
      label: String?, role: WireRole, mode: Int, clickable: Bool,
      hasState: Bool = false, isEnabled: Bool = true
    ) {
      let none = 0
      let labelID = label.flatMap { Label.dataIDs[$0] } ?? none
      // Content description, role, text, state description, mode, enabled, clickable.
      wire.u8(Op.accessibilitySemantics).int(labelID).u8(role.byte)
        .int(none).int(hasState ? Label.dataIDs[Label.state] ?? none : none)
        .u8(mode).u8(isEnabled ? 1 : 0).u8(clickable ? 1 : 0)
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
    /// Gives the elements screen coordinates. Deferred and never shown, so WindowServer holds none
    /// of the hundreds this suite makes.
    private let window: NSWindow

    init(_ testCase: HiddenItemCase, laidOut: Bool = true, data: Data? = nil) throws {
      self.testCase = testCase
      let openingSide =
        testCase.history == .openedWithItemHidden ? testCase.smallSide : testCase.largeSide
      let log = log
      view = try NativeAppKitWindowController.makeView(
        data: data ?? HiddenItemDocument.data(testCase, openingSide: openingSide),
        onEvent: { log.events.append($0) })
      let frame = NSRect(x: 0, y: 0, width: testCase.largeSide, height: testCase.largeSide)
      window = NSWindow(
        contentRect: frame, styleMask: .borderless, backing: .buffered, defer: true)
      window.isReleasedWhenClosed = false
      window.contentView = TopLeftContainer(frame: frame)
      window.contentView?.addSubview(view)
      if laidOut { resize(openingSide) } else { changeSideWithoutLayout(openingSide) }
    }

    /// Opens a document of its own, at the large side.
    private static func opening(_ data: (HiddenItemCase) -> Data) throws -> OpenPlayer {
      let largeFirst = HiddenItemCase.buttonAboveContainer(.madeSmall)[0]
      return try OpenPlayer(largeFirst, data: data(largeFirst))
    }

    static func stateLayout(
      extraButtons: ExtraButtons = .none, fadeDuration: Float? = nil
    ) throws -> OpenPlayer {
      try opening {
        HiddenItemDocument.stateLayoutData(
          $0, extraButtons: extraButtons, fadeDuration: fadeDuration)
      }
    }

    static func conditionalDrawing(isDrawnAtFirst: Bool) throws -> OpenPlayer {
      try opening {
        HiddenItemDocument.conditionalDrawingData($0, isDrawnAtFirst: isDrawnAtFirst)
      }
    }

    /// Whether the component, drawn into a bitmap, has paint at its middle.
    func paintsTheMiddle(ofComponent id: Int) throws -> Bool {
      let component = try #require(view.componentView(withID: id))
      let bitmap = try #require(component.bitmapImageRepForCachingDisplay(in: component.bounds))
      component.cacheDisplay(in: component.bounds, to: bitmap)
      let middle = try #require(bitmap.colorAt(x: bitmap.pixelsWide / 2, y: bitmap.pixelsHigh / 2))
      return middle.alphaComponent > 0
    }

    static func mergingGroup(_ group: MergingGroup) throws -> OpenPlayer {
      try opening { HiddenItemDocument.mergingGroupData($0, group) }
    }

    /// Returns once the fade has hidden or removed the component and the main queue has had a turn
    /// for what the fade's end queued.
    func waitUntilHidden(_ id: Int) async throws {
      try await waitUntil("component \(id) is hidden") {
        view.layoutSubtreeIfNeeded()
        return view.componentView(withID: id)?.isHiddenOrHasHiddenAncestor ?? true
      }
      await withCheckedContinuation { turn in DispatchQueue.main.async { turn.resume() } }
    }

    func expectDisplayedButton(
      _ element: any NSAccessibilityProtocol, _ label: String, component: Int, action: Int
    ) throws {
      #expect(element.isAccessibilityElement())
      #expect(element.accessibilityLabel() == label)
      #expect(element.accessibilityRole() == .button)
      #expect(element.accessibilityFrame() == (try screenFrame(ofComponent: component)))
      #expect(press(element) == Press(performed: true, actions: [.action(id: action)]))
      #expect(try self.element(labelled: label) === element)
    }

    /// Resizes as `history` says; without its last layout the newest size is only set.
    func live(_ history: ResizeHistory, layingOutTheLastSize: Bool = true) {
      func last(_ side: Int) {
        if layingOutTheLastSize { resize(side) } else { changeSideWithoutLayout(side) }
      }
      switch history {
      case .openedWithItemHidden: break
      case .madeSmall: last(testCase.smallSide)
      case .madeSmallThenLargeAgain:
        resize(testCase.smallSide)
        last(testCase.largeSide)
      }
    }

    /// The button where it stays listed, or else the element of the item to be hidden.
    func elementFromBeforeTheResize() throws -> any NSAccessibilityProtocol {
      try testCase.placement.buttonIsAncestor ? button() : element(labelled: Label.extra)
    }

    /// What the kept element and the list answer once the case's history is over.
    func expectAnswers(of kept: any NSAccessibilityProtocol, _ moment: Comment) {
      #expect(kept.isAccessibilityElement() == testCase.keptElementIsAnElement, moment)
      #expect(press(kept) == testCase.expectedPressOfKeptElement, moment)
      #expect(labels() == testCase.expected.labels, moment)
      #expect(pressesOfEveryElement() == testCase.expected.presses, moment)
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

    /// The one element beside the next-frame control, where the container is the button.
    func onlyButton() throws -> any NSAccessibilityProtocol {
      let buttons = elements().filter { $0.accessibilityLabel() != Label.nextFrame }
      try #require(buttons.count == 1)
      return buttons[0]
    }

    func element(labelled label: String) throws -> any NSAccessibilityProtocol {
      try #require(elements().first { $0.accessibilityLabel() == label })
    }

    func hit(at screenPoint: NSPoint) -> (any NSAccessibilityProtocol)? {
      view.accessibilityHitTest(screenPoint) as? any NSAccessibilityProtocol
    }

    func screenFrame(ofComponent id: Int) throws -> NSRect {
      let component = try #require(view.componentView(withID: id))
      return window.convertToScreen(component.convert(component.bounds, to: nil))
    }

    func press(_ element: any NSAccessibilityProtocol) -> Press {
      log.events = []
      let performed = element.accessibilityPerformPress()
      return Press(performed: performed, actions: log.events)
    }

    /// Every element VoiceOver can reach, one without a label included.
    private func elements() -> [any NSAccessibilityProtocol] {
      func reachable(from parent: any NSAccessibilityProtocol) -> [any NSAccessibilityProtocol] {
        (parent.accessibilityChildren() ?? [])
          .compactMap { $0 as? any NSAccessibilityProtocol }
          .filter { ($0 as? NSView)?.isHiddenOrHasHiddenAncestor != true }
          .flatMap { [$0] + reachable(from: $0) }
      }
      return reachable(from: view)
    }

    func labels() -> [String] {
      elements().map { $0.accessibilityLabel() ?? "" }.sorted()
    }

    /// The presses of every element but the next-frame control, by label.
    func pressesOfEveryElement() -> [String: [Press]] {
      let others = elements().filter { $0.accessibilityLabel() != Label.nextFrame }
      let presses = others.map { ($0.accessibilityLabel() ?? "", [press($0)]) }
      return Dictionary(presses, uniquingKeysWith: +)
    }

    /// Changes a width no container depends on; the new frame is not laid out yet.
    func pressNextFrame() throws {
      let control = try element(labelled: Label.nextFrame)
      #expect(control.accessibilityPerformPress())
    }

    var showsTheNextFrame: Bool {
      view.componentView(withID: ID.witness)?.frame.width == CGFloat(Side.witnessInNextFrame)
    }

    func showNextFrame() throws {
      try pressNextFrame()
      layout()
      #expect(showsTheNextFrame)
    }
  }
#endif
