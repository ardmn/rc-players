#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// After a layout VoiceOver reads only what is displayed: a child its container does not show is
  /// not in a button's label, is not an element of its own and its action is not run.
  @MainActor @Suite(.serialized, ClearsSharedTestWindow())
  struct NativeAppKitHiddenLabelTests {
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
      let item = try player.element(labelled: HiddenLabelTexts.extra)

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
      let branchA = try player.element(labelled: HiddenLabelTexts.branchA)
      let go = try player.element(labelled: HiddenLabelTexts.go)

      #expect(go.accessibilityPerformPress())

      #expect(go.isAccessibilityElement())
      #expect(go.accessibilityLabel() == HiddenLabelTexts.go)
      #expect(player.press(go) == Press(performed: true, actions: [.action(id: HiddenLabelIDs.go)]))
      #expect(!branchA.isAccessibilityElement())
      #expect(branchA.accessibilityLabel() == nil)
      #expect(player.press(branchA) == .of(performed: false))
      #expect(player.labels() == [HiddenLabelTexts.branchB, HiddenLabelTexts.go])
    }

    @Test func elementsKeptAcrossAStateChangeStillAnswerAfterTheFade() async throws {
      let player = try OpenPlayer.stateLayout(fadeDuration: 0)
      let branchA = try player.element(labelled: HiddenLabelTexts.branchA)
      let go = try player.element(labelled: HiddenLabelTexts.go)

      #expect(go.accessibilityPerformPress())
      try await player.waitUntilHidden(HiddenLabelIDs.branchA)

      try player.expectDisplayedButton(
        go, HiddenLabelTexts.go, component: HiddenLabelIDs.go, action: HiddenLabelIDs.go)
      #expect(!branchA.isAccessibilityElement())
      #expect(branchA.accessibilityLabel() == nil)
      #expect(player.press(branchA) == .of(performed: false))
      #expect(player.labels() == [HiddenLabelTexts.branchB, HiddenLabelTexts.go])
    }

    @Test func elementsKeptAcrossTwoStateChangesInOneFadeAnswerAsDisplayedOnes() async throws {
      let player = try OpenPlayer.stateLayout(extraButtons: .back, fadeDuration: 0)
      let branchA = try player.element(labelled: HiddenLabelTexts.branchA)
      let go = try player.element(labelled: HiddenLabelTexts.go)

      #expect(go.accessibilityPerformPress())
      #expect(try player.element(labelled: HiddenLabelTexts.back).accessibilityPerformPress())
      try await player.waitUntilHidden(HiddenLabelIDs.branchB)

      #expect(
        player.labels() == [HiddenLabelTexts.branchA, HiddenLabelTexts.back, HiddenLabelTexts.go])
      try player.expectDisplayedButton(
        branchA, HiddenLabelTexts.branchA, component: HiddenLabelIDs.branchA,
        action: HiddenLabelIDs.branchA)
      // Last, as pressing Go changes the state again.
      try player.expectDisplayedButton(
        go, HiddenLabelTexts.go, component: HiddenLabelIDs.go, action: HiddenLabelIDs.go)
    }

    @Test func theElementOfOneOfTwoButtonsWithOneComponentIDStaysItsOwn() async throws {
      let player = try OpenPlayer.stateLayout(extraButtons: .twins, fadeDuration: 0)
      let second = try player.element(labelled: HiddenLabelTexts.second)
      let go = try player.element(labelled: HiddenLabelTexts.go)
      let secondPress = Press(
        performed: true, actions: [.action(id: HiddenLabelIDs.secondTwinAction)])

      #expect(go.accessibilityPerformPress())

      #expect(second.accessibilityLabel() == HiddenLabelTexts.second, "during the fade")
      #expect(player.press(second) == secondPress, "during the fade")

      try await player.waitUntilHidden(HiddenLabelIDs.branchA)

      #expect(second.isAccessibilityElement())
      #expect(second.accessibilityLabel() == HiddenLabelTexts.second)
      #expect(player.press(second) == secondPress)
      #expect(try player.element(labelled: HiddenLabelTexts.second) === second)
    }

    @Test(arguments: [false, true])
    func aButtonWhoseDrawingStartsOrStopsKeepsItsElement(isDrawnAtFirst: Bool) throws {
      let player = try OpenPlayer.conditionalDrawing(isDrawnAtFirst: isDrawnAtFirst)
      let kept = try player.element(labelled: HiddenLabelTexts.drawing)
      #expect(try player.paintsTheMiddle(ofComponent: HiddenLabelIDs.drawing) == isDrawnAtFirst)

      #expect(try player.element(labelled: HiddenLabelTexts.toggle).accessibilityPerformPress())
      player.layout()

      #expect(try player.paintsTheMiddle(ofComponent: HiddenLabelIDs.drawing) == !isDrawnAtFirst)
      try player.expectDisplayedButton(
        kept, HiddenLabelTexts.drawing, component: HiddenLabelIDs.drawing,
        action: HiddenLabelIDs.drawing)
      #expect(player.labels() == [HiddenLabelTexts.drawing, HiddenLabelTexts.toggle])
    }

    @Test(arguments: FirstRead.allCases)
    func theFirstReadAfterALayoutChangesTheStateAnswersForTheDisplayed(read: FirstRead) throws {
      let player = try OpenPlayer.stateChosenByTheScrollMaximum()
      let alpha = try player.element(labelled: HiddenLabelTexts.alpha)
      #expect(!player.displays(component: HiddenLabelIDs.branchB))

      player.changeWidthWithoutLayout(HiddenLabelSides.scrolledContent - 1)

      switch read {
      case .isElement: #expect(alpha.isAccessibilityElement())
      case .label: #expect(alpha.accessibilityLabel() == HiddenLabelTexts.alpha)
      case .role: #expect(alpha.accessibilityRole() == .button)
      case .frame:
        let frame = alpha.accessibilityFrame()
        player.layout()
        #expect(frame == (try player.screenFrame(ofComponent: HiddenLabelIDs.alpha)))
      case .press:
        #expect(
          player.press(alpha)
            == Press(performed: true, actions: [.action(id: HiddenLabelIDs.alpha)]))
      }
      player.layout()
      #expect(player.displays(component: HiddenLabelIDs.branchB))
    }

    @Test(arguments: FirstRead.allCases)
    func theFirstReadOfABranchThatTheLayoutHidesAnswersNothing(read: FirstRead) throws {
      let player = try OpenPlayer.stateChosenByTheScrollMaximum()
      let branchA = try player.element(labelled: HiddenLabelTexts.branchA)
      #expect(player.displays(component: HiddenLabelIDs.branchA))

      player.changeWidthWithoutLayout(HiddenLabelSides.scrolledContent - 1)

      switch read {
      case .isElement: #expect(!branchA.isAccessibilityElement())
      case .label: #expect(branchA.accessibilityLabel() == nil)
      case .role: #expect(branchA.accessibilityRole() == nil)
      case .frame: #expect(branchA.accessibilityFrame() == .zero)
      case .press: #expect(player.press(branchA) == .of(performed: false))
      }
      #expect(!player.displays(component: HiddenLabelIDs.branchA))
    }

    @Test(arguments: [NativeSwiftVisibility.invisible, NativeSwiftVisibility.gone])
    func aButtonUnderAHiddenAncestorAnswersOnlyWhileShown(hidden: Int) throws {
      let player = try OpenPlayer.buttonNestedUnderVisibility(hiding: hidden)
      let kept = try player.element(labelled: HiddenLabelTexts.nested)

      #expect(try player.element(labelled: HiddenLabelTexts.hide).accessibilityPerformPress())
      player.layout()

      #expect(!kept.isAccessibilityElement())
      #expect(kept.accessibilityLabel() == nil)
      #expect(player.press(kept) == .of(performed: false))
      #expect(player.labels() == [HiddenLabelTexts.hide, HiddenLabelTexts.show])

      #expect(try player.element(labelled: HiddenLabelTexts.show).accessibilityPerformPress())
      player.layout()

      #expect(kept.isAccessibilityElement())
      #expect(kept.accessibilityLabel() == HiddenLabelTexts.nested)
      #expect(
        player.press(kept) == Press(performed: true, actions: [.action(id: HiddenLabelIDs.nested)]))
    }

    @Test(arguments: ChangingChild.allCases)
    func aGroupIsLabelledWithItsChildsNewText(child: ChangingChild) throws {
      let player = try OpenPlayer.groupOfChangingText(child: child)
      let kept = try player.element(labelled: HiddenLabelTexts.draft)

      #expect(try player.element(labelled: HiddenLabelTexts.rename).accessibilityPerformPress())
      player.layout()

      #expect(kept.accessibilityLabel() == HiddenLabelTexts.final)
      #expect(player.labels() == [HiddenLabelTexts.final, HiddenLabelTexts.rename])
    }

    @Test func buttonsAreListedInDocumentOrder() throws {
      let player = try OpenPlayer.stateLayout(extraButtons: .back)

      #expect(
        player.labelsInOrder()
          == [HiddenLabelTexts.branchA, HiddenLabelTexts.go, HiddenLabelTexts.back])
    }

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

    @Test(arguments: HiddenItemCase.directItemElements)
    func theHitTestFindsOnlyDisplayedButtons(testCase: HiddenItemCase) throws {
      let player = try OpenPlayer(testCase)
      let item = try player.element(labelled: HiddenLabelTexts.extra)
      let placeOfItem = item.accessibilityFrame().middle

      player.live(testCase.history)

      let found = player.hit(at: placeOfItem)
      #expect((found === item) == !testCase.history.endsHidden)
      if testCase.history.endsHidden {
        #expect(found.map { player.press($0).actions } ?? [] == [])
      }
      if testCase.keepsTheShownItem {
        let shown = try player.element(labelled: HiddenLabelTexts.kept)
        #expect(player.hit(at: shown.accessibilityFrame().middle) === shown)
      }
    }

    @Test(arguments: HiddenItemCase.directItemElements)
    func anElementFromBeforeAResizeHasTheFrameOfWhatIsDisplayed(testCase: HiddenItemCase) throws {
      let player = try OpenPlayer(testCase)
      let item = try player.element(labelled: HiddenLabelTexts.extra)

      player.live(testCase.history)

      if testCase.history.endsHidden {
        #expect(item.accessibilityFrame().isEmpty)
      } else {
        #expect(
          item.accessibilityFrame() == (try player.screenFrame(ofComponent: HiddenLabelIDs.extra)))
      }
    }

    @Test(arguments: HiddenItemCase.buttonsOverADisabledStatefulItem)
    func enabledAndValueComeFromDisplayedChildren(testCase: HiddenItemCase) throws {
      let player = try OpenPlayer(testCase)
      let kept = try player.onlyButton()

      player.live(testCase.history)

      let hidden = testCase.history.endsHidden
      #expect(kept.isAccessibilityEnabled() == hidden)
      #expect(kept.accessibilityValue() as? String == (hidden ? nil : HiddenLabelTexts.state))
    }

    @Test(
      arguments: [
        NativeSwiftVisibility.visible, NativeSwiftVisibility.invisible, NativeSwiftVisibility.gone,
      ], [ButtonPlacement.containerOfDirectItem, .noButtonAboveDirectItem])
    func theAlternativeAFitBoxShowsSpeaksWhateverItsOwnVisibility(
      visibility: Int, placement: ButtonPlacement
    ) throws {
      let player = try OpenPlayer.fitBox(alternativeVisibility: visibility, placement: placement)

      #expect(player.labels() == [HiddenLabelTexts.extra])
      #expect(player.pressesOfEveryElement() == [HiddenLabelTexts.extra: [.of(performed: true)]])
    }

    @Test func anElementAnswersNothingWhileTheHostHidesThePlayer() throws {
      let player = try OpenPlayer.groupOfChangingText()
      let rename = try player.element(labelled: HiddenLabelTexts.rename)
      let listed = player.labels()
      let placeOfRename = rename.accessibilityFrame().middle

      player.setHostHidden(true)

      #expect(!rename.isAccessibilityElement())
      #expect(rename.accessibilityLabel() == nil)
      #expect(player.press(rename) == .of(performed: false))
      #expect(player.labels() == [])
      #expect(player.hit(at: placeOfRename) !== rename)

      player.setHostHidden(false)

      #expect(player.labels() == listed)
      #expect(player.hit(at: placeOfRename) === rename)

      #expect(rename.isAccessibilityElement())
      #expect(rename.accessibilityLabel() == HiddenLabelTexts.rename)
      #expect(player.press(rename).performed)
    }

    @Test(arguments: HostHiding.allCases, DocumentElement.allCases)
    func anElementAnswersOnlyWhileTheHostShowsThePlayer(
      hiding: HostHiding, kind: DocumentElement
    ) throws {
      let player = try OpenPlayer.buttonAndClickArea()
      let element = try player.element(labelled: kind.label)
      let place = element.accessibilityFrame().middle
      #expect(element.isAccessibilityElement())
      #expect(player.press(element) == kind.press)
      #expect(player.hit(at: place)?.accessibilityLabel() == kind.label)

      player.apply(hiding)

      let isShown = hiding.leavesThePlayerShown
      #expect(element.isAccessibilityElement() == isShown)
      #expect(element.accessibilityLabel() == (isShown ? kind.label : nil))
      #expect(player.press(element) == (isShown ? kind.press : .of(performed: false)))
      #expect(player.labels() == (isShown ? DocumentElement.allCases.map(\.label).sorted() : []))
      let hit = player.hit(at: place) as? NSAccessibilityElement
      #expect(hit?.accessibilityLabel() == (isShown ? kind.label : nil))
    }

    @Test(arguments: DocumentElement.allCases)
    func anElementWhosePlayerIsGoneSaysAndDoesNothing(kind: DocumentElement) throws {
      let element = try autoreleasepool {
        defer { SharedTestWindow.clear() }
        return try OpenPlayer.buttonAndClickArea().element(labelled: kind.label)
      }

      #expect(!element.isAccessibilityElement())
      #expect(element.accessibilityLabel() == nil)
      #expect(!element.accessibilityPerformPress())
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

  /// What the host does to a player after VoiceOver took an element of it.
  enum HostHiding: CaseIterable {
    case none, playerHidden, ancestorHidden, hiddenAndShownAgain

    var leavesThePlayerShown: Bool { self == .none || self == .hiddenAndShownAgain }
  }

  /// The two kinds of element that press something in the document.
  enum DocumentElement: CaseIterable {
    case button, clickArea

    var label: String { self == .button ? HiddenLabelTexts.go : HiddenLabelTexts.door }

    /// A click area sends its id and metadata, as AndroidX `CoreDocument.performClick` does.
    var press: Press {
      let action: RemoteComposeNativePlayerEvent =
        switch self {
        case .button: .action(id: HiddenLabelIDs.go)
        case .clickArea:
          .actionWithMetadata(id: HiddenLabelIDs.clickArea, metadata: HiddenLabelTexts.porch)
        }
      return Press(performed: true, actions: [action])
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

  /// Where a group's child has the text that a press changes.
  enum ChangingChild: CaseIterable {
    case drawnText, label
  }

  /// The first thing asked of a kept element.
  enum FirstRead: CaseIterable {
    case isElement, label, role, frame, press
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
    case none, button, toggleSwitch, tab, checkbox, radioButton, image, carousel

    var byte: Int {
      switch self {
      case .none: NativeSwiftAccessibilityRole.unknown
      case .button: NativeSwiftAccessibilityRole.button
      case .toggleSwitch: NativeSwiftAccessibilityRole.switchRole
      case .tab: NativeSwiftAccessibilityRole.tab
      case .checkbox: NativeSwiftAccessibilityRole.checkbox
      case .radioButton: NativeSwiftAccessibilityRole.radioButton
      case .image: NativeSwiftAccessibilityRole.image
      case .carousel: NativeSwiftAccessibilityRole.carousel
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
      case .checkbox: RoleAndSubrole(role: .checkBox, subrole: nil)
      case .radioButton: RoleAndSubrole(role: .radioButton, subrole: nil)
      case .image: RoleAndSubrole(role: .image, subrole: nil)
      case .carousel: RoleAndSubrole(role: .group, subrole: nil)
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
      Press(performed: performed, actions: performed ? [.action(id: HiddenLabelIDs.extra)] : [])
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
    var largeSide: Int { HiddenLabelSides.large }

    /// The player's side when the container hides the item.
    var smallSide: Int {
      container == .emptiedCollapsibleRow
        ? HiddenLabelSides.tooSmallForAnyItem : HiddenLabelSides.smallForOneItem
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
      let kept = container == .fitBox && !hidden ? [] : emptied ? [] : [HiddenLabelTexts.kept]
      let extra = hidden ? [] : [HiddenLabelTexts.extra]
      var labels: [String]
      if placement.buttonIsContainer {
        labels = emptied ? [] : [(kept + extra).joined(separator: ", ")]
      } else if placement.buttonIsAncestor {
        labels = [([HiddenLabelTexts.always] + kept + extra).joined(separator: ", ")]
      } else {
        labels = kept + extra
      }
      // Only what is labelled with the clickable item has something to press.
      let presses = labels.map { label in
        let pressable = label.components(separatedBy: ", ").contains(HiddenLabelTexts.extra)
        return (label, [Press.of(performed: pressable)])
      }
      labels.append(HiddenLabelTexts.nextFrame)
      return (labels.sorted(), Dictionary(presses, uniquingKeysWith: +))
    }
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
#endif
