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

    guard case .stateOutsideView(let declaredAt) = error else {
      Issue.record("expected stateOutsideView, got \(String(describing: error))")
      return
    }
    #expect(declaredAt.hasPrefix("\(#fileID):"))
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

  /// An enum view's cases hold different values, so a stateless case does not hide another's state.
  @Test func enumCaseStateInstallsAfterAStatelessCase() throws {
    let probe = try ControlSessionProbe(
      RemoteDocument.stateTestScreen {
        RemoteVStack(spacing: 0) {
          CounterOrText.text
          CounterOrText.counter(RemoteState(wrappedValue: 0))
        }
      })

    try probe.tap("Case 0")

    #expect(try probe.texts().contains("Case 1"))
  }

  /// Only a stored `RemoteState` is installed; one inside an optional is refused when read, and
  /// the error names where it was declared.
  @Test func stateInsideAnOptionalIsRefused() {
    let counter = RemoteState(wrappedValue: RemoteInt(0))
    let declaredAt = "\(#fileID):\(#line - 1)"

    #expect(throws: RemoteEncodingError.stateOutsideView(declaredAt: declaredAt)) {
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
    #expect(throws: RemoteEncodingError.nonConstantInitialState(property: "ComputedInitial.isOn")) {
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
