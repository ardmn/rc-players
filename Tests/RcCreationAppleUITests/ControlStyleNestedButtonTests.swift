#if RemoteState
  import RcCreation
  import RcCreationAppleUI
  import Testing

  /// Taps on a button in the label of another, with button styles around both.
  @Suite struct ControlStyleNestedButtonTests {
    /// Styles around both buttons, the nearest first: the outer button takes the nearest, and the
    /// inner one the next that a style drawing the label alone leaves.
    private static let stylesAround: [[ControlStyleLayer]] = [
      [], [.labelOnly(1), .labelOnly(2)], [.around(1), .around(2)], [.around(1), .labelOnly(2)],
    ]

    /// A button in the label of another, each counting its own taps in its title.
    private func nestedButtons(
      in styles: [ControlStyleLayer], isInnerDisabled: Bool = false, isOuterDisabled: Bool = false
    ) throws -> ControlSessionProbe {
      let buttons = CountingButton(title: "Outer") {
        CountingButton(title: "Inner") { EmptyRemoteView() }.disabled(isInnerDisabled)
      }
      .disabled(isOuterDisabled)

      return try ControlSessionProbe(
        RemoteDocument.stateTestScreen { ControlKind.button.set(styles, on: buttons) })
    }

    // Expected values: AndroidX ClickModifierOperationTest.kt:256-310 at 81a15b38f0c7.
    @Test(arguments: stylesAround)
    func aTapRunsOnlyTheActionOfTheButtonTapped(styles: [ControlStyleLayer]) throws {
      let probe = try nestedButtons(in: styles)

      try probe.tap("Inner 0")
      #expect(try probe.texts() == ["Outer 0", "Inner 1"])

      try probe.tap("Outer 0")
      #expect(try probe.texts() == ["Outer 1", "Inner 1"])
    }

    @Test(arguments: stylesAround)
    func aDisabledButtonInALabelLeavesTheOuterOneItsTaps(styles: [ControlStyleLayer]) throws {
      let probe = try nestedButtons(in: styles, isInnerDisabled: true)

      #expect(try probe.controls().count == 1)

      try probe.tap("Outer 0")
      #expect(try probe.texts() == ["Outer 1", "Inner 0"])
    }

    /// A label that is itself a button has no component between the two.
    @Test(arguments: stylesAround, [ButtonPlace.column, .automaticRow])
    func aTapOnAButtonThatIsTheWholeLabelRunsItsActionOnly(
      styles: [ControlStyleLayer], place: ButtonPlace
    ) throws {
      let probe = try ControlSessionProbe(
        RemoteDocument.stateTestScreen { ButtonsOfOneText(styles: styles, place: place) })

      try probe.tapInnermost("Delete")

      #expect(try probe.texts() == ["Delete", "Outer 0", "Middle 0", "Inner 1"])
    }

    /// The tap that an application puts on the inner button is not the outer button's.
    @Test func aGestureOnTheInnerButtonStaysWhenTheOuterActionIsCovered() throws {
      let probe = try ControlSessionProbe(
        RemoteDocument.stateTestScreen { InnerButtonWithAGesture() })

      try probe.tapInnermost("Delete")

      #expect(try probe.texts() == ["Delete", "Outer 0", "Inner 1", "Gesture 1"])
    }

    /// The label's views stay children of the row, as those of one button.
    @Test func twoTextsInNestedButtonsStandAsInOneButton() throws {
      func rowBytes(_ button: some RemoteView) throws -> [UInt8] {
        try screenBytes { RemoteHStack { button } }
      }
      let label = TwoTexts()

      let nested = RemoteButton(action: .host(id: 1)) {
        RemoteButton(action: .host(id: 2)) { label }
      }

      #expect(try rowBytes(nested) == rowBytes(RemoteButton(action: .host(id: 2)) { label }))
    }

    // Expected values: https://developer.apple.com/documentation/swiftui/view/disabled(_:)
    @Test(arguments: stylesAround)
    func aDisabledButtonDisablesTheOneInItsLabel(styles: [ControlStyleLayer]) throws {
      let probe = try nestedButtons(in: styles, isOuterDisabled: true)

      #expect(try probe.controls().isEmpty)
      #expect(try probe.texts() == ["Outer 0", "Inner 0"])
    }
  }

  private struct TwoTexts: RemoteView {
    var body: some RemoteView {
      RemoteText("First")
      RemoteText("Second")
    }
  }

  private struct InnerButtonWithAGesture: RemoteView {
    @RemoteState private var outerTaps = 0
    @RemoteState private var innerTaps = 0
    @RemoteState private var gestures = 0

    var body: some RemoteView {
      RemoteVStack(spacing: 0) {
        RemoteButton(action: $outerTaps.set(to: outerTaps + 1)) {
          RemoteButton("Delete", action: $innerTaps.set(to: innerTaps + 1))
            .onTapGesture($gestures.set(to: gestures + 1))
        }
        RemoteText("Outer \(outerTaps)")
        RemoteText("Inner \(innerTaps)")
        RemoteText("Gesture \(gestures)")
      }
    }
  }

  /// The stack that holds the nested buttons; a row with the automatic gap writes a button's label
  /// on a way of its own.
  enum ButtonPlace {
    case column, automaticRow
  }

  /// Three buttons around one text, each the whole label of the next, with their counts below.
  private struct ButtonsOfOneText: RemoteView {
    let styles: [ControlStyleLayer]
    let place: ButtonPlace
    @RemoteState private var outerTaps = 0
    @RemoteState private var middleTaps = 0
    @RemoteState private var innerTaps = 0

    var body: some RemoteView {
      RemoteVStack(spacing: 0) {
        switch place {
        case .column: buttons
        case .automaticRow: RemoteHStack { buttons }
        }
        RemoteText("Outer \(outerTaps)")
        RemoteText("Middle \(middleTaps)")
        RemoteText("Inner \(innerTaps)")
      }
    }

    private var buttons: AnyRemoteView {
      ControlKind.button.set(
        styles,
        on: RemoteButton(action: $outerTaps.set(to: outerTaps + 1)) {
          RemoteButton(action: $middleTaps.set(to: middleTaps + 1)) {
            RemoteButton("Delete", action: $innerTaps.set(to: innerTaps + 1))
          }
        })
    }
  }

  /// A button that counts its taps in its title, with `label` below the title.
  private struct CountingButton<Label: RemoteView>: RemoteView {
    let title: String
    @RemoteViewBuilder let label: Label
    @RemoteState private var taps = 0

    init(title: String, @RemoteViewBuilder label: () -> Label) {
      (self.title, self.label) = (title, label())
    }

    var body: some RemoteView {
      RemoteButton(action: $taps.set(to: taps + 1)) {
        RemoteVStack(spacing: 0) {
          RemoteText("\(title) \(taps)")
          label
        }
      }
    }
  }
#endif
