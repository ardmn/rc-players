import RcCreation
import RcCreationAppleUI
import RcWireOperations
import Testing

/// `@RemoteState` follows SwiftUI's `@State` identity. Each expected screen is what the same views
/// show in a mounted SwiftUI hierarchy (NSHostingView, macOS 27.2, state written from inside the
/// view) after the same taps.
@Suite struct RemoteStateIdentityTests {
  /// Each insertion owns its state, and a binding passed down writes the owner's.
  @Test(arguments: [
    StateScenario(
      "two insertions of one view value keep two states",
      taps: [("Row", 0)], controls: ["Row: On", "Row: Off"]
    ) {
      let row = SwitchRow(title: "Row")
      return AnyRemoteView(
        RemoteVStack(spacing: 0) {
          row
          row
        })
    },
    StateScenario(
      "children called with `$isOn:` write the owner's state for every reader",
      taps: [("Second", 0)], controls: ["First: On", "Second: On"],
      texts: ["First", "Second", "Owner sees on"]
    ) { AnyRemoteView(SharedSwitchRows()) },
    StateScenario(
      "hiding and showing a branch keeps the parent's and a mounted sibling's state",
      taps: [("Sibling", 0), ("Parent", 0), ("Show", 0), ("Show", 0)],
      controls: ["Show: On", "Sibling: On", "Branch: Off", "Parent: On"]
    ) { AnyRemoteView(BranchingScreen()) },
    StateScenario(
      "two properties set from one wrapper value are two states",
      taps: [("First 0", 0)], texts: ["First 1", "Second 0"]
    ) { AnyRemoteView(TwoCountersFromOneWrapper()) },
    StateScenario(
      "a custom mirror that hides the state changes nothing",
      taps: [("Shown 0", 0)], texts: ["Shown 1"]
    ) { AnyRemoteView(CounterShownIf(showsCounter: true)) },
    StateScenario(
      "state installs whichever value of the type is written first",
      taps: [("Shown 0", 0)], texts: ["Placeholder", "Shown 1"]
    ) {
      AnyRemoteView(
        RemoteVStack(spacing: 0) {
          CounterShownIf(showsCounter: false)
          CounterShownIf(showsCounter: true)
        })
    },
    StateScenario(
      "a toggle's label keeps its state when the switch flips",
      // The first "Count 0" control is the toggle row, titled by its label; the second is the
      // button inside that label.
      taps: [("Count 0", 1), ("Airplane", 0)],
      controls: ["Count 1: On", "Count 1: ?", "Airplane: On"]
    ) {
      let airplane = RemoteVariable("airplane", default: false)
      return AnyRemoteView(
        RemoteVStack(spacing: 0) {
          RemoteToggle(isOn: RemoteBinding(airplane)) { CounterLabel() }
          RemoteToggle("Airplane", isOn: airplane)
        })
    },
  ])
  func stateFollowsSwiftUIIdentity(_ scenario: StateScenario) throws {
    try scenario.expectScreenAfterTaps()
  }

  /// Actions and controls write state, and play-time conditions, switches and text read it.
  @Test(arguments: [
    StateScenario(
      "integer and float slots are set from expressions over their own values",
      taps: [("Add", 0), ("Add", 0)],
      texts: ["Add", "Copy", "Count 2", "Level 1.00", "Name Initial"]
    ) { AnyRemoteView(Counters()) },
    StateScenario(
      "a string slot keeps the text built when its action ran",
      taps: [("Add", 0), ("Copy", 0), ("Add", 0)],
      texts: ["Add", "Copy", "Count 2", "Level 1.00", "Name after 1"]
    ) { AnyRemoteView(Counters()) },
    StateScenario(
      "state drives play-time switches and negation, and actions write it",
      taps: [("Next", 0), ("Flip", 0)], texts: ["Next", "Flip", "Tab 1", "Flipped off"]
    ) { AnyRemoteView(TabsAndNegation()) },
    StateScenario(
      "Toggle(isOn:label:) writes its binding",
      taps: [("Airplane Mode", 0)], texts: ["Airplane Mode", "Flying"]
    ) { AnyRemoteView(LabelledSwitch()) },
  ])
  func actionsAndControlsWriteState(_ scenario: StateScenario) throws {
    try scenario.expectScreenAfterTaps()
  }

  /// Every read of state the writer did not install is refused, naming the declaration, so no
  /// write can land on a shared constant.
  @Test(arguments: [
    RefusedState(
      testDescription:
        "a read outside the view's body, which SwiftUI answers with a runtime warning",
      error: .stateOutsideView(declaredAt: LeakedState.declaredAt)
    ) { AnyRemoteView(RemoteToggle("Leaked", isOn: LeakedState().binding)) },
    RefusedState(
      testDescription: "a class view: SwiftUI installs state only in a struct",
      error: .stateOutsideView(declaredAt: ClassCounter.declaredAt)
    ) { AnyRemoteView(ClassCounter()) },
    RefusedState(
      testDescription: "state inside an optional field",
      error: .stateOutsideView(declaredAt: StateFields.declaredAt)
    ) {
      AnyRemoteView(CounterInside(field: Optional(StateFields.counter)) { $0?.wrappedValue ?? 0 })
    },
    RefusedState(
      testDescription: "state in a tuple field, which SwiftUI does not install either",
      error: .stateOutsideView(declaredAt: StateFields.declaredAt)
    ) { AnyRemoteView(CounterInside(field: (StateFields.counter, 1)) { $0.0.wrappedValue }) },
    RefusedState(
      testDescription: "state in an enum field, which SwiftUI does not install either",
      error: .stateOutsideView(declaredAt: StateFields.declaredAt)
    ) {
      AnyRemoteView(
        CounterInside(field: CounterHolder.counter(StateFields.counter)) { holder in
          switch holder {
          case .counter(let count): count.wrappedValue
          }
        })
    },
    RefusedState(
      testDescription: "state in a plain struct field, which SwiftUI does not install either",
      error: .stateOutsideView(declaredAt: CounterModel.declaredAt)
    ) { AnyRemoteView(CounterInModel()) },
    RefusedState(
      testDescription: "state in an enum view's payload, not installed yet",
      error: .stateOutsideView(declaredAt: StateFields.declaredAt)
    ) { AnyRemoteView(CounterCase.counter(StateFields.counter)) },
    RefusedState(
      testDescription: "state in a view modifier, not installed yet",
      error: .stateOutsideView(declaredAt: SwitchBelow.declaredAt)
    ) { AnyRemoteView(RemoteText("A").modifier(SwitchBelow())) },
    RefusedState(
      testDescription: "state in a button style, which SwiftUI installs: not installed yet",
      error: .stateOutsideView(declaredAt: CountingButtonStyle.declaredAt)
    ) { AnyRemoteView(RemoteButton("Styled").buttonStyle(CountingButtonStyle())) },
  ])
  func uninstalledStateIsRefusedWhenRead(_ refused: RefusedState) {
    refused.expectRefusal()
  }

  /// A slot starts from a constant, so an initial value the player computes is refused.
  @Test(arguments: [
    RefusedState(
      testDescription: "a wrapper's initial value computed while the document plays",
      error: .nonConstantInitialState(declaredAt: ComputedInitial.declaredAt)
    ) { AnyRemoteView(ComputedInitial()) },
    RefusedState(
      testDescription: "a directly stored state's computed initial value",
      error: .nonConstantInitialState(declaredAt: DirectComputedInitial.declaredAt)
    ) { AnyRemoteView(DirectComputedInitial()) },
  ])
  func computedInitialStateIsRefused(_ refused: RefusedState) {
    refused.expectRefusal()
  }

  /// A text setter cannot read a slot an earlier action of the same tap wrote, as with variables.
  @Test func textSetterReadingAnEarlierStateWriteIsRefused() {
    #expect(throws: RemoteEncodingError.textSetterReadsEarlierWrite) {
      try RemoteDocument.stateTestScreen { SetterReadingAnEarlierWrite() }.encode()
    }
  }

  /// A binding that escapes one document's encoding reads a slot of that document only.
  @Test func bindingCapturedInAnotherDocumentIsRefused() throws {
    let capture = BindingCapture()
    _ = try RemoteDocument.stateTestScreen { BindingOwner(capture: capture) }.encode()
    let binding = try #require(capture.binding)

    #expect(throws: RemoteEncodingError.stateOutsideView(declaredAt: BindingOwner.declaredAt)) {
      try RemoteDocument.stateTestScreen { RemoteText("\(binding.wrappedValue)") }.encode()
    }
  }

  /// The slot has no name, so a host can neither see nor write it, and encoding is deterministic.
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
      try spacerInChild.encode() == RemoteDocument.stateTestScreen { RowWithShownSpacer() }.encode())
  }

  /// SwiftUI: a removed branch's state is destroyed, so the reinserted child starts fresh.
  @Test func branchReinsertedAtPlayTimeStartsFresh() throws {
    let probe = try ControlSessionProbe(RemoteDocument.stateTestScreen { BranchingScreen() })
    try probe.tap("Branch")

    try probe.tap("Show")
    try probe.tap("Show")

    let toggles = try probe.controls()
    withKnownIssue("StateLayout branch reset needs a player change on the native and CMP players") {
      #expect(toggles.contains("Branch: Off"))
    }
  }
}

/// A screen of views, the taps on it, and the controls and texts SwiftUI shows after them.
struct StateScenario: Sendable, CustomTestStringConvertible {
  let testDescription: String
  let taps: [(title: String, occurrence: Int)]
  let controls: [String]?
  let texts: [String]?
  let content: @Sendable () -> AnyRemoteView

  init(
    _ testDescription: String, taps: [(title: String, occurrence: Int)],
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

    for (title, occurrence) in taps { try probe.tap(title, occurrence: occurrence) }

    if let controls { #expect(try probe.controls() == controls) }
    if let texts { #expect(try probe.texts() == texts) }
  }
}

/// Content that reads state the writer refuses, and the error naming why.
struct RefusedState: Sendable, CustomTestStringConvertible {
  let testDescription: String
  let error: RemoteEncodingError
  let content: @Sendable () -> AnyRemoteView

  func expectRefusal() {
    #expect(throws: error) { try RemoteDocument.stateTestScreen { content() }.encode() }
  }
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
        "Add", action: .set($count, to: count + 1),
        .set($level, to: level + RemoteFloat(Self.levelStep)))
      RemoteButton("Copy", action: .set($name, to: "after \(count)"))
      RemoteText("Count \(count)")
      RemoteText("Level \(level, decimals: 2)")
      RemoteText("Name \(name)")
    }
  }
}

/// Two counters whose wrappers are copies of one value, as the SwiftUI comparison sets them.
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
      RemoteButton("First \(first)", action: .set($first, to: first + 1))
      RemoteButton("Second \(second)", action: .set($second, to: second + 1))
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
      RemoteButton("Shown \(count)", action: .set($count, to: count + 1))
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
      RemoteButton("Next", action: .set($tab, to: tab + 1))
      RemoteButton("Flip", action: .toggle($flipped))
      RemoteSwitch(tab, in: 0..<2) { index in RemoteText("Tab \(index)") }
      RemoteIf(!flipped) { RemoteText("Flipped off") }
    }
  }
}

private struct LabelledSwitch: RemoteView {
  @RemoteState private var isOn = false

  var body: some RemoteView {
    RemoteVStack(spacing: 0) {
      RemoteToggle(isOn: $isOn) { RemoteText("Airplane Mode") }
      RemoteIf(isOn) { RemoteText("Flying") }
    }
  }
}

/// A label with its own counter, tapped through its button.
private struct CounterLabel: RemoteView {
  @RemoteState private var count = 0

  var body: some RemoteView {
    RemoteButton("Count \(count)", action: .set($count, to: count + 1))
  }
}

private struct LeakedState {
  static let declaredAt = "\(#fileID):\(#line + 1)"
  @RemoteState private var isOn = false

  var binding: RemoteBinding<RemoteBool> { $isOn }
}

/// A class view with a counter: SwiftUI installs state only in structs.
private final class ClassCounter: RemoteView, @unchecked Sendable {
  static let declaredAt = "\(#fileID):\(#line + 1)"
  @RemoteState private var count = 0

  var body: some RemoteView {
    RemoteButton("Class \(count)", action: .set($count, to: count + 1))
  }
}

/// A counter the views below hold in places that are not state declarations.
private enum StateFields {
  static let declaredAt = "\(#fileID):\(#line + 1)"
  static let counter = RemoteState(wrappedValue: RemoteInt(0))
}

/// A counter held inside another field type, which is not a state declaration.
private struct CounterInside<Field: Sendable>: RemoteView {
  let field: Field
  let counter: @Sendable (Field) -> RemoteInt

  var body: some RemoteView { RemoteText("\(counter(field))") }
}

private enum CounterHolder { case counter(RemoteState<RemoteInt>) }

/// A plain struct, not a view, holding a counter.
private struct CounterModel {
  static let declaredAt = "\(#fileID):\(#line + 1)"
  @RemoteState var count = 0
}

private struct CounterInModel: RemoteView {
  let model = CounterModel()

  var body: some RemoteView { RemoteText("\(model.count)") }
}

/// A view whose only case holds a counter.
private enum CounterCase: RemoteView {
  case counter(RemoteState<RemoteInt>)

  var body: some RemoteView {
    switch self {
    case .counter(let count): RemoteText("\(count.wrappedValue)")
    }
  }
}

private struct SwitchBelow: RemoteViewModifier {
  static let declaredAt = "\(#fileID):\(#line + 1)"
  @RemoteState private var isOn = false

  func body(content: Content) -> some RemoteView {
    RemoteVStack(spacing: 0) {
      content
      RemoteToggle("Modifier", isOn: $isOn)
    }
  }
}

/// A style that counts the taps on each button it draws.
private struct CountingButtonStyle: RemoteButtonStyle {
  static let declaredAt = "\(#fileID):\(#line + 1)"
  @RemoteState private var taps = 0

  func makeBody(configuration: Configuration) -> some RemoteView {
    RemoteVStack(spacing: 0) {
      configuration.label
      RemoteText("\(taps)")
    }
  }
}

private struct ComputedInitial: RemoteView {
  static let declaredAt = "\(#fileID):\(#line + 1)"
  @RemoteState private var isOn = RemoteBool(RemoteVariable("host", default: true)) && true

  var body: some RemoteView { RemoteToggle("Computed", isOn: $isOn) }
}

/// A `RemoteState` stored without the wrapper syntax, starting from a host variable.
private struct DirectComputedInitial: RemoteView {
  static let declaredAt = "\(#fileID):\(#line + 1)"
  let counter = RemoteState(wrappedValue: RemoteInt(RemoteVariable("initialCount", default: 1)))

  var body: some RemoteView { RemoteText("\(counter.wrappedValue)") }
}

/// Writes its count, then text computed from it, in one tap.
private struct SetterReadingAnEarlierWrite: RemoteView {
  @RemoteState private var count = 0
  @RemoteState private var text = "Idle"

  var body: some RemoteView {
    RemoteText(text).onTapGesture(.set($count, to: count + 1), .set($text, to: "Count \(count)"))
  }
}

/// The binding a ``BindingOwner`` handed out while one document was encoded, on the test's thread.
private final class BindingCapture: @unchecked Sendable {
  var binding: RemoteBinding<RemoteInt>?
}

private struct BindingOwner: RemoteView {
  static let declaredAt = "\(#fileID):\(#line + 1)"
  @RemoteState private var count = 0
  let capture: BindingCapture

  var body: some RemoteView {
    let _ = capture.binding = $count
    RemoteText("\(count)")
  }
}
