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

    // Expected values: https://developer.apple.com/documentation/swiftui/view/disabled(_:)
    @Test(arguments: stylesAround)
    func aDisabledButtonDisablesTheOneInItsLabel(styles: [ControlStyleLayer]) throws {
      let probe = try nestedButtons(in: styles, isOuterDisabled: true)

      #expect(try probe.controls().isEmpty)
      #expect(try probe.texts() == ["Outer 0", "Inner 0"])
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
