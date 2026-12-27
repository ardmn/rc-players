#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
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
  }

  extension NSRect {
    var middle: NSPoint { NSPoint(x: midX, y: midY) }
  }
#endif
