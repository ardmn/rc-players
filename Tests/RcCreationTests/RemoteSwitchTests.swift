import Foundation
@_spi(RemoteComposeController) import RcNativePlayerCore
import RcWireOperations
import Testing

@testable import RcCreation

/// State layouts written as Swift `switch` and `if`, read back through the native player, which
/// shows the branch the index selects.
@Suite struct RemoteSwitchTests {
  enum Tab: RemoteStateValue { case day, week, month }

  private func open(_ document: RemoteDocument) throws -> NativeSwiftDocumentSession {
    try NativeSwiftDocumentSession.open(data: document.encodedData())
  }

  /// The state layout's snapshot: the first node that has a state index.
  private func stateNode(_ session: NativeSwiftDocumentSession) throws -> NativeSwiftNodeSnapshot {
    func find(_ node: NativeSwiftNodeSnapshot) -> NativeSwiftNodeSnapshot? {
      if node.stateIndex != nil { return node }
      return node.children.lazy.compactMap(find).first
    }
    return try #require(find(try session.snapshot().root))
  }

  /// The texts the player shows: those not under a gone node.
  private func shownTexts(_ session: NativeSwiftDocumentSession) throws -> [String] {
    func walk(_ node: NativeSwiftNodeSnapshot) -> [String] {
      if node.visibility == NativeSwiftVisibility.gone { return [] }
      return (node.text.map { [$0.value] } ?? []) + node.children.flatMap(walk)
    }
    return walk(try session.snapshot().root)
  }

  @Test func switchOverAnEnumShowsTheSelectedCase() throws {
    let tab = RemoteVariable("tab", default: Tab.week)
    let document = RemoteDocument(width: 200, height: 100) {
      RemoteVStack {
        RemoteSwitch(tab) { tab in
          switch tab {
          case .day: RemoteText("Day")
          case .week: RemoteText("Week")
          case .month: RemoteText("Month")
          }
        }
        RemoteColor.blue.frame(width: 20, height: 20).onTapGesture(.set(tab, to: .month))
      }
    }
    let session = try open(document)
    #expect(try stateNode(session).stateIndex == Tab.week.ordinal)
    #expect(try shownTexts(session) == ["Week"])
    #expect(session.setInteger(Tab.day.ordinal, for: tab.name))
    #expect(try shownTexts(session) == ["Day"])
    func find(_ node: NativeSwiftNodeSnapshot) -> NativeSwiftNodeSnapshot? {
      if node.isClickable { return node }
      return node.children.lazy.compactMap(find).first
    }
    let button = try #require(find(try session.snapshot().root))
    _ = try session.click(componentID: button.componentID, timeSeconds: 0)
    #expect(try shownTexts(session) == ["Month"])
  }

  @Test func ifElseOverABool() throws {
    let isOn = RemoteVariable("isOn", default: false)
    let document = RemoteDocument(width: 200, height: 100) {
      RemoteSwitch(isOn) { isOn in
        if isOn { RemoteText("On") } else { RemoteText("Off") }
      }
    }
    let session = try open(document)
    #expect(try shownTexts(session) == ["Off"])
    #expect(session.setInteger(1, for: isOn.name))
    #expect(try shownTexts(session) == ["On"])
  }

  @Test func remoteIfOverACondition() throws {
    let count = RemoteVariable("count", default: 0)
    let document = RemoteDocument(width: 200, height: 100) {
      RemoteIf(count == 0) {
        RemoteText("Empty")
      } else: {
        RemoteVStack {
          RemoteText("Items")
          RemoteText("Clear")
        }
      }
    }
    let session = try open(document)
    #expect(try shownTexts(session) == ["Empty"])
    #expect(session.setInteger(3, for: count.name))
    #expect(try shownTexts(session) == ["Items", "Clear"])
  }

  /// A switch over no states adds no view, as a SwiftUI `ForEach` over an empty range: AndroidX's
  /// player throws measuring a `StateLayout` with no children (AndroidX eea249910d72,
  /// remote-core `managers/StateLayout.java:465`).
  @Test func anEmptyRangeDoesNotWriteAnUnplayableStateLayout() throws {
    let empty = RemoteSwitch(RemoteInt(0), in: 0..<0) { _ in RemoteText("Unused") }
    let document = RemoteDocument(width: 100, height: 100) {
      RemoteZStack {
        empty
        RemoteText("Sibling")
      }
    }

    let operations = try WireDocument.load(from: document.encode()).operations
    #expect(!operations.contains { $0.opCode == .stateLayout })
    #expect(try shownTexts(open(document)) == ["Sibling"])
  }

  /// An empty switch's padding, background and row gap go nowhere: a SwiftUI `HStack` lays out an
  /// empty `ForEach` with padding and a background exactly as if it were not there.
  @Test func anEmptySwitchLeavesItsRowAsIfItWereNotThere() throws {
    let gap = 10.0
    let padding: RemoteFloat = 5
    func document(includingEmptySwitch: Bool) -> RemoteDocument {
      RemoteDocument(width: 200, height: 100) {
        RemoteHStack(spacing: gap) {
          RemoteText("Leading")
          if includingEmptySwitch {
            RemoteSwitch(RemoteInt(0), in: 0..<0) { _ in RemoteText("Unused") }
              .padding(padding).background(.red)
          }
          RemoteText("Trailing").flexWeight(1)
        }
      }
    }

    #expect(
      try document(includingEmptySwitch: true).encode()
        == document(includingEmptySwitch: false).encode())
  }

  /// An empty switch writes nothing, so a selection no other view reads is not in the document.
  @Test func anEmptySwitchDoesNotDeclareASelectionNothingElseReads() throws {
    let selection = RemoteVariable("selection", default: 0)
    let document = RemoteDocument(width: 100, height: 100) {
      RemoteSwitch(RemoteInt(selection), in: 0..<0) { _ in RemoteText("Unused") }
    }

    #expect(try !open(document).setInteger(1, for: selection.name))
  }

  /// One `StateLayout` with one child per state, each its own box, as AndroidX writes it.
  @Test func writesAStateLayoutWithOneChildPerState() throws {
    let document = RemoteDocument(width: 200, height: 100) {
      RemoteSwitch(RemoteVariable("tab", default: Tab.day)) { tab in
        RemoteText("\(String(describing: tab))")
        RemoteText("second view in the same state")
      }
    }
    let operations = try WireDocument.load(from: document.encode()).operations
    #expect(operations.filter { $0.opCode == .stateLayout }.count == 1)
    // Its branches, under the content node every layout puts around its children.
    let state = try stateNode(try open(document))
    let branches =
      state.children.count == 1 && state.children[0].kind == .content
      ? state.children[0].children : state.children
    #expect(branches.count == Tab.allCases.count)
    #expect(branches.allSatisfy { $0.componentKind == "BoxLayout" })
  }

  /// A switch's modifiers go on a box around its `StateLayout`, which the CMP player lays out
  /// without them.
  @Test func modifiersWrapTheStateLayout() throws {
    let document = RemoteDocument(width: 200, height: 100) {
      RemoteSwitch(RemoteVariable("isOn", default: true)) { isOn in
        RemoteText(isOn ? "On" : "Off")
      }
      .padding(12)
    }
    let operations = try WireDocument.load(from: document.encode()).operations
    let state = try #require(operations.firstIndex { $0.opCode == .stateLayout })
    let box = try #require(operations[..<state].lastIndex { $0.opCode == .boxLayout })
    #expect(operations[box..<state].contains { $0.opCode == .paddingModifierOperation })
    let content = try #require(operations[state...].firstIndex { $0.opCode == .layoutContent })
    #expect(!operations[state..<content].contains { $0.opCode == .paddingModifierOperation })
  }

  @Test func viewModifiersApplyTheirBody() throws {
    struct Card: RemoteViewModifier {
      func body(content: Content) -> some RemoteView {
        content.padding(12).background(.white)
      }
    }
    let document = RemoteDocument(width: 200, height: 100) {
      RemoteText("Hello").modifier(Card())
    }
    let session = try open(document)
    func find(_ node: NativeSwiftNodeSnapshot) -> NativeSwiftNodeSnapshot? {
      if node.text != nil { return node }
      return node.children.lazy.compactMap(find).first
    }
    let text = try #require(find(try session.snapshot().root))
    #expect(text.padding.left == 12)
    #expect(text.backgroundARGB == 0xFFFF_FFFF)
  }
}
