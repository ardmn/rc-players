import Foundation
import RcCreation
import RcCreationAppleUI
import RcWireOperations
import Testing

/// `@RemoteState` follows SwiftUI's `@State` identity. Each expectation is what the same views do
/// in a mounted SwiftUI hierarchy (NSHostingView, macOS 27.2, state written from inside the view).
@Suite struct RemoteStateIdentityTests {
  /// SwiftUI: one view value inserted twice keeps two states.
  @Test func twoInsertionsOfOneViewValueAreIndependent() throws {
    let row = SwitchRow(title: "Row")
    let probe = try ControlSessionProbe(
      RemoteDocument.stateTestScreen {
        RemoteVStack(spacing: 0) {
          row
          row
        }
      })

    try probe.tap("Row", occurrence: 0)

    #expect(try probe.controls() == ["Row: On", "Row: Off"])
  }

  /// SwiftUI: children given `$isOn` write the owner's state, which every reader sees.
  @Test func passedBindingsShareTheOwnersState() throws {
    let probe = try ControlSessionProbe(
      RemoteDocument.stateTestScreen { SharedSwitchRows() })

    try probe.tap("Second")

    #expect(try probe.controls() == ["First: On", "Second: On"])
    #expect(try probe.texts().contains("Owner sees on"))
  }

  /// SwiftUI: hiding and showing a branch leaves the parent's and a mounted sibling's state alone.
  @Test func parentAndMountedSiblingKeepStateAcrossBranchChanges() throws {
    let probe = try ControlSessionProbe(
      RemoteDocument.stateTestScreen { BranchingScreen() })
    try probe.tap("Sibling")
    try probe.tap("Parent")

    try probe.tap("Show")
    try probe.tap("Show")

    #expect(
      try probe.controls().filter { !$0.hasPrefix("Branch") } == [
        "Show: On", "Sibling: On", "Parent: On",
      ])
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

  /// SwiftUI reads the initial value outside `body` with a runtime warning; writing that read
  /// would silently target a shared constant here, so encoding refuses it.
  @Test func stateReadOutsideItsViewsBodyIsRefused() {
    let leaked = LeakedState().binding

    let error = #expect(throws: RemoteEncodingError.self) {
      try RemoteDocument.stateTestScreen { RemoteToggle("Leaked", isOn: leaked) }
        .encode()
    }

    guard case .unsupportedContent(let message) = error else {
      Issue.record("expected unsupported RemoteState, got \(String(describing: error))")
      return
    }
    #expect(message.contains("RemoteState declared at \(#fileID):"))
    #expect(message.hasSuffix("was read outside its owner's body"))
  }

  /// An integer slot is written from an expression over its own value.
  @Test func integerStateIsSetFromAnExpression() throws {
    let probe = try ControlSessionProbe(RemoteDocument.stateTestScreen { Counters() })

    try probe.tap("Add")
    try probe.tap("Add")

    #expect(try probe.texts().contains("Count 2"))
  }

  /// A float slot is written from an expression over its own value.
  @Test func floatStateIsSetFromAnExpression() throws {
    let probe = try ControlSessionProbe(RemoteDocument.stateTestScreen { Counters() })

    try probe.tap("Add")
    try probe.tap("Add")

    #expect(try probe.texts().contains("Level 1.00"))
  }

  /// A string slot takes the text the player builds when the action runs, and keeps it after.
  @Test func stringStateIsSetFromPlayTimeText() throws {
    let probe = try ControlSessionProbe(RemoteDocument.stateTestScreen { Counters() })

    try probe.tap("Add")
    try probe.tap("Copy")
    try probe.tap("Add")

    #expect(try probe.texts().contains("Name after 1"))
  }

  /// SwiftUI installs state in an enum view's case payload; a stateless case written first does
  /// not hide it.
  @Test func enumCaseStateInstallsAfterAStatelessCase() throws {
    let probe = try ControlSessionProbe(
      RemoteDocument.stateTestScreen {
        RemoteVStack(spacing: 0) {
          CounterOrText.text
          CounterOrText.counter(RemoteState(wrappedValue: 0))
        }
      })

    try probe.tap("Case 0")

    #expect(try probe.texts() == ["No counter", "Case 1"])
  }

  /// SwiftUI (NSHostingView): two `State`s in one enum payload, set from one value, are two
  /// storages; writing the first leaves the second at 0.
  @Test func twoPayloadStatesFromOneWrapperValueAreIndependent() throws {
    let zero = RemoteState(wrappedValue: RemoteInt(0))
    let probe = try ControlSessionProbe(
      RemoteDocument.stateTestScreen { CounterPair.pair(zero, zero) })

    try probe.tap("First 0")

    #expect(try probe.texts() == ["First 1", "Second 0"])
  }

  /// A case whose tag lives in its state's storage pointer still gets its state: the payload is
  /// projected before the slot is written and the tag put back after.
  @Test func stateInASpareBitTaggedCaseInstalls() throws {
    let probe = try ControlSessionProbe(
      RemoteDocument.stateTestScreen { LeftOrRight.right(RemoteState(wrappedValue: 0)) })

    try probe.tap("Right 0")

    #expect(try probe.texts() == ["Right 1"])
  }

  /// SwiftUI (NSHostingView): two `@State`s set from one `State(initialValue:)` are two storages;
  /// writing the first leaves the second at 0.
  @Test func twoPropertiesFromOneWrapperValueAreIndependent() throws {
    let probe = try ControlSessionProbe(
      RemoteDocument.stateTestScreen { TwoCountersFromOneWrapper() })

    try probe.tap("First 0")

    #expect(try probe.texts() == ["First 1", "Second 0"])
  }

  /// SwiftUI finds state from the type's stored fields, so a custom mirror that hides them changes
  /// nothing.
  @Test func stateBehindACustomMirrorIsInstalled() throws {
    let probe = try ControlSessionProbe(
      RemoteDocument.stateTestScreen { CounterBehindDebugMirror() })

    try probe.tap("Hidden 0")

    #expect(try probe.texts() == ["Hidden 1"])
  }

  /// Whether a type holds state does not depend on the first value of it that was written.
  @Test func stateIsInstalledWhicheverValueOfTheTypeComesFirst() throws {
    let probe = try ControlSessionProbe(
      RemoteDocument.stateTestScreen {
        RemoteVStack(spacing: 0) {
          CounterShownIf(showsCounter: false)
          CounterShownIf(showsCounter: true)
        }
      })

    try probe.tap("Shown 0")

    #expect(try probe.texts() == ["Placeholder", "Shown 1"])
  }

  /// SwiftUI (NSHostingView) installs state in an `indirect` case's boxed payload.
  @Test func indirectCaseStateInstalls() throws {
    let probe = try ControlSessionProbe(
      RemoteDocument.stateTestScreen { BoxedCounter.boxed(RemoteState(wrappedValue: 0)) })

    try probe.tap("Boxed 0")

    #expect(try probe.texts() == ["Boxed 1"])
  }

  /// SwiftUI (NSHostingView) installs no state held in a struct's tuple field; reading it is
  /// refused, naming the declaration.
  @Test func stateInATupleFieldIsRefused() {
    let declaredAt = "\(#fileID):\(#line + 1)"
    let counter = RemoteState(wrappedValue: RemoteInt(0))

    #expect(
      throws: RemoteEncodingError.unsupportedContent(
        "RemoteState declared at \(declaredAt) was read outside its owner's body")
    ) {
      try RemoteDocument.stateTestScreen { CounterInATuple(pair: (counter, 1)) }.encode()
    }
  }

  /// SwiftUI (NSHostingView) installs no state held in a struct's enum field either.
  @Test func stateInAnEnumFieldIsRefused() {
    let declaredAt = "\(#fileID):\(#line + 1)"
    let counter = RemoteState(wrappedValue: RemoteInt(0))

    #expect(
      throws: RemoteEncodingError.unsupportedContent(
        "RemoteState declared at \(declaredAt) was read outside its owner's body")
    ) {
      try RemoteDocument.stateTestScreen { CounterInAnEnum(holder: .counter(counter)) }.encode()
    }
  }

  /// `init(initialValue:)` starts each type's storage at its value, as SwiftUI's
  /// `State(initialValue:)` does `State(wrappedValue:)`.
  @Test func initialValueStartsEachStateType() throws {
    let probe = try ControlSessionProbe(RemoteDocument.stateTestScreen { InitialValues() })

    #expect(
      try probe.texts() == [
        InitialValues.flagText, "\(InitialValues.count)", InitialValues.levelText,
        InitialValues.name,
      ])
  }

  /// A child that takes `$count` through `init(projectedValue:)` writes the owner's state, as
  /// SwiftUI's `Binding(projectedValue:)`.
  @Test func projectedValueBindingWritesTheOwnersState() throws {
    let probe = try ControlSessionProbe(RemoteDocument.stateTestScreen { StepperOwner() })

    try probe.tap("Step")

    #expect(try probe.texts() == ["Owner 1", "Step"])
  }

  /// SwiftUI installs state only in a struct; a class view's state is refused when read, naming
  /// where it was declared.
  @Test func classViewStateIsRefused() {
    let view = ClassCounter()

    #expect(
      throws: RemoteEncodingError.unsupportedContent(
        "RemoteState declared at \(ClassCounter.declaredAt) was read outside its owner's body")
    ) {
      try RemoteDocument.stateTestScreen { view }.encode()
    }
  }

  /// Only a stored `RemoteState` is installed; one inside an optional is refused when read, and
  /// the error names where it was declared.
  @Test func stateInsideAnOptionalIsRefused() {
    let counter = RemoteState(wrappedValue: RemoteInt(0))
    let declaredAt = "\(#fileID):\(#line - 1)"

    #expect(
      throws: RemoteEncodingError.unsupportedContent(
        "RemoteState declared at \(declaredAt) was read outside its owner's body")
    ) {
      try RemoteDocument.stateTestScreen { MaybeCounter(counter: counter) }.encode()
    }
  }

  /// SwiftUI: a removed branch's state is destroyed, so the reinserted child starts fresh.
  @Test func branchReinsertedAtPlayTimeStartsFresh() throws {
    let probe = try ControlSessionProbe(
      RemoteDocument.stateTestScreen { BranchingScreen() })
    try probe.tap("Branch")

    try probe.tap("Show")
    try probe.tap("Show")

    let toggles = try probe.controls()
    withKnownIssue("StateLayout branch reset needs a player change on the native and CMP players") {
      #expect(toggles.contains("Branch: Off"))
    }
  }

  /// Local state drives play-time switches and expressions, and actions write it.
  @Test func stateComposesWithPlayTimeSwitchesAndExpressions() throws {
    let probe = try ControlSessionProbe(
      RemoteDocument.stateTestScreen { TabsAndNegation() })

    try probe.tap("Next")
    try probe.tap("Flip")

    #expect(try probe.texts().contains("Tab 1"))
    #expect(try !probe.texts().contains("Tab 0"))
    #expect(try probe.texts().contains("Flipped off"))
  }

  /// SwiftUI's `Toggle(isOn:label:)`: the label is a view, and the switch writes the binding.
  @Test func labelledToggleWritesItsBinding() throws {
    let probe = try ControlSessionProbe(
      RemoteDocument.stateTestScreen { LabelledSwitch() })

    try probe.tap("Airplane Mode")

    #expect(try probe.texts().contains("Flying"))
  }

  /// SwiftUI: a toggle's label is one view, so its state survives flipping the switch.
  @Test func toggleLabelKeepsItsStateWhenTheSwitchFlips() throws {
    let airplane = RemoteVariable("airplane", default: false)
    let probe = try ControlSessionProbe(
      RemoteDocument.stateTestScreen {
        RemoteVStack(spacing: 0) {
          RemoteToggle(isOn: RemoteBinding(airplane)) { CounterLabel() }
          RemoteToggle("Airplane", isOn: airplane)
        }
      })
    // The first match is the toggle row, which reads its label; the second is the button in it.
    try probe.tap("Count 0", occurrence: 1)

    try probe.tap("Airplane")

    #expect(try probe.texts().contains("Count 1"))
    #expect(try probe.controls().contains("Airplane: On"))
  }

  /// A slot starts from a constant; the error names the property that did not.
  @Test func computedInitialStateIsRefused() {
    #expect(
      throws: RemoteEncodingError.unsupportedContent(
        "RemoteState ComputedInitial.isOn (stored as _isOn) requires a constant initial value")
    ) {
      try RemoteDocument.stateTestScreen { ComputedInitial() }.encode()
    }
  }

  /// A view modifier owns state as a view does.
  @Test func viewModifierStateIsPerInsertion() throws {
    let probe = try ControlSessionProbe(
      RemoteDocument.stateTestScreen {
        RemoteVStack(spacing: 0) {
          RemoteText("A").modifier(SwitchBelow(title: "Modifier"))
          RemoteText("B").modifier(SwitchBelow(title: "Modifier"))
        }
      })

    try probe.tap("Modifier", occurrence: 1)

    #expect(try probe.controls() == ["Modifier: Off", "Modifier: On"])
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

private struct BoundSwitch: RemoteView {
  let title: RemoteString
  @RemoteBinding var isOn: RemoteBool

  var body: some RemoteView { RemoteToggle(title, isOn: $isOn) }
}

private struct SharedSwitchRows: RemoteView {
  @RemoteState private var isOn = false

  var body: some RemoteView {
    RemoteVStack(spacing: 0) {
      BoundSwitch(title: "First", isOn: $isOn)
      BoundSwitch(title: "Second", isOn: $isOn)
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

private struct LeakedState {
  @RemoteState private var isOn = false

  var binding: RemoteBinding<RemoteBool> { $isOn }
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

/// A view whose counter state exists only in its `counter` case.
private enum CounterOrText: RemoteView {
  case text
  case counter(RemoteState<RemoteInt>)

  var body: some RemoteView {
    switch self {
    case .text: RemoteText("No counter")
    case .counter(let count):
      RemoteButton(
        "Case \(count.wrappedValue)",
        action: .set(count.projectedValue, to: count.wrappedValue + 1))
    }
  }
}

/// One case whose payload holds two counters.
private enum CounterPair: RemoteView {
  case pair(RemoteState<RemoteInt>, RemoteState<RemoteInt>)

  var body: some RemoteView {
    switch self {
    case .pair(let first, let second):
      RemoteVStack(spacing: 0) {
        RemoteButton(
          "First \(first.wrappedValue)",
          action: .set(first.projectedValue, to: first.wrappedValue + 1))
        RemoteButton(
          "Second \(second.wrappedValue)",
          action: .set(second.projectedValue, to: second.wrappedValue + 1))
      }
    }
  }
}

/// Two cases of one payload type: the second's tag is a spare bit of the state's storage pointer.
private enum LeftOrRight: RemoteView {
  case left(RemoteState<RemoteInt>)
  case right(RemoteState<RemoteInt>)

  var body: some RemoteView {
    switch self {
    case .left(let count), .right(let count):
      RemoteButton(
        "\(self.side) \(count.wrappedValue)",
        action: .set(count.projectedValue, to: count.wrappedValue + 1))
    }
  }

  private var side: RemoteString {
    switch self {
    case .left: "Left"
    case .right: "Right"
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

/// A counter whose custom mirror shows a debug field instead of its state.
private struct CounterBehindDebugMirror: RemoteView, CustomReflectable {
  @RemoteState private var count = 0

  var body: some RemoteView {
    RemoteButton("Hidden \(count)", action: .set($count, to: count + 1))
  }

  var customMirror: Mirror { Mirror(self, children: ["kind": "debug"]) }
}

/// A counter shown only for one value, with a mirror that shows the state only for that value.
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

  var customMirror: Mirror {
    showsCounter
      ? Mirror(self, children: ["_count": _count]) : Mirror(self, children: ["visible": false])
  }
}

/// A class view with a counter: SwiftUI installs state only in structs.
private final class ClassCounter: RemoteView, @unchecked Sendable {
  static let declaredAt = "\(#fileID):\(#line + 1)"
  @RemoteState private var count = 0

  var body: some RemoteView {
    RemoteButton("Class \(count)", action: .set($count, to: count + 1))
  }
}

/// A view holding its counter in an optional, which is not a state declaration.
private struct MaybeCounter: RemoteView {
  let counter: RemoteState<RemoteInt>?

  var body: some RemoteView {
    if let counter {
      RemoteButton(
        "Maybe \(counter.wrappedValue)",
        action: .set(counter.projectedValue, to: counter.wrappedValue + 1))
    } else {
      RemoteText("No counter")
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

private struct ComputedInitial: RemoteView {
  @RemoteState private var isOn = RemoteBool(RemoteVariable("host", default: true)) && true

  var body: some RemoteView { RemoteToggle("Computed", isOn: $isOn) }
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

private struct SwitchBelow: RemoteViewModifier {
  let title: RemoteString
  @RemoteState private var isOn = false

  func body(content: Content) -> some RemoteView {
    RemoteVStack(spacing: 0) {
      content
      RemoteToggle(title, isOn: $isOn)
    }
  }
}

/// A counter in an `indirect` case: its payload lives in a heap box.
private enum BoxedCounter: RemoteView {
  indirect case boxed(RemoteState<RemoteInt>)
  case none

  var body: some RemoteView {
    switch self {
    case .boxed(let count):
      RemoteButton(
        "Boxed \(count.wrappedValue)",
        action: .set(count.projectedValue, to: count.wrappedValue + 1))
    case .none: RemoteText("None")
    }
  }
}

/// A view keeping its counter in a tuple field, which is not a state declaration.
private struct CounterInATuple: RemoteView {
  let pair: (RemoteState<RemoteInt>, Int)

  var body: some RemoteView { RemoteText("Tuple \(pair.0.wrappedValue)") }
}

/// A view keeping its counter in an enum field, which is not a state declaration.
private struct CounterInAnEnum: RemoteView {
  enum Holder { case counter(RemoteState<RemoteInt>) }

  let holder: Holder

  var body: some RemoteView {
    switch holder {
    case .counter(let count): RemoteText("Enum \(count.wrappedValue)")
    }
  }
}

/// One state of each value type, set through `init(initialValue:)`.
private struct InitialValues: RemoteView {
  static let flagText = "On"
  static let count = 2
  static let level = 0.5
  static let levelText = "0.5"
  static let name = "Home"

  @RemoteState private var flag: RemoteBool
  @RemoteState private var count: RemoteInt
  @RemoteState private var level: RemoteFloat
  @RemoteState private var name: RemoteString

  init() {
    _flag = RemoteState(initialValue: true)
    _count = RemoteState(initialValue: RemoteInt(Self.count))
    _level = RemoteState(initialValue: RemoteFloat(Self.level))
    _name = RemoteState(initialValue: RemoteString(Self.name))
  }

  var body: some RemoteView {
    RemoteVStack(spacing: 0) {
      RemoteText(flag.select(ifTrue: RemoteString(Self.flagText), ifFalse: "Off"))
      RemoteText("\(count)")
      RemoteText("\(level, decimals: 1)")
      RemoteText(name)
    }
  }
}

/// An owner showing its count, and a child stepping it through a binding.
private struct StepperOwner: RemoteView {
  @RemoteState private var count = 0

  var body: some RemoteView {
    RemoteVStack(spacing: 0) {
      RemoteText("Owner \(count)")
      Stepper(count: $count)
    }
  }
}

/// A child given its owner's count as `init(projectedValue:)`.
private struct Stepper: RemoteView {
  @RemoteBinding private var count: RemoteInt

  init(count: RemoteBinding<RemoteInt>) { _count = RemoteBinding(projectedValue: count) }

  var body: some RemoteView { RemoteButton("Step", action: .set($count, to: count + 1)) }
}
