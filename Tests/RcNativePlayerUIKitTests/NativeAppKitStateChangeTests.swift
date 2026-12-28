#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Testing

  @testable import RcNativePlayerUIKit

  extension NativeAppKitHiddenLabelTests {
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
  }

  /// What a state layout document has beside the button Go.
  enum ExtraButtons {
    case none
    /// Back, which shows branch A again.
    case back
    /// Two buttons with one component ID.
    case twins
  }

  /// Where a group's child has the text that a press changes.
  enum ChangingChild: CaseIterable {
    case drawnText, label
  }

  /// The first thing asked of a kept element.
  enum FirstRead: CaseIterable {
    case isElement, label, role, frame, press
  }
#endif
