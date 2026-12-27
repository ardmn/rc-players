#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// What a merging group says and presses, and which of its overlapping children a pointer reaches.
  /// In the suite of the other elements, as the shared window allows one case at a time.
  extension NativeAppKitHiddenLabelTests {
    @Test(arguments: MergingGroup.allCases)
    func aMergingGroupIsListedForWhatItsDisplayedChildrenSay(group: MergingGroup) throws {
      let player = try OpenPlayer.mergingGroup(group)

      #expect(player.labels() == group.expectedLabels)
      if group.expectedLabels == [""] {
        let element = try player.element(labelled: "")
        #expect(element.accessibilityValue() as? String == group.expectedValue)
        #expect(element.isAccessibilityEnabled() == (group != .childIsDisabled))
        #expect(element.accessibilityRole() == group.expectedRole)
        let press = player.press(element)
        #expect(press.performed == (group.expectedAction != nil))
        #expect(press.actions == [group.expectedAction].compactMap { $0 })
      }
    }

    /// AndroidX goes by `zIndex` only from the compositional version on
    /// (`Component.getZOrderedChildren` at 81a15b38f0c7), before it by the order of declaration.
    @Test func aPointerPressesTheLastDeclaredButtonBeforeTheCompositionalVersion() throws {
      let (raised, later) = (HiddenLabelIDs.firstChild, HiddenLabelIDs.secondChild)
      let player = try OpenPlayer.mergingGroup(
        of: [.button(raised, zIndex: 1), .button(later)],
        measureVersion: NativeSwiftMeasureVersion.enforceConstraints)

      let reachedByPointer = try player.componentTakingAPointerPress(
        atTheMiddleOf: later, among: [raised, later])

      withKnownIssue("The Mac pointer goes by zIndex in every version") {
        #expect(reachedByPointer == later)
      }
    }

    /// As the live pointer, with the same known issue before the compositional version.
    @Test(arguments: MeasureVersion.allCases)
    func aReplayedClickRunsTheRaisedButton(version: MeasureVersion) throws {
      let (raised, later) = (HiddenLabelIDs.firstChild, HiddenLabelIDs.secondChild)
      let actions = try OpenPlayer.actionsOfReplayedClicks(
        1,
        on: [
          GroupChild(
            componentID: raised, role: .button, zIndex: 1,
            action: .named(HiddenLabelTexts.first)),
          GroupChild(
            componentID: later, role: .button, action: .named(HiddenLabelTexts.second)),
        ], measureVersion: version.number)

      #expect(actions == [HiddenLabelTexts.first])
    }

    @Test(arguments: [NativeSwiftVisibility.gone, NativeSwiftVisibility.invisible])
    func aPointerReachesTheButtonUnderOneThatItsTapHid(visibility: Int) throws {
      let (lower, upper) = (HiddenLabelIDs.firstChild, HiddenLabelIDs.secondChild)
      let player = try OpenPlayer.mergingGroup(of: [
        .button(lower),
        GroupChild(
          componentID: upper, role: .button, action: .id(upper), visibilityAfterTap: visibility),
      ])

      let press = player.press(try player.onlyButton())

      #expect(press.actions == [.action(id: upper)])
      #expect(
        try player.componentTakingAPointerPress(atTheMiddleOf: lower, among: [lower, upper])
          == lower)
    }

    @Test(arguments: [NativeSwiftVisibility.gone, NativeSwiftVisibility.invisible])
    func aReplayedClickReachesTheButtonUnderOneThatItsTapHid(visibility: Int) throws {
      let (lower, upper) = (HiddenLabelTexts.first, HiddenLabelTexts.second)
      let actions = try OpenPlayer.actionsOfReplayedClicks(
        2,
        on: [
          GroupChild(componentID: HiddenLabelIDs.firstChild, role: .button, action: .named(lower)),
          GroupChild(
            componentID: HiddenLabelIDs.secondChild, role: .button, action: .named(upper),
            visibilityAfterTap: visibility),
        ])

      #expect(actions == [upper, lower])
    }

    @Test(arguments: NativeAccessibilityZIndexTests.ChildZIndexes.all, MeasureVersion.allCases)
    func aGroupAndAPointerPressTheTopmostOfThreeOverlappingButtons(
      zIndexes: NativeAccessibilityZIndexTests.ChildZIndexes, version: MeasureVersion
    ) throws {
      let buttonIDs = [
        HiddenLabelIDs.firstChild, HiddenLabelIDs.secondChild, HiddenLabelIDs.thirdChild,
      ]
      let buttons = zip(buttonIDs, zIndexes.inDocumentOrder).map {
        GroupChild.button($0, zIndex: $1)
      }

      let topmost = try #require(zIndexes.topmostPosition)
      let raised = buttonIDs[topmost]
      try expectPress(
        ofGroup: version == .compositional ? raised : HiddenLabelIDs.thirdChild, ofPointer: raised,
        among: buttonIDs, of: buttons, version)
    }

    @Test(arguments: MeasureVersion.allCases)
    func aGroupAndAPointerPassOverTheTopmostChildWithoutATap(version: MeasureVersion) throws {
      let (raised, later) = (HiddenLabelIDs.firstChild, HiddenLabelIDs.secondChild)
      let children = [
        GroupChild.button(raised, zIndex: 1), .button(later),
        GroupChild(componentID: HiddenLabelIDs.thirdChild, zIndex: 2),
      ]

      try expectPress(
        ofGroup: version == .compositional ? raised : later, ofPointer: raised,
        among: [raised, later], of: children, version)
    }

    /// The host sees the action, not the component that ran it.
    @Test(arguments: MeasureVersion.allCases)
    func aGroupRunsTheActionOfTheButtonThatItsVersionPutsOnTop(version: MeasureVersion) throws {
      let raised: Float = 0.5
      let (shared, other) = (HiddenLabelIDs.sharedAction, HiddenLabelIDs.otherAction)
      let player = try OpenPlayer.mergingGroup(
        of: [
          GroupChild(componentID: HiddenLabelIDs.firstChild, role: .button, action: .id(shared)),
          GroupChild(
            componentID: HiddenLabelIDs.secondChild, role: .button, zIndex: raised,
            action: .id(other)),
          GroupChild(componentID: HiddenLabelIDs.thirdChild, role: .button, action: .id(shared)),
        ], measureVersion: version.number)

      let press = player.press(try player.onlyButton())

      let expected = version == .compositional ? other : shared
      #expect(press == Press(performed: true, actions: [.action(id: expected)]))
    }

    /// The labelled child is on top in both versions: raised and declared last.
    @Test(arguments: MeasureVersion.allCases)
    func aGroupAndAPointerPressTheButtonInsideALabelledChild(version: MeasureVersion) throws {
      let (sibling, inner) = (HiddenLabelIDs.firstChild, HiddenLabelIDs.innerChild)
      let labelled = GroupChild(
        componentID: HiddenLabelIDs.secondChild, label: HiddenLabelTexts.kept, zIndex: 1,
        children: [.button(inner)])

      try expectPress(
        ofGroup: inner, ofPointer: inner, among: [sibling, inner],
        of: [.button(sibling), labelled], version)
    }

    /// The decoder makes a component with a tap and no semantics operation a button.
    @Test(arguments: MeasureVersion.allCases)
    func aGroupPressesARaisedChildWithATapAndNoSemantics(version: MeasureVersion) throws {
      let (silent, later) = (HiddenLabelIDs.firstChild, HiddenLabelIDs.secondChild)
      let raisedSilent = GroupChild(
        componentID: silent, zIndex: 1, action: .id(silent), hasSemantics: false)

      try expectPress(
        ofGroup: version == .compositional ? silent : later, ofPointer: silent,
        among: [silent, later], of: [raisedSilent, .button(later)], version)
    }

    @Test func aGroupOfAChildWithATapAndNoSemanticsIsAButton() throws {
      let silent = HiddenLabelIDs.firstChild
      let player = try OpenPlayer.mergingGroup(
        of: [GroupChild(componentID: silent, action: .id(silent), hasSemantics: false)])

      let group = try player.onlyButton()

      #expect(group.roleAndSubrole == WireRole.button.onTheMac)
      #expect(player.press(group) == Press(performed: true, actions: [.action(id: silent)]))
    }

    /// AppKit's image and group are not pressed, so one with something to press is a button.
    @Test(arguments: [WireRole.image, .carousel], LaterDescendant.allCases)
    func aGroupWithTheRoleOfAnImageOrCarouselIsAButtonOnlyWhenPressable(
      roleOfFirst: WireRole, later: LaterDescendant
    ) throws {
      let first = GroupChild(
        componentID: HiddenLabelIDs.firstChild, label: HiddenLabelTexts.kept, role: roleOfFirst)
      let player = try OpenPlayer.mergingGroup(of: [first] + later.children)

      let group = try player.onlyButton()

      let expected = later.isClickable ? WireRole.button : roleOfFirst
      #expect(group.roleAndSubrole == expected.onTheMac)
      #expect(player.press(group).performed == later.isClickable)
    }

    @Test func aGroupOfAClickableChildWithoutARoleAndACheckboxIsACheckbox() throws {
      let clickable = HiddenLabelIDs.firstChild
      let player = try OpenPlayer.mergingGroup(
        of: [
          GroupChild(componentID: clickable, action: .id(clickable)),
          GroupChild(componentID: HiddenLabelIDs.secondChild, role: .checkbox),
        ])

      let group = try player.onlyButton()

      #expect(group.roleAndSubrole == WireRole.checkbox.onTheMac)
      #expect(player.press(group) == Press(performed: true, actions: [.action(id: clickable)]))
    }

    @Test(arguments: [(WireRole.checkbox, "checkbox"), (.radioButton, "radioButton")])
    func theIdentifierNamesTheRoleAGroupTakesFromItsChild(
      roleOfChild: WireRole, kind: String
    ) throws {
      let player = try OpenPlayer.mergingGroup(
        of: [
          GroupChild(
            componentID: HiddenLabelIDs.firstChild, label: HiddenLabelTexts.kept, role: roleOfChild)
        ])

      let group = try player.onlyButton()

      #expect(group.accessibilityIdentifier() == "rc-native-\(kind)-\(HiddenLabelIDs.group)")
    }

    @Test func theIdentifierNamesTheRoleOfACheckboxAfterAClickableChildWithoutARole() throws {
      let clickable = HiddenLabelIDs.firstChild
      let player = try OpenPlayer.mergingGroup(
        of: [
          GroupChild(componentID: clickable, action: .id(clickable)),
          GroupChild(componentID: HiddenLabelIDs.secondChild, role: .checkbox),
        ])

      let group = try player.onlyButton()

      #expect(group.accessibilityIdentifier() == "rc-native-checkbox-\(HiddenLabelIDs.group)")
    }

    @Test func aGroupSaysWhatItsNestedGroupTakesFromItsChild() throws {
      let checkbox = GroupChild(
        componentID: HiddenLabelIDs.innerChild, label: HiddenLabelTexts.kept, role: .checkbox,
        isDisabledAndStateful: true)
      let nested = GroupChild(
        componentID: HiddenLabelIDs.firstChild, mode: NativeSwiftAccessibilityMode.merge,
        children: [checkbox])
      let player = try OpenPlayer.mergingGroup(
        of: [nested, GroupChild(componentID: HiddenLabelIDs.secondChild, role: .tab)])

      let group = try player.onlyButton()

      #expect(group.roleAndSubrole == WireRole.checkbox.onTheMac)
      #expect(group.accessibilityValue() as? String == HiddenLabelTexts.state)
      #expect(!group.isAccessibilityEnabled())
    }

    /// Presses the group, and asks which of `buttonIDs` a pointer press inside it reaches. The
    /// pointer goes by `zIndex` in every version: `ofPointer` pins that, the known issue above says
    /// where AndroidX differs.
    private func expectPress(
      ofGroup pressedByGroup: Int, ofPointer pressedByPointer: Int, among buttonIDs: [Int],
      of children: [GroupChild], _ version: MeasureVersion,
      sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
      let player = try OpenPlayer.mergingGroup(of: children, measureVersion: version.number)

      let pressOfGroup = player.press(try player.onlyButton())
      let reachedByPointer = try player.componentTakingAPointerPress(
        atTheMiddleOf: pressedByPointer, among: buttonIDs)

      #expect(
        pressOfGroup == Press(performed: true, actions: [.action(id: pressedByGroup)]), "group",
        sourceLocation: sourceLocation)
      #expect(reachedByPointer == pressedByPointer, "pointer", sourceLocation: sourceLocation)
    }
  }

  /// A merging group without a label of its own, by what its children say.
  enum MergingGroup: CaseIterable {
    /// Blank, invisible and cleared children, then a labelled one.
    case labelAfterSilentChildren
    case nothingSaid, childHasState, childIsDisabled, childIsClickable, childrenAreClickable
    /// The first of two overlapping clickable children has a zIndex of 1.
    case firstClickableChildIsRaised

    var expectedLabels: [String] {
      switch self {
      case .labelAfterSilentChildren: [HiddenLabelTexts.last]
      case .nothingSaid: []
      case .childHasState, .childIsDisabled, .childIsClickable, .childrenAreClickable,
        .firstClickableChildIsRaised:
        [""]
      }
    }

    var expectedValue: String? { self == .childHasState ? HiddenLabelTexts.state : nil }

    private var isClickable: Bool { expectedAction != nil }

    var expectedRole: NSAccessibility.Role { isClickable ? .button : .staticText }

    /// With two clickable children the topmost one's: AndroidX `Component.onClick` at 81a15b38f0c7
    /// asks them from the last drawn.
    var expectedAction: RemoteComposeNativePlayerEvent? {
      switch self {
      case .childIsClickable, .firstClickableChildIsRaised: .action(id: HiddenLabelIDs.lastChild)
      case .childrenAreClickable: .action(id: HiddenLabelIDs.secondAction)
      default: nil
      }
    }
  }

  /// The last version that ignores `zIndex` for a press, and the first that goes by it.
  enum MeasureVersion: CaseIterable {
    case enforceConstraints, compositional

    var number: Int {
      switch self {
      case .enforceConstraints: NativeSwiftMeasureVersion.enforceConstraints
      case .compositional: NativeSwiftMeasureVersion.compositional
      }
    }
  }

  /// What a merging group has after its first child.
  enum LaterDescendant: CaseIterable {
    case none, notClickable, clickable, clickableInsideAContainer

    var isClickable: Bool { self == .clickable || self == .clickableInsideAContainer }

    var children: [GroupChild] {
      let (second, inner) = (HiddenLabelIDs.secondChild, HiddenLabelIDs.innerChild)
      return switch self {
      case .none: []
      case .notClickable: [GroupChild(componentID: second, label: HiddenLabelTexts.extra)]
      case .clickable: [GroupChild(componentID: second, action: .id(second))]
      case .clickableInsideAContainer:
        [
          GroupChild(
            componentID: second, hasSemantics: false,
            children: [GroupChild(componentID: inner, action: .id(inner))])
        ]
      }
    }
  }
#endif
