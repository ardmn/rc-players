#if RemoteState
  import RcCreation
  import RcCreationAppleUI
  import Testing

  /// `@RemoteState` in the built-in style of a client's control: storage for each control it draws.
  @Suite struct ControlStyleBuiltInStateTests {
    /// Three counters: one with no style around it, and two inside a style that counts nothing.
    private struct CountersInAndOutOfAStyle: RemoteView {
      var body: some RemoteView {
        RemoteVStack(spacing: 0) {
          TapCounter(title: "Alone")
          RemoteVStack(spacing: 0) {
            TapCounter(title: "Automatic")
              .controlStyle(RemoteAutomaticStyle<TapCounterConfiguration>())
            TapCounter(title: "Styled")
          }
          .controlStyle(AlwaysZeroStyle())
        }
      }
    }

    @Test(arguments: [
      StateScenario(
        "before a tap every counter reads 0",
        taps: [], texts: ["Alone 0", "Automatic 0", "Styled 0"]
      ) { AnyRemoteView(CountersInAndOutOfAStyle()) },
      StateScenario(
        "a tap on the counter alone leaves the automatic one",
        taps: ["Alone 0"], texts: ["Alone 1", "Automatic 0", "Styled 0"]
      ) { AnyRemoteView(CountersInAndOutOfAStyle()) },
      StateScenario(
        "a tap on the automatic counter leaves the one alone",
        taps: ["Alone 0", "Automatic 0"], texts: ["Alone 1", "Automatic 1", "Styled 0"]
      ) { AnyRemoteView(CountersInAndOutOfAStyle()) },
    ])
    func automaticCountsInsideAStyleThatDoesNot(_ scenario: StateScenario) throws {
      try scenario.expectScreenAfterTaps()
    }

    @Test(arguments: [
      StateScenario(
        "two controls side by side",
        taps: ["A 0", "A 1", "B 0"], texts: ["A 2", "B 1"]
      ) {
        AnyRemoteView(
          RemoteVStack(spacing: 0) {
            TapCounter(title: "A")
            TapCounter(title: "B")
          })
      },
      StateScenario(
        "one control value inserted twice",
        taps: ["A 0"], texts: ["A 1", "A 0"]
      ) { () -> AnyRemoteView in
        let counter = TapCounter(title: "A")
        return AnyRemoteView(
          RemoteVStack(spacing: 0) {
            counter
            counter
          })
      },
      StateScenario(
        "the controls of a RemoteForEach",
        taps: ["B 0"], texts: ["A 0", "B 1", "C 0"]
      ) {
        AnyRemoteView(
          RemoteVStack(spacing: 0) {
            RemoteForEach(["A", "B", "C"]) { title in TapCounter(title: title) }
          })
      },
      StateScenario(
        "two controls whose style adds to the built-in one",
        taps: ["B 0"], texts: ["A 0", "B 1"]
      ) {
        AnyRemoteView(
          RemoteVStack(spacing: 0) {
            TapCounter(title: "A")
            TapCounter(title: "B")
          }
          .controlStyle(PaddedCounterStyle()))
      },
    ])
    func theBuiltInStyleKeepsAStateForEachControl(_ scenario: StateScenario) throws {
      try scenario.expectScreenAfterTaps()
    }

    @Test func aStyleOnEachElementOfAForEachKeepsItsOwnState() throws {
      let scenario = StateScenario(
        "the second of three dials is tapped",
        taps: ["B 0"], texts: ["Dial", "A 0", "Dial", "B 1", "Dial", "C 0"]
      ) {
        AnyRemoteView(
          RemoteVStack(spacing: 0) {
            RemoteForEach(["A", "B", "C"]) { title in
              Dial { RemoteText("Dial") }.controlStyle(TapCountStyle<DialConfiguration>(title))
            }
          })
      }

      try scenario.expectScreenAfterTaps()
    }

    @Test func aStyleAroundAForEachKeepsAStateForEachElement() throws {
      let scenario = StateScenario(
        "the first of three dials is tapped",
        taps: ["Taps 0"], texts: ["A", "Taps 1", "B", "Taps 0", "C", "Taps 0"]
      ) {
        AnyRemoteView(
          RemoteVStack(spacing: 0) {
            RemoteForEach(["A", "B", "C"]) { title in Dial { RemoteText("\(title)") } }
          }
          .controlStyle(TapCountStyle<DialConfiguration>("Taps")))
      }

      try scenario.expectScreenAfterTaps()
    }
  }

  /// What the styles of a ``TapCounter`` draw.
  private struct TapCounterConfiguration: RemoteStyleConfiguration {
    let title: String

    static var builtInStyle: CountingStyle { CountingStyle() }
  }

  /// A client's own control that shows its title and a number.
  private struct TapCounter: RemoteView {
    let title: String

    var body: some RemoteView { RemoteStyledView(TapCounterConfiguration(title: title)) }
  }

  /// The built-in look: the number is how often the control was tapped.
  private struct CountingStyle: RemoteStyle {
    @RemoteState private var taps = 0

    func makeBody(configuration: TapCounterConfiguration) -> some RemoteView {
      RemoteText("\(configuration.title) \(taps)").onTapGesture($taps.set(to: taps + 1))
    }
  }

  /// Draws the control without a state, so its number stays 0.
  private struct AlwaysZeroStyle: RemoteStyle {
    func makeBody(configuration: TapCounterConfiguration) -> some RemoteView {
      RemoteText("\(configuration.title) 0")
    }
  }

  /// Draws the control as the style around does, with a padding.
  private struct PaddedCounterStyle: RemoteStyle {
    func makeBody(configuration: TapCounterConfiguration) -> some RemoteView {
      RemoteStyledView(configuration).padding(4)
    }
  }
#endif
