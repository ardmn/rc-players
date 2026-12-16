@_spi(RemoteComposeController) import RcNativePlayerCore
import Testing

@testable import RcCreation

// Input matrix (value type x use of the binding). Each cell compares the binding with the
// variable's own API: the read value, the action, and the document bytes.
//
//             | read | toggle | set constant | set expression | two levels | two bindings
// Bool        | yes  | yes    | yes (bytes)  | yes            | yes        | yes
// Int         | yes  | n/a    | yes          | yes            | yes        | yes
// Double      | yes  | n/a    | yes          | yes            | yes        | yes
// String      | yes  | n/a    | yes          | n/a: a String  | yes        | yes
//
// Toggle exists for Bool only; a String setter takes a Swift String, so it reads no variable.

/// A tile that shows while `shown` holds and runs `tap` when tapped: the view every child wraps,
/// so binding and variable documents differ only in where the value and action come from.
private struct Tile: RemoteView {
  let shown: RemoteBool
  let tap: RemoteAction

  var body: some RemoteView {
    RemoteColor.green.frame(width: 10, height: 10).visible(if: shown).onTapGesture(tap)
  }
}

/// A text that shows `text` and runs `tap` when tapped.
private struct Label: RemoteView {
  let text: RemoteString
  let tap: RemoteAction

  var body: some RemoteView { RemoteText(text).onTapGesture(tap) }
}

/// A box `width` points wide that runs `tap` when tapped.
private struct Bar: RemoteView {
  let width: RemoteFloat
  let tap: RemoteAction

  var body: some RemoteView { RemoteColor.blue.frame(width: width, height: 10).onTapGesture(tap) }
}

// MARK: Bool

private struct BoolToggleChild: RemoteView {
  @RemoteBinding var isOn: RemoteBool

  var body: some RemoteView { Tile(shown: isOn, tap: $isOn.toggle()) }
}

private struct BoolToggleMiddle: RemoteView {
  @RemoteBinding var isOn: RemoteBool

  var body: some RemoteView { BoolToggleChild(isOn: $isOn) }
}

private struct BoolDirectChild: RemoteView {
  let variable: RemoteVariable<Bool>
  let tap: RemoteAction

  var body: some RemoteView { Tile(shown: RemoteBool(variable), tap: tap) }
}

private struct BoolSetChild: RemoteView {
  @RemoteBinding var isOn: RemoteBool
  let value: RemoteBool

  var body: some RemoteView { Tile(shown: isOn, tap: $isOn.set(to: value)) }
}

// MARK: Int

private struct IntChild: RemoteView {
  @RemoteBinding var count: RemoteInt
  let value: RemoteInt

  var body: some RemoteView { Tile(shown: count == 2, tap: $count.set(to: value)) }
}

private struct IntMiddle: RemoteView {
  @RemoteBinding var count: RemoteInt
  let value: RemoteInt

  var body: some RemoteView { IntChild(count: $count, value: value) }
}

private struct IntDirectChild: RemoteView {
  let variable: RemoteVariable<Int>
  let value: RemoteInt

  var body: some RemoteView {
    Tile(shown: RemoteInt(variable) == 2, tap: .set(variable, to: value))
  }
}

// MARK: Double

private struct FloatChild: RemoteView {
  @RemoteBinding var width: RemoteFloat
  let value: RemoteFloat

  var body: some RemoteView { Bar(width: width, tap: $width.set(to: value)) }
}

private struct FloatMiddle: RemoteView {
  @RemoteBinding var width: RemoteFloat
  let value: RemoteFloat

  var body: some RemoteView { FloatChild(width: $width, value: value) }
}

private struct FloatDirectChild: RemoteView {
  let variable: RemoteVariable<Double>
  let value: RemoteFloat

  var body: some RemoteView { Bar(width: RemoteFloat(variable), tap: .set(variable, to: value)) }
}

// MARK: String

private struct StringChild: RemoteView {
  @RemoteBinding var title: RemoteString
  let value: String

  var body: some RemoteView { Label(text: title, tap: $title.set(to: value)) }
}

private struct StringMiddle: RemoteView {
  @RemoteBinding var title: RemoteString
  let value: String

  var body: some RemoteView { StringChild(title: $title, value: value) }
}

private struct StringDirectChild: RemoteView {
  let variable: RemoteVariable<String>
  let value: String

  var body: some RemoteView { Label(text: RemoteString(variable), tap: .set(variable, to: value)) }
}

@Suite struct RemoteBindingBlindSpecTests {
  private static let documentSide = 100.0
  private let flag = RemoteVariable("flag", default: false)
  private let otherFlag = RemoteVariable("otherFlag", default: true)
  private let count = RemoteVariable("count", default: 1)
  private let otherCount = RemoteVariable("otherCount", default: 5)
  private let width = RemoteVariable("width", default: 20.0)
  private let otherWidth = RemoteVariable("otherWidth", default: 30.0)
  private let title = RemoteVariable("title", default: "Off")

  /// The bytes of a document holding `content`.
  private func bytes(@RemoteViewBuilder _ content: () -> some RemoteView) throws -> [UInt8] {
    try RemoteDocument(width: Self.documentSide, height: Self.documentSide, content: content)
      .encode()
  }

  // MARK: Read

  @Test func aBoolBindingReadsTheVariable() {
    let child = BoolToggleChild(isOn: RemoteBinding(flag))

    #expect(child.isOn == RemoteBool(flag))
  }

  @Test func anIntBindingReadsTheVariable() {
    let child = IntChild(count: RemoteBinding(count), value: 0)

    #expect(child.count == RemoteInt(count))
  }

  @Test func aDoubleBindingReadsTheVariable() {
    let child = FloatChild(width: RemoteBinding(width), value: 0)

    #expect(child.width == RemoteFloat(width))
  }

  @Test func aStringBindingReadsTheVariable() {
    let child = StringChild(title: RemoteBinding(title), value: "")

    #expect(child.title == RemoteString(title))
  }

  // MARK: Actions

  @Test func boolToggleIsTheVariablesToggle() {
    let child = BoolToggleChild(isOn: RemoteBinding(flag))

    #expect(child.$isOn.toggle() == RemoteAction.toggle(flag))
  }

  /// The Bool setter writes `setIntTo`, so the action is not the variable's `setBool`.
  @Test func boolSetToAConstantWritesSetIntToNotSetBool() {
    let child = BoolToggleChild(isOn: RemoteBinding(flag))

    let action = child.$isOn.set(to: true)

    #expect(action == RemoteAction(kind: .setIntTo(RemoteBool(flag).int.node, RemoteBool(true).int)))
    #expect(action != RemoteAction.set(flag, to: true))
  }

  @Test func boolSetToAnExpressionWritesSetIntToTheExpression() {
    let child = BoolToggleChild(isOn: RemoteBinding(flag))
    let negatedOther = !otherFlag

    #expect(
      child.$isOn.set(to: negatedOther)
        == RemoteAction(kind: .setIntTo(RemoteBool(flag).int.node, negatedOther.int)))
  }

  @Test func intSetToAConstantIsTheVariablesSet() {
    let child = IntChild(count: RemoteBinding(count), value: 0)

    #expect(child.$count.set(to: 3) == RemoteAction.set(count, to: RemoteInt(3)))
  }

  @Test func intSetToAnExpressionIsTheVariablesSet() {
    let child = IntChild(count: RemoteBinding(count), value: 0)
    let expression = RemoteInt(otherCount) + 1

    #expect(child.$count.set(to: expression) == RemoteAction.set(count, to: expression))
  }

  @Test func doubleSetToAConstantIsTheVariablesSet() {
    let child = FloatChild(width: RemoteBinding(width), value: 0)

    #expect(child.$width.set(to: 0.5) == RemoteAction.set(width, to: RemoteFloat(0.5)))
  }

  @Test func doubleSetToAnExpressionIsTheVariablesSet() {
    let child = FloatChild(width: RemoteBinding(width), value: 0)
    let expression = otherWidth * 2

    #expect(child.$width.set(to: expression) == RemoteAction.set(width, to: expression))
  }

  @Test func stringSetToAConstantIsTheVariablesSet() {
    let child = StringChild(title: RemoteBinding(title), value: "")

    #expect(child.$title.set(to: "On") == RemoteAction.set(title, to: "On"))
  }

  // MARK: Document bytes

  @Test func boolToggleDocumentEqualsTheVariablesToggleDocument() throws {
    let expected = try bytes { BoolDirectChild(variable: flag, tap: .toggle(flag)) }

    #expect(try bytes { BoolToggleChild(isOn: RemoteBinding(flag)) } == expected)
  }

  /// `setIntTo` with a constant writes the same bytes as `setBool`.
  @Test(arguments: [true, false])
  func boolSetToAConstantDocumentEqualsSetBoolDocument(value: Bool) throws {
    let expected = try bytes { BoolDirectChild(variable: flag, tap: .set(flag, to: value)) }

    #expect(
      try bytes { BoolSetChild(isOn: RemoteBinding(flag), value: RemoteBool(value)) } == expected)
  }

  @Test func boolSetToAnExpressionDocumentEqualsSetIntToDocument() throws {
    let expression = !otherFlag
    let expected = try bytes {
      BoolDirectChild(
        variable: flag,
        tap: RemoteAction(kind: .setIntTo(RemoteBool(flag).int.node, expression.int)))
    }

    #expect(try bytes { BoolSetChild(isOn: RemoteBinding(flag), value: expression) } == expected)
  }

  @Test func intDocumentsEqualTheVariablesDocuments() throws {
    let values: [RemoteInt] = [3, RemoteInt(otherCount) + 1]

    for value in values {
      let expected = try bytes { IntDirectChild(variable: count, value: value) }

      #expect(try bytes { IntChild(count: RemoteBinding(count), value: value) } == expected)
    }
  }

  @Test func doubleDocumentsEqualTheVariablesDocuments() throws {
    let values: [RemoteFloat] = [0.5, otherWidth * 2]

    for value in values {
      let expected = try bytes { FloatDirectChild(variable: width, value: value) }

      #expect(try bytes { FloatChild(width: RemoteBinding(width), value: value) } == expected)
    }
  }

  @Test func stringDocumentEqualsTheVariablesDocument() throws {
    let expected = try bytes { StringDirectChild(variable: title, value: "On") }

    #expect(try bytes { StringChild(title: RemoteBinding(title), value: "On") } == expected)
  }

  // MARK: Two levels

  @Test func aBindingPassedThroughTwoLevelsWritesTheSameDocument() throws {
    let expected = try bytes {
      RemoteVStack {
        BoolDirectChild(variable: flag, tap: .toggle(flag))
        IntDirectChild(variable: count, value: RemoteInt(otherCount) + 1)
        FloatDirectChild(variable: width, value: otherWidth * 2)
        StringDirectChild(variable: title, value: "On")
      }
    }

    let actual = try bytes {
      RemoteVStack {
        BoolToggleMiddle(isOn: RemoteBinding(flag))
        IntMiddle(count: RemoteBinding(count), value: RemoteInt(otherCount) + 1)
        FloatMiddle(width: RemoteBinding(width), value: otherWidth * 2)
        StringMiddle(title: RemoteBinding(title), value: "On")
      }
    }

    #expect(actual == expected)
  }

  @Test func aBindingPassedThroughTwoLevelsKeepsItsActions() {
    let middle = BoolToggleMiddle(isOn: RemoteBinding(flag))
    let leaf = BoolToggleChild(isOn: middle.$isOn)

    #expect(leaf.isOn == RemoteBool(flag))
    #expect(leaf.$isOn.toggle() == RemoteAction.toggle(flag))
  }

  // MARK: Two bindings

  @Test func twoBindingsToOneVariableWriteTheSameAction() {
    let first = IntChild(count: RemoteBinding(count), value: 0)
    let second = IntChild(count: RemoteBinding(count), value: 0)

    #expect(first.$count.set(to: 4) == second.$count.set(to: 4))
    #expect(first.count == second.count)
  }

  @Test func twoBindingsToOneVariableWriteTheVariablesDocument() throws {
    let expected = try bytes {
      RemoteVStack {
        BoolDirectChild(variable: flag, tap: .toggle(flag))
        BoolDirectChild(variable: flag, tap: .toggle(flag))
        StringDirectChild(variable: title, value: "On")
        StringDirectChild(variable: title, value: "Off")
      }
    }

    let actual = try bytes {
      RemoteVStack {
        BoolToggleChild(isOn: RemoteBinding(flag))
        BoolToggleChild(isOn: RemoteBinding(flag))
        StringChild(title: RemoteBinding(title), value: "On")
        StringChild(title: RemoteBinding(title), value: "Off")
      }
    }

    #expect(actual == expected)
  }

  // MARK: Player

  /// A toggle through a binding flips the host variable the player reads.
  @Test func aToggleThroughABindingFlipsTheVariableInThePlayer() throws {
    let document = RemoteDocument(width: Self.documentSide, height: Self.documentSide) {
      RemoteVStack {
        RemoteColor.red.frame(width: 10, height: 10).visible(if: RemoteBool(flag))
        BoolToggleMiddle(isOn: RemoteBinding(flag))
      }
    }
    let session = try NativeSwiftDocumentSession.open(data: document.encodedData())
    func components(_ node: NativeSwiftNodeSnapshot) -> [NativeSwiftNodeSnapshot] {
      node.children.flatMap { child in child.kind == .content ? components(child) : [child] }
    }
    func stackChildren() throws -> [NativeSwiftNodeSnapshot] {
      components(try #require(components(try session.snapshot().root).first))
    }
    let indicatorBefore = try #require(try stackChildren().first).visibility
    let tile = try #require(try stackChildren().last)

    _ = try session.click(componentID: tile.componentID, timeSeconds: 0)

    #expect(indicatorBefore == NativeSwiftVisibility.gone)
    #expect(try #require(try stackChildren().first).visibility == NativeSwiftVisibility.visible)
  }
}
