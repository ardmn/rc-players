#if RemoteState
  import RcCreation
  import RcCreationAppleUI
  import Testing

  /// A style that counts the taps on a counter it draws below the control.
  struct TapCountStyle<Control: RemoteStyleConfiguration>: RemoteStyle {
    let title: String
    private let limit = DrawingLimit()
    @RemoteState private var taps = 0

    init(_ title: String) { self.title = title }

    func makeBody(configuration: Control) -> some RemoteView {
      RemoteVStack(spacing: 0) {
        if limit.allowsAnotherDrawing() { RemoteStyledView(configuration) }
        RemoteText("\(title) \(taps)").onTapGesture($taps.set(to: taps + 1))
      }
    }
  }

  /// `@RemoteState` in a style: storage for each control and each style that is drawn.
  @Suite struct ControlStyleStateTests {
    /// One style in both branches of a switch that a button turns over.
    private struct DialInEachBranch: RemoteView {
      @RemoteState private var showsSecond = false

      var body: some RemoteView {
        RemoteVStack(spacing: 0) {
          RemoteText("Turn").onTapGesture($showsSecond.toggle())
          RemoteSwitch(showsSecond) { showsSecond in
            if showsSecond { Dial { RemoteText("B") } } else { Dial { RemoteText("A") } }
          }
          .controlStyle(TapCountStyle<DialConfiguration>("Taps"))
        }
      }
    }

    @Test(arguments: [
      StateScenario(
        "one style on two controls keeps a state for each",
        taps: ["Taps 0"], texts: ["A", "Taps 1", "B", "Taps 0"]
      ) {
        AnyRemoteView(
          RemoteVStack(spacing: 0) {
            Dial { RemoteText("A") }
            Dial { RemoteText("B") }
          }
          .controlStyle(TapCountStyle<DialConfiguration>("Taps")))
      },
      StateScenario(
        "one style on two buttons keeps a state for each",
        taps: ["Taps 0"], texts: ["A", "Taps 1", "B", "Taps 0"]
      ) {
        AnyRemoteView(
          RemoteVStack(spacing: 0) {
            RemoteButton("A")
            RemoteButton("B")
          }
          .controlStyle(TapCountStyle<RemoteButtonStyleConfiguration>("Taps")))
      },
      StateScenario(
        "each style of a chain keeps its own state",
        taps: ["Near 0", "Near 1", "Far 0"], texts: ["A", "Far 1", "Near 2"]
      ) {
        AnyRemoteView(
          Dial { RemoteText("A") }
            .controlStyle(TapCountStyle<DialConfiguration>("Near"))
            .controlStyle(TapCountStyle<DialConfiguration>("Far")))
      },
      StateScenario(
        "one style value set twice keeps two states",
        taps: ["Taps 0"], texts: ["A", "Taps 1", "Taps 0"]
      ) { () -> AnyRemoteView in
        let style = TapCountStyle<DialConfiguration>("Taps")
        return AnyRemoteView(
          Dial { RemoteText("A") }.controlStyle(style).controlStyle(style))
      },
      StateScenario(
        "one style in two branches of a switch keeps a state for each",
        taps: ["Taps 0", "Turn"], texts: ["Turn", "B", "Taps 0"]
      ) { AnyRemoteView(DialInEachBranch()) },
    ])
    func aStyleKeepsAStateForEachControlItDraws(_ scenario: StateScenario) throws {
      try scenario.expectScreenAfterTaps()
    }
  }
#endif
