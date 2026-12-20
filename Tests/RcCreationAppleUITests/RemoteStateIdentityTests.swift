#if RemoteState
  import RcCreationAppleUI
  import RcWireOperations
  import Testing

  @testable import RcCreation

  /// `@RemoteState` follows SwiftUI's `@State`: each expected screen is what the same views, written
  /// with `@State`, show in NSHostingView on macOS 27.2.1 after the same taps.
  @Suite struct RemoteStateIdentityTests {
    /// Each insertion owns its state, and a binding passed down writes the owner's.
    @Test(arguments: [
      StateScenario(
        "two insertions of one view value keep two states",
        taps: ["Row"], controls: ["Row: On", "Row: Off"]
      ) { () -> AnyRemoteView in
        let row = SwitchRow(title: "Row")
        return AnyRemoteView(
          RemoteVStack(spacing: 0) {
            row
            row
          })
      },
      StateScenario(
        "children called with `$isOn:` write the owner's state for every reader",
        taps: ["Second"], controls: ["First: On", "Second: On"],
        texts: ["First", "Second", "Owner sees on"]
      ) { AnyRemoteView(SharedSwitchRows()) },
      StateScenario(
        "hiding and showing a branch keeps the parent's and a mounted sibling's state",
        taps: ["Sibling", "Parent", "Show", "Show"],
        controls: ["Show: On", "Sibling: On", "Branch: Off", "Parent: On"]
      ) { AnyRemoteView(BranchingScreen()) },
      StateScenario(
        "two properties set from one wrapper value are two states",
        taps: ["First 0"], texts: ["First 1", "Second 0"]
      ) { AnyRemoteView(TwoCountersFromOneWrapper()) },
      StateScenario(
        "a custom mirror that hides the state changes nothing",
        taps: ["Shown 0"], texts: ["Shown 1"]
      ) { AnyRemoteView(CounterShownIf(showsCounter: true)) },
      StateScenario(
        "state installs whichever value of the type is written first",
        taps: ["Shown 0"], texts: ["Placeholder", "Shown 1"]
      ) {
        AnyRemoteView(
          RemoteVStack(spacing: 0) {
            CounterShownIf(showsCounter: false)
            CounterShownIf(showsCounter: true)
          })
      },
    ])
    func stateFollowsSwiftUIIdentity(_ scenario: StateScenario) throws {
      try scenario.expectScreenAfterTaps()
    }

    /// SwiftUI installs `@State` in a view modifier, a button style and an enum view's payload,
    /// once per insertion (probes: "view modifier applied twice", "button style applied twice",
    /// and an enum view's direct, tuple, multi-payload and indirect payloads: all written).
    @Test(arguments: [
      StateScenario(
        "one view modifier value applied twice keeps two states",
        taps: ["Modifier"], controls: ["Modifier: On", "Modifier: Off"]
      ) { () -> AnyRemoteView in
        let modifier = SwitchBelow()
        return AnyRemoteView(
          RemoteVStack(spacing: 0) {
            RemoteText("A").modifier(modifier)
            RemoteText("B").modifier(modifier)
          })
      },
      StateScenario(
        "one button style drawing two buttons keeps a state per button",
        taps: ["Taps 0"], texts: ["A", "Taps 1", "B", "Taps 0"]
      ) {
        AnyRemoteView(
          RemoteVStack(spacing: 0) {
            RemoteButton("A")
            RemoteButton("B")
          }
          .buttonStyle(CountingButtonStyle()))
      },
      StateScenario(
        "an enum view's payload state, inserted twice, keeps two states",
        taps: ["Case 0"], texts: ["Case 1", "Case 0"]
      ) { () -> AnyRemoteView in
        let counter = CounterCase.counter(RemoteState(wrappedValue: 0))
        return AnyRemoteView(
          RemoteVStack(spacing: 0) {
            counter
            counter
          })
      },
      StateScenario(
        "state in a tuple payload is installed",
        taps: ["Tuple 0"], texts: ["Tuple 1"]
      ) { AnyRemoteView(TuplePayload.counter(title: "Tuple", RemoteState(wrappedValue: 0))) },
      StateScenario(
        "each case of a multi-payload enum installs its own payload",
        taps: ["Flag", "Count 0"], controls: ["Flag: On", "Count 1: ?"]
      ) {
        AnyRemoteView(
          RemoteVStack(spacing: 0) {
            SettingCase.flag(RemoteState(wrappedValue: false), title: "Flag")
            SettingCase.count(RemoteState(wrappedValue: 0))
            SettingCase.none
          })
      },
      StateScenario(
        "state in an indirect case's payload is installed",
        taps: ["Boxed 0"], texts: ["Boxed 1"]
      ) { AnyRemoteView(BoxedCounter.counter(RemoteState(wrappedValue: 0))) },
    ])
    func stateInstalledWhereSwiftUIInstallsIt(_ scenario: StateScenario) throws {
      try scenario.expectScreenAfterTaps()
    }

    /// Actions and controls write state, and play-time conditions, switches and text read it.
    @Test(arguments: [
      StateScenario(
        "integer, float and string slots are written by their bindings",
        taps: ["Add", "Add", "Rename"],
        texts: ["Add", "Rename", "Count 2", "Level 1.00", "Name Renamed"]
      ) { AnyRemoteView(Counters()) },
      StateScenario(
        "state drives play-time switches and negation, and actions write it",
        taps: ["Next", "Flip"], texts: ["Next", "Flip", "Tab 1", "Flipped off"]
      ) { AnyRemoteView(TabsAndNegation()) },
      StateScenario(
        "a float binding's set(to:) writes a constant", taps: ["Full"],
        texts: ["Full", "Level 1.00"]
      ) { AnyRemoteView(FloatConstantSetter()) },
      StateScenario(
        "a Bool binding's set(to: true) writes true", taps: ["On"],
        texts: ["On", "Off", "Lit"]
      ) { AnyRemoteView(BoolSetters()) },
      StateScenario(
        "a Bool binding's set(to: false) writes false", taps: ["On", "Off"],
        texts: ["On", "Off"]
      ) { AnyRemoteView(BoolSetters()) },
      StateScenario(
        "state seeded from never-installed state starts from that state's constant",
        taps: ["Count 3"], texts: ["Count 4", "Level 0.50", "Name Seed", "Seeded on"]
      ) { AnyRemoteView(SeededFromUninstalled()) },
      // SwiftUI: `State(initialValue:)` over never-installed states 3, false, 0.5 and "a" reads
      // `+ 1` as 4, `!` as true, `* 2` as 1.0 and `+ "b"` as "ab".
      StateScenario(
        "state seeded from an expression over never-installed state starts from its value",
        taps: [], texts: ["Count 4", "Level 1.00", "Converted 3.00", "Name ab", "Seeded on"]
      ) { AnyRemoteView(SeededFromUninstalledExpressions()) },
    ])
    func actionsAndControlsWriteState(_ scenario: StateScenario) throws {
      try scenario.expectScreenAfterTaps()
    }

    /// SwiftUI accepts state it never installs: a read gives the initial value and a write is
    /// dropped (probes: "optional State field", "tuple State field", "plain struct field holding
    /// a State", "State inside a plain struct payload", "read outside body", "write outside body").
    @Test(arguments: [
      StateScenario(
        "a binding taken outside the view's body",
        taps: ["Leaked"], controls: ["Leaked: On"]
      ) { AnyRemoteView(RemoteToggle("Leaked", isOn: LeakedState().binding)) },
      StateScenario(
        "state inside an optional field", taps: ["Field 0"], texts: ["Field 0"]
      ) {
        AnyRemoteView(
          CounterInside(field: Optional(StateFields.counter)) { $0 ?? StateFields.counter })
      },
      StateScenario(
        "state in a tuple field", taps: ["Field 0"], texts: ["Field 0"]
      ) { AnyRemoteView(CounterInside(field: (StateFields.counter, 1)) { $0.0 }) },
      StateScenario(
        "state in a plain struct field", taps: ["Field 0"], texts: ["Field 0"]
      ) { AnyRemoteView(CounterInside(field: CounterModel()) { $0.count }) },
      StateScenario(
        "state in a plain struct inside an enum view's payload",
        taps: ["Field 0"], texts: ["Field 0"]
      ) { AnyRemoteView(ModelCase.model(CounterModel())) },
      StateScenario(
        "float, string and Bool writes to never-installed state",
        taps: ["Level", "Name", "Light"],
        texts: ["Level", "Name", "Light", "Level 0.50", "Name Initial"]
      ) { AnyRemoteView(UninstalledSetters()) },
      StateScenario(
        "never-installed state starting from a host variable reads it",
        taps: ["Field 1"], texts: ["Field 1"]
      ) { AnyRemoteView(CounterInside(field: ComputedModel()) { $0.count }) },
      StateScenario(
        "a switch bound to never-installed state starting from a host variable shows it",
        taps: ["Computed"], controls: ["Computed: On"]
      ) {
        AnyRemoteView(RemoteToggle("Computed", isOn: ComputedSwitchModel().isOn.projectedValue))
      },
    ])
    func uninstalledStateReadsItsInitialValueAndDropsWrites(_ scenario: StateScenario) throws {
      try scenario.expectScreenAfterTaps()
    }

    /// SwiftUI drops a write to state it never installed, so such writes add nothing to a tap.
    @Test func writesToNeverInstalledStateAddNothingToATap() throws {
      let model = SettersModel()
      let writes = [
        StateFields.counter.projectedValue.set(to: 1), model.level.projectedValue.set(to: 1),
        model.name.projectedValue.set(to: "Renamed"), model.isOn.projectedValue.set(to: true),
        model.isOn.projectedValue.toggle(),
      ]

      let tapWithWrites = RemoteDocument.stateTestScreen { RemoteText("Tap").onTapGesture(writes) }
      let tapWithoutActions = RemoteDocument.stateTestScreen { RemoteText("Tap").onTapGesture([]) }

      #expect(try tapWithWrites.encode() == tapWithoutActions.encode())
    }

    /// Storage starts from a constant, so installing state whose initial value the player computes
    /// is refused, naming the declaration.
    @Test(arguments: [
      RefusedState(
        testDescription: "a wrapper's initial value computed while the document plays",
        error: .unsupportedContent(computedInitialRefusal(declaredAt: ComputedInitial.declaredAt))
      ) { AnyRemoteView(ComputedInitial()) },
      RefusedState(
        testDescription: "a directly stored state's computed initial value",
        error: .unsupportedContent(
          computedInitialRefusal(declaredAt: DirectComputedInitial.declaredAt))
      ) { AnyRemoteView(DirectComputedInitial()) },
    ])
    func computedInitialStateIsRefused(_ refused: RefusedState) {
      refused.expectRefusal()
    }

    /// A state's initial value is checked as the same value written directly is, installed or not.
    @Test(arguments: [
      RefusedState(
        testDescription: "a never-installed float state starting as NaN", error: .nonFiniteValue
      ) { AnyRemoteView(WidthFromUninstalled(width: .nan)) },
      RefusedState(
        testDescription: "a never-installed float state starting as infinity",
        error: .nonFiniteValue
      ) { AnyRemoteView(WidthFromUninstalled(width: .infinity)) },
      RefusedState(
        testDescription: "an installed float state starting as NaN", error: .nonFiniteValue
      ) { AnyRemoteView(InstalledLevel(level: .nan)) },
    ])
    func initialValueTheWireCannotHoldIsRefused(_ refused: RefusedState) {
      refused.expectRefusal()
    }

    /// Encoding installs state in its own copy: a boxed payload the caller still holds keeps its
    /// initial value, and encoding the same view again writes the same document.
    @Test func encodingLeavesAnIndirectPayloadUntouched() throws {
      let view = BoxedCounter.counter(RemoteState(wrappedValue: 0))
      let first = try RemoteDocument.stateTestScreen { view }.encode()

      let second = try RemoteDocument.stateTestScreen { view }.encode()
      guard case .counter(let counter) = view else { return }
      let outside = try ControlSessionProbe(
        RemoteDocument.stateTestScreen { RemoteText("Outside \(counter.wrappedValue)") })

      #expect(second == first)
      #expect(try outside.texts() == ["Outside 0"])
    }

    /// Installing state gives a boxed payload a box of its own and lets the shared one go, whether
    /// every field installs or a later one is refused. Written on this thread, so the check does not
    /// race `encode()`'s worker thread letting go of its content.
    @Test(arguments: [false, true])
    func encodingReleasesTheBoxedPayloadItCopies(laterFieldIsRefused: Bool) throws {
      weak var released: PayloadToken?

      do {
        let token = PayloadToken()
        released = token
        let view = BoxedWithToken.counter(
          RemoteState(wrappedValue: 0), token,
          RemoteState(wrappedValue: laterFieldIsRefused ? BoxedWithToken.clockTitle : "Title"))
        let writer = RemoteWriter(displayScale: 1)
        if laterFieldIsRefused {
          #expect(throws: RemoteEncodingError.self) { try writer.writeRoot(view) }
        } else {
          try writer.writeRoot(view)
        }
      }

      #expect(released == nil)
    }

    /// Layout reads never-installed state as its initial value: padding from one folds into a
    /// flexible spacer's least width exactly as the same literal padding does.
    @Test func layoutReadsNeverInstalledStateAsItsInitialValue() throws {
      let literal = RemoteDocument.stateTestScreen {
        PaddedSpacerRow(padding: RemoteFloat(PaddedSpacerRow.padding))
      }
      let fromState = RemoteDocument.stateTestScreen {
        PaddedSpacerRow(padding: RemoteState(wrappedValue: RemoteFloat(PaddedSpacerRow.padding)))
      }

      #expect(try fromState.encode() == literal.encode())
    }

    /// A binding that escapes one document's encoding names storage only that document has.
    @Test func bindingCapturedInAnotherDocumentIsRefused() throws {
      let capture = BindingCapture()
      _ = try RemoteDocument.stateTestScreen { BindingOwner(capture: capture) }.encode()
      let binding = try #require(capture.binding)

      let refusal =
        "RemoteState declared at \(BindingOwner.declaredAt) was installed by another document"
      #expect(throws: RemoteEncodingError.unsupportedContent(refusal)) {
        try RemoteDocument.stateTestScreen { RemoteText("\(binding.wrappedValue)") }.encode()
      }
    }

    /// The storage has no name, so a host cannot reach it by name, and encoding is deterministic.
    @Test func localStateIsUnnamedAndEncodesDeterministically() throws {
      func document() -> RemoteDocument {
        RemoteDocument.stateTestScreen {
          RemoteVStack(spacing: 0) {
            SwitchRow(title: "Left")
            SwitchRow(title: "Right")
          }
        }
      }

      let bytes = try document().encode()

      #expect(try bytes == document().encode())
      #expect(
        !(try WireDocument.load(from: bytes).operations.contains { $0.opCode == .namedVariable }))
    }

    /// A row looks for a spacer in a stateful view's body before that view's state is installed,
    /// and writes it as the same spacer written in place: the gap as padding (AndroidX
    /// RowLayout.java:395-404 at eea249910d72 shares leftover space without it), one slot.
    @Test func rowFindsASpacerInAStatefulBody() throws {
      let spacerInChild = RemoteDocument.stateTestScreen {
        RemoteHStack(spacing: RowWithShownSpacer.gap) {
          ShownSpacer()
          RemoteText("Fixed")
        }
      }

      #expect(
        try spacerInChild.encode()
          == RemoteDocument.stateTestScreen { RowWithShownSpacer() }.encode()
      )
    }

    /// AndroidX keeps state under ids below `Limits.MAX_STATE_DATA` (androidx 4cd983e9,
    /// Limits.java:39): storage up to id 9999 is accepted, and the state that would get id 10000 is
    /// refused, naming its declaration.
    @Test func stateIsRefusedFromAndroidXsStateIDLimit() throws {
      let androidXStateIDLimit = 10_000
      // Data ids start at `startId`; the red every counter shows takes one of them.
      let lastAcceptedCount = androidXStateIDLimit - Int(IdEncoding.startId) - 1

      _ = try RemoteDocument.stateTestScreen { UnreadCounters(count: lastAcceptedCount) }.encode()

      #expect(
        throws: RemoteEncodingError.unsupportedContent(
          "RemoteState declared at \(UnreadCounter.declaredAt) needs storage id "
            + "\(androidXStateIDLimit), past the \(androidXStateIDLimit) ids a player keeps state under"
        )
      ) {
        try RemoteDocument.stateTestScreen { UnreadCounters(count: lastAcceptedCount + 1) }.encode()
      }
    }

    /// SwiftUI installs a child's state when it first appears, from the parent's value then (probe:
    /// parent 3 → 7 while hidden, then shown: child 7). Storage starts at load, and no document
    /// operation captures a value at insertion, so the child starts from the parent's load value.
    @Test func childFirstShownAfterItsSeedChangedStartsFromTheLoadValue() throws {
      let probe = try ControlSessionProbe(RemoteDocument.stateTestScreen { HiddenSeededChild() })

      try probe.tap("parent 3")
      try probe.tap("Show")
      let texts = try probe.texts()

      #expect(texts.contains("parent 7"))
      #expect(texts.contains("child 3"))
      withKnownIssue("A child's state starts at load, not at its first insertion") {
        #expect(texts.contains("child 7"))
      }
    }

    /// SwiftUI: a removed branch's state is destroyed, so the reinserted child starts fresh
    /// (probe: "branch hidden then shown").
    @Test func branchReinsertedAtPlayTimeStartsFresh() throws {
      let probe = try ControlSessionProbe(RemoteDocument.stateTestScreen { BranchingScreen() })

      try probe.tap("Branch")
      let switchedOn = try probe.controls()
      try probe.tap("Show")
      let hidden = try probe.controls()
      try probe.tap("Show")
      let shownAgain = try probe.controls()

      #expect(switchedOn.contains("Branch: On"))
      #expect(!hidden.contains { $0.hasPrefix("Branch") })
      #expect(shownAgain.contains { $0.hasPrefix("Branch") })
      withKnownIssue("StateLayout branch reset needs a player change on the native and CMP players")
      {
        #expect(shownAgain.contains("Branch: Off"))
      }
    }
  }

  /// The refusal of a state declared at `declaredAt` whose initial value the player computes.
  private func computedInitialRefusal(declaredAt: String) -> String {
    "RemoteState declared at \(declaredAt) starts from a time-varying value (the clock, a "
      + "canvas's size or a scroll position) that no document operation captures at load"
  }

  /// A screen of views, the taps on it, and the controls and texts SwiftUI shows after them.
  struct StateScenario: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let taps: [String]
    let controls: [String]?
    let texts: [String]?
    let content: @Sendable () -> AnyRemoteView

    init(
      _ testDescription: String, taps: [String],
      controls: [String]? = nil, texts: [String]? = nil,
      content: @escaping @Sendable () -> AnyRemoteView
    ) {
      (self.testDescription, self.taps, self.content) = (testDescription, taps, content)
      (self.controls, self.texts) = (controls, texts)
    }
  }

  extension StateScenario {
    /// Plays the content, taps in order, and expects SwiftUI's controls and texts.
    func expectScreenAfterTaps() throws {
      let probe = try ControlSessionProbe(RemoteDocument.stateTestScreen { content() })

      for title in taps { try probe.tap(title) }

      if let controls { #expect(try probe.controls() == controls) }
      if let texts { #expect(try probe.texts() == texts) }
    }
  }

  /// Content whose state the writer refuses, and the error naming why.
  struct RefusedState: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let error: RemoteEncodingError
    let content: @Sendable () -> AnyRemoteView

    func expectRefusal() {
      #expect(throws: error) { try RemoteDocument.stateTestScreen { content() }.encode() }
    }
  }

  /// Storage in each of `count` views, none of them reading it, so only storage takes data ids.
  private struct UnreadCounters: RemoteView {
    let count: Int

    var body: some RemoteView { RemoteForEach(0..<count) { _ in UnreadCounter() } }
  }

  private struct UnreadCounter: RemoteView {
    static let declaredAt = "\(#fileID):\(#line + 1)"
    @RemoteState private var count = 7

    var body: some RemoteView { RemoteColor.red }
  }

  /// A parent whose state seeds a child shown only after a toggle.
  private struct HiddenSeededChild: RemoteView {
    @RemoteState private var count = 3
    @RemoteState private var showsChild = false

    var body: some RemoteView {
      RemoteVStack(spacing: 0) {
        RemoteButton("parent \(count)", action: $count.set(to: 7))
        RemoteToggle("Show", isOn: $showsChild)
        RemoteIf(showsChild) { SeededCounter(count) }
      }
    }
  }

  /// A button showing state seeded from `seed`, that increments it.
  private struct SeededCounter: RemoteView {
    @RemoteState private var count: RemoteInt

    init(_ seed: RemoteInt) { _count = RemoteState(wrappedValue: seed) }

    var body: some RemoteView { RemoteButton("child \(count)", action: $count.set(to: count + 1)) }
  }

  /// A switch and a line of text shown while it is on.
  private struct SwitchRow: RemoteView {
    let title: RemoteString
    @RemoteState private var isOn = false

    var body: some RemoteView {
      RemoteVStack(spacing: 0) {
        RemoteToggle(title, isOn: $isOn)
        RemoteIf(isOn) { RemoteText("\(title) is on") }
      }
    }
  }

  /// A child taking a wrapped parameter (SE-0293), so `$isOn:` calls `init(projectedValue:)`.
  private struct BoundSwitch: RemoteView {
    let title: RemoteString
    @RemoteBinding private var isOn: RemoteBool

    init(title: RemoteString, @RemoteBinding isOn: RemoteBool) {
      self.title = title
      self._isOn = _isOn
    }

    var body: some RemoteView { RemoteToggle(title, isOn: $isOn) }
  }

  private struct SharedSwitchRows: RemoteView {
    @RemoteState private var isOn = false

    var body: some RemoteView {
      RemoteVStack(spacing: 0) {
        BoundSwitch(title: "First", $isOn: $isOn)
        BoundSwitch(title: "Second", $isOn: $isOn)
        RemoteIf(isOn) { RemoteText("Owner sees on") }
      }
    }
  }

  private struct BranchingScreen: RemoteView {
    @RemoteState private var showsBranch = true
    @RemoteState private var parentIsOn = false

    var body: some RemoteView {
      RemoteVStack(spacing: 0) {
        RemoteToggle("Show", isOn: $showsBranch)
        SwitchRow(title: "Sibling")
        RemoteIf(showsBranch) { SwitchRow(title: "Branch") }
        RemoteToggle("Parent", isOn: $parentIsOn)
      }
    }
  }

  private struct Counters: RemoteView {
    /// A binary fraction, so two taps from 0.5 print exactly "1.00".
    static let levelStep = 0.25

    @RemoteState private var count = 0
    @RemoteState private var level = 0.5
    @RemoteState private var name = "Initial"

    var body: some RemoteView {
      RemoteVStack(spacing: 0) {
        RemoteButton(
          "Add", action: $count.set(to: count + 1),
          $level.set(to: level + RemoteFloat(Self.levelStep)))
        RemoteButton("Rename", action: $name.set(to: "Renamed"))
        RemoteText("Count \(count)")
        RemoteText("Level \(level, decimals: 2)")
        RemoteText("Name \(name)")
      }
    }
  }

  /// Two counters whose wrappers are copies of one value, as the SwiftUI probe sets them.
  private struct TwoCountersFromOneWrapper: RemoteView {
    @RemoteState private var first: RemoteInt
    @RemoteState private var second: RemoteInt

    init() {
      let zero = RemoteState(wrappedValue: RemoteInt(0))
      _first = zero
      _second = zero
    }

    var body: some RemoteView {
      RemoteVStack(spacing: 0) {
        RemoteButton("First \(first)", action: $first.set(to: first + 1))
        RemoteButton("Second \(second)", action: $second.set(to: second + 1))
      }
    }
  }

  /// A flexible spacer shown while its own state is on.
  private struct ShownSpacer: RemoteView {
    @RemoteState private var isShown = true

    var body: some RemoteView { RemoteSpacer().visible(if: isShown) }
  }

  /// A ``ShownSpacer`` written in place, with its state on the row's owner.
  private struct RowWithShownSpacer: RemoteView {
    /// A nonzero gap, which a row with a flexible child writes as padding.
    static let gap = 8.0

    @RemoteState private var isShown = true

    var body: some RemoteView {
      RemoteHStack(spacing: Self.gap) {
        RemoteSpacer().visible(if: isShown)
        RemoteText("Fixed")
      }
    }
  }

  /// A counter shown only for one value, behind a custom mirror that hides its state.
  private struct CounterShownIf: RemoteView, CustomReflectable {
    let showsCounter: Bool
    @RemoteState private var count = 0

    var body: some RemoteView {
      if showsCounter {
        RemoteButton("Shown \(count)", action: $count.set(to: count + 1))
      } else {
        RemoteText("Placeholder")
      }
    }

    var customMirror: Mirror { Mirror(self, children: ["kind": "debug"]) }
  }

  private struct TabsAndNegation: RemoteView {
    @RemoteState private var tab = 0
    @RemoteState private var flipped = true

    var body: some RemoteView {
      RemoteVStack(spacing: 0) {
        RemoteButton("Next", action: $tab.set(to: tab + 1))
        RemoteButton("Flip", action: $flipped.toggle())
        RemoteSwitch(tab, in: 0..<2) { index in RemoteText("Tab \(index)") }
        RemoteIf(!flipped) { RemoteText("Flipped off") }
      }
    }
  }

  /// A modifier adding a switch of its own below the content.
  private struct SwitchBelow: RemoteViewModifier {
    @RemoteState private var isOn = false

    func body(content: Content) -> some RemoteView {
      RemoteVStack(spacing: 0) {
        content
        RemoteToggle("Modifier", isOn: $isOn)
      }
    }
  }

  /// A style that counts the taps on a counter it draws below each button.
  private struct CountingButtonStyle: RemoteButtonStyle {
    @RemoteState private var taps = 0

    func makeBody(configuration: Configuration) -> some RemoteView {
      RemoteVStack(spacing: 0) {
        configuration.label
        RemoteText("Taps \(taps)").onTapGesture($taps.set(to: taps + 1))
      }
    }
  }

  /// A view whose only case carries its counter.
  private enum CounterCase: RemoteView {
    case counter(RemoteState<RemoteInt>)

    var body: some RemoteView {
      switch self {
      case .counter(let count):
        RemoteButton(
          "Case \(count.wrappedValue)", action: count.projectedValue.set(to: count.wrappedValue + 1)
        )
      }
    }
  }

  /// A counter carried in a tuple payload, after a title.
  private enum TuplePayload: RemoteView {
    case counter(title: String, RemoteState<RemoteInt>)

    var body: some RemoteView {
      switch self {
      case .counter(let title, let count):
        RemoteButton(
          "\(title) \(count.wrappedValue)",
          action: count.projectedValue.set(to: count.wrappedValue + 1))
      }
    }
  }

  /// Cases with different payloads and one without, so the enum may keep its tag in the payloads'
  /// spare bits.
  private enum SettingCase: RemoteView {
    case flag(RemoteState<RemoteBool>, title: String)
    case count(RemoteState<RemoteInt>)
    case none

    var body: some RemoteView {
      switch self {
      case .flag(let isOn, let title): RemoteToggle(RemoteString(title), isOn: isOn.projectedValue)
      case .count(let count):
        RemoteButton(
          "Count \(count.wrappedValue)",
          action: count.projectedValue.set(to: count.wrappedValue + 1))
      case .none: EmptyRemoteView()
      }
    }
  }

  /// A counter in a boxed payload.
  private indirect enum BoxedCounter: RemoteView {
    case counter(RemoteState<RemoteInt>)

    var body: some RemoteView {
      switch self {
      case .counter(let count):
        RemoteButton(
          "Boxed \(count.wrappedValue)",
          action: count.projectedValue.set(to: count.wrappedValue + 1))
      }
    }
  }

  private struct LeakedState {
    @RemoteState private var isOn = true

    var binding: RemoteBinding<RemoteBool> { $isOn }
  }

  /// A counter the views below hold in places that are not state declarations.
  private enum StateFields {
    static let counter = RemoteState(wrappedValue: RemoteInt(0))
  }

  /// A counter button over a counter held inside another field type, which SwiftUI does not
  /// install.
  private struct CounterInside<Field: Sendable>: RemoteView {
    let field: Field
    let counter: @Sendable (Field) -> RemoteState<RemoteInt>

    var body: some RemoteView {
      let count = counter(field)
      RemoteButton(
        "Field \(count.wrappedValue)", action: count.projectedValue.set(to: count.wrappedValue + 1))
    }
  }

  /// A plain struct, not a view, holding a counter.
  private struct CounterModel: Sendable {
    let count = RemoteState(wrappedValue: RemoteInt(0))
  }

  /// A plain struct, not a view, holding a counter that starts from a host variable.
  private struct ComputedModel: Sendable {
    let count = RemoteState(wrappedValue: RemoteInt(RemoteVariable("initialCount", default: 1)))
  }

  /// Buttons writing a constant to a Bool state, and a text shown while it holds.
  private struct BoolSetters: RemoteView {
    @RemoteState private var isOn = false

    var body: some RemoteView {
      RemoteVStack(spacing: 0) {
        RemoteButton("On", action: $isOn.set(to: true))
        RemoteButton("Off", action: $isOn.set(to: false))
        RemoteIf(isOn) { RemoteText("Lit") }
      }
    }
  }

  /// States of each value type, in a plain struct that is never installed.
  private struct SettersModel: Sendable {
    let level = RemoteState(wrappedValue: RemoteFloat(0.5))
    let name = RemoteState(wrappedValue: RemoteString("Initial"))
    let isOn = RemoteState(wrappedValue: RemoteBool(false))
  }

  /// Buttons writing never-installed states, which SwiftUI drops.
  private struct UninstalledSetters: RemoteView {
    /// A binary fraction, so a write that lands would print exactly.
    static let levelStep = 0.25

    let model = SettersModel()

    var body: some RemoteView {
      let (level, name, isOn) = (model.level, model.name, model.isOn)
      RemoteVStack(spacing: 0) {
        RemoteButton(
          "Level",
          action: level.projectedValue.set(to: level.wrappedValue + RemoteFloat(Self.levelStep)))
        RemoteButton("Name", action: name.projectedValue.set(to: "Renamed"))
        RemoteButton("Light", action: isOn.projectedValue.set(to: true))
        RemoteText("Level \(level.wrappedValue, decimals: 2)")
        RemoteText("Name \(name.wrappedValue)")
        RemoteIf(isOn.wrappedValue) { RemoteText("Lit") }
      }
    }
  }

  /// Never-installed states whose values seed another view's states.
  private struct SeedModel: Sendable {
    let count = RemoteState(wrappedValue: RemoteInt(3))
    let level = RemoteState(wrappedValue: RemoteFloat(0.5))
    let name = RemoteState(wrappedValue: RemoteString("Seed"))
    let isOn = RemoteState(wrappedValue: RemoteBool(true))
  }

  /// States starting from the values of never-installed states, as `State(initialValue:)` would.
  private struct SeededFromUninstalled: RemoteView {
    @RemoteState private var count: RemoteInt
    @RemoteState private var level: RemoteFloat
    @RemoteState private var name: RemoteString
    @RemoteState private var isOn: RemoteBool

    init() {
      let seeds = SeedModel()
      _count = RemoteState(wrappedValue: seeds.count.wrappedValue)
      _level = RemoteState(wrappedValue: seeds.level.wrappedValue)
      _name = RemoteState(wrappedValue: seeds.name.wrappedValue)
      _isOn = RemoteState(wrappedValue: seeds.isOn.wrappedValue)
    }

    var body: some RemoteView {
      RemoteVStack(spacing: 0) {
        RemoteButton("Count \(count)", action: $count.set(to: count + 1))
        RemoteText("Level \(level, decimals: 2)")
        RemoteText("Name \(name)")
        RemoteIf(isOn) { RemoteText("Seeded on") }
      }
    }
  }

  /// A frame whose width is a never-installed state's value.
  private struct WidthFromUninstalled: RemoteView {
    let width: Double

    var body: some RemoteView {
      let state = RemoteState(wrappedValue: RemoteFloat(width))
      RemoteText("Sized").frame(width: state.wrappedValue)
    }
  }

  /// An installed float state shown as text.
  private struct InstalledLevel: RemoteView {
    @RemoteState private var level: RemoteFloat

    init(level: Double) { _level = RemoteState(wrappedValue: RemoteFloat(level)) }

    var body: some RemoteView { RemoteText("Level \(level, decimals: 2)") }
  }

  /// A view whose payload is a plain struct holding a counter.
  private enum ModelCase: RemoteView {
    case model(CounterModel)

    var body: some RemoteView {
      switch self {
      case .model(let model): CounterInside(field: model) { $0.count }
      }
    }
  }

  private struct ComputedInitial: RemoteView {
    static let declaredAt = "\(#fileID):\(#line + 1)"
    @RemoteState private var isOn = RemoteInt(.hour) > 12

    var body: some RemoteView { RemoteToggle("Computed", isOn: $isOn) }
  }

  /// A `RemoteState` stored without the wrapper syntax, starting from the clock.
  private struct DirectComputedInitial: RemoteView {
    static let declaredAt = "\(#fileID):\(#line + 1)"
    let counter = RemoteState(wrappedValue: RemoteInt(.hour))

    var body: some RemoteView { RemoteText("\(counter.wrappedValue)") }
  }

  /// The binding a ``BindingOwner`` handed out while one document was encoded, on the writer's thread.
  private final class BindingCapture: @unchecked Sendable {
    var binding: RemoteBinding<RemoteInt>?
  }

  private struct BindingOwner: RemoteView {
    static let declaredAt = "\(#fileID):\(#line + 1)"
    @RemoteState private var count = 0
    let capture: BindingCapture

    var body: some RemoteView {
      capture.binding = $count
      return RemoteText("\(count)")
    }
  }

  /// Never-installed states whose expressions seed another view's states.
  private struct ExpressionSeedModel: Sendable {
    let count = RemoteState(wrappedValue: RemoteInt(3))
    let level = RemoteState(wrappedValue: RemoteFloat(0.5))
    let name = RemoteState(wrappedValue: RemoteString("a"))
    let isOn = RemoteState(wrappedValue: RemoteBool(false))
  }

  /// States starting from expressions over never-installed states, as `State(initialValue:)` would.
  private struct SeededFromUninstalledExpressions: RemoteView {
    @RemoteState private var count: RemoteInt
    @RemoteState private var level: RemoteFloat
    @RemoteState private var converted: RemoteFloat
    @RemoteState private var name: RemoteString
    @RemoteState private var isOn: RemoteBool

    init() {
      let seeds = ExpressionSeedModel()
      _count = RemoteState(wrappedValue: seeds.count.wrappedValue + 1)
      _level = RemoteState(wrappedValue: seeds.level.wrappedValue * 2)
      _converted = RemoteState(wrappedValue: RemoteFloat(seeds.count.wrappedValue))
      _name = RemoteState(wrappedValue: seeds.name.wrappedValue + "b")
      _isOn = RemoteState(wrappedValue: !seeds.isOn.wrappedValue)
    }

    var body: some RemoteView {
      RemoteVStack(spacing: 0) {
        RemoteText("Count \(count)")
        RemoteText("Level \(level, decimals: 2)")
        RemoteText("Converted \(converted, decimals: 2)")
        RemoteText("Name \(name)")
        RemoteIf(isOn) { RemoteText("Seeded on") }
      }
    }
  }

  /// A plain struct, not a view, holding a switch's state that starts from a host variable.
  private struct ComputedSwitchModel: Sendable {
    let isOn = RemoteState(wrappedValue: RemoteBool(RemoteVariable("hostIsOn", default: true)))
  }

  /// An object whose release shows that encoding kept no reference to the payload holding it.
  private final class PayloadToken: Sendable {}

  /// A counter boxed with an object and a title, so installing the title can fail after the counter.
  private indirect enum BoxedWithToken: RemoteView {
    /// A title formatting the clock, which only the playing player knows.
    static let clockTitle: RemoteString = "\(RemoteFloat(.hour))"

    case counter(RemoteState<RemoteInt>, PayloadToken, RemoteState<RemoteString>)

    var body: some RemoteView {
      switch self {
      case .counter(let count, _, let title):
        RemoteText("\(title.wrappedValue) \(count.wrappedValue)")
      }
    }
  }

  /// A row with a flexible spacer padded on both sides.
  private struct PaddedSpacerRow: RemoteView {
    /// Padding on each side of the spacer, in points.
    static let padding = 6.0
    /// The spacer's own least width, in points.
    static let spacerMinLength = 8.0

    let padding: RemoteFloat

    init(padding: RemoteFloat) { self.padding = padding }

    init(padding: RemoteState<RemoteFloat>) { self.padding = padding.wrappedValue }

    var body: some RemoteView {
      RemoteHStack(spacing: 0) {
        RemoteSpacer(minLength: Self.spacerMinLength).padding(.horizontal, padding)
        RemoteText("Fixed")
      }
    }
  }

  /// A button writing a constant to a float state, and the state as text.
  private struct FloatConstantSetter: RemoteView {
    @RemoteState private var level = 0.5

    var body: some RemoteView {
      RemoteVStack(spacing: 0) {
        RemoteButton("Full", action: $level.set(to: 1))
        RemoteText("Level \(level, decimals: 2)")
      }
    }
  }
#endif
