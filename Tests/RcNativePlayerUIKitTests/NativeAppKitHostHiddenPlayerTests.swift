#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Testing

  @testable import RcNativePlayerUIKit

  extension NativeAppKitHiddenLabelTests {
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
#endif
