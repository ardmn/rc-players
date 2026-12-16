@_spi(RemoteComposeController) import RcNativePlayerCore
import Testing

@testable import RcCreation

// Each test compares a binding with its variable's own API: the read value, the action, and
// the document bytes.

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

/// A button, always shown, that toggles `isOn`.
private struct BoolToggleButton: RemoteView {
  @RemoteBinding var isOn: RemoteBool

  var body: some RemoteView {
    RemoteColor.green.frame(width: 10, height: 10).onTapGesture($isOn.toggle())
  }
}

private struct BoolToggleButtonMiddle: RemoteView {
  @RemoteBinding var isOn: RemoteBool

  var body: some RemoteView { BoolToggleButton(isOn: $isOn) }
}

private struct BoolDirectChild: RemoteView {
  let variable: RemoteVariable<Bool>
  let tap: RemoteAction

  var body: some RemoteView { Tile(shown: RemoteBool(variable), tap: tap) }
}

private struct BoolSetChild: RemoteView {
  @RemoteBinding var isOn: RemoteBool
  let written: Bool

  var body: some RemoteView { Tile(shown: isOn, tap: $isOn.set(to: written)) }
}

// MARK: Int

private struct IntChild: RemoteView {
  @RemoteBinding var count: RemoteInt
  let written: RemoteInt

  var body: some RemoteView { Tile(shown: count == 2, tap: $count.set(to: written)) }
}

private struct IntMiddle: RemoteView {
  @RemoteBinding var count: RemoteInt
  let written: RemoteInt

  var body: some RemoteView { IntChild(count: $count, written: written) }
}

private struct IntDirectChild: RemoteView {
  let variable: RemoteVariable<Int>
  let written: RemoteInt

  var body: some RemoteView {
    Tile(shown: RemoteInt(variable) == 2, tap: .set(variable, to: written))
  }
}

// MARK: Double

private struct FloatChild: RemoteView {
  @RemoteBinding var width: RemoteFloat
  let written: RemoteFloat

  var body: some RemoteView { Bar(width: width, tap: $width.set(to: written)) }
}

private struct FloatMiddle: RemoteView {
  @RemoteBinding var width: RemoteFloat
  let written: RemoteFloat

  var body: some RemoteView { FloatChild(width: $width, written: written) }
}

private struct FloatDirectChild: RemoteView {
  let variable: RemoteVariable<Double>
  let written: RemoteFloat

  var body: some RemoteView { Bar(width: RemoteFloat(variable), tap: .set(variable, to: written)) }
}

// MARK: String

private struct StringChild: RemoteView {
  @RemoteBinding var title: RemoteString
  let written: String

  var body: some RemoteView { Label(text: title, tap: $title.set(to: written)) }
}

private struct StringMiddle: RemoteView {
  @RemoteBinding var title: RemoteString
  let written: String

  var body: some RemoteView { StringChild(title: $title, written: written) }
}

private struct StringDirectChild: RemoteView {
  let variable: RemoteVariable<String>
  let written: String

  var body: some RemoteView {
    Label(text: RemoteString(variable), tap: .set(variable, to: written))
  }
}

@Suite struct RemoteBindingBlindSpecTests {
  private static let documentSide = 100.0
  private let flag = RemoteVariable("flag", default: false)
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
    let child = IntChild(count: RemoteBinding(count), written: 0)

    #expect(child.count == RemoteInt(count))
  }

  @Test func aDoubleBindingReadsTheVariable() {
    let child = FloatChild(width: RemoteBinding(width), written: 0)

    #expect(child.width == RemoteFloat(width))
  }

  @Test func aStringBindingReadsTheVariable() {
    let child = StringChild(title: RemoteBinding(title), written: "")

    #expect(child.title == RemoteString(title))
  }

  // MARK: Actions

  @Test func boolToggleIsTheVariablesToggle() {
    let child = BoolToggleChild(isOn: RemoteBinding(flag))

    #expect(child.$isOn.toggle() == RemoteAction.toggle(flag))
  }

  @Test func intSetToAConstantIsTheVariablesSet() {
    let child = IntChild(count: RemoteBinding(count), written: 0)

    #expect(child.$count.set(to: 3) == RemoteAction.set(count, to: RemoteInt(3)))
  }

  @Test func intSetToAnExpressionIsTheVariablesSet() {
    let child = IntChild(count: RemoteBinding(count), written: 0)
    let expression = RemoteInt(otherCount) + 1

    #expect(child.$count.set(to: expression) == RemoteAction.set(count, to: expression))
  }

  @Test func doubleSetToAConstantIsTheVariablesSet() {
    let child = FloatChild(width: RemoteBinding(width), written: 0)

    #expect(child.$width.set(to: 0.5) == RemoteAction.set(width, to: RemoteFloat(0.5)))
  }

  @Test func doubleSetToAnExpressionIsTheVariablesSet() {
    let child = FloatChild(width: RemoteBinding(width), written: 0)
    let expression = otherWidth * 2

    #expect(child.$width.set(to: expression) == RemoteAction.set(width, to: expression))
  }

  @Test func stringSetToAConstantIsTheVariablesSet() {
    let child = StringChild(title: RemoteBinding(title), written: "")

    #expect(child.$title.set(to: "On") == RemoteAction.set(title, to: "On"))
  }

  // MARK: Document bytes

  @Test func boolToggleDocumentEqualsTheVariablesToggleDocument() throws {
    let expected = try bytes { BoolDirectChild(variable: flag, tap: .toggle(flag)) }

    #expect(try bytes { BoolToggleChild(isOn: RemoteBinding(flag)) } == expected)
  }

  @Test(arguments: [true, false])
  func boolSetToAConstantDocumentEqualsSetBoolDocument(written: Bool) throws {
    let expected = try bytes { BoolDirectChild(variable: flag, tap: .set(flag, to: written)) }

    #expect(
      try bytes { BoolSetChild(isOn: RemoteBinding(flag), written: written) } == expected)
  }

  @Test func intDocumentsEqualTheVariablesDocuments() throws {
    let values: [RemoteInt] = [3, RemoteInt(otherCount) + 1]

    for written in values {
      let expected = try bytes { IntDirectChild(variable: count, written: written) }

      #expect(try bytes { IntChild(count: RemoteBinding(count), written: written) } == expected)
    }
  }

  @Test func doubleDocumentsEqualTheVariablesDocuments() throws {
    let values: [RemoteFloat] = [0.5, otherWidth * 2]

    for written in values {
      let expected = try bytes { FloatDirectChild(variable: width, written: written) }

      #expect(try bytes { FloatChild(width: RemoteBinding(width), written: written) } == expected)
    }
  }

  @Test func stringDocumentEqualsTheVariablesDocument() throws {
    let expected = try bytes { StringDirectChild(variable: title, written: "On") }

    #expect(try bytes { StringChild(title: RemoteBinding(title), written: "On") } == expected)
  }

  // MARK: Two levels

  @Test func aBindingPassedThroughTwoLevelsWritesTheSameDocument() throws {
    let expected = try bytes {
      RemoteVStack {
        BoolDirectChild(variable: flag, tap: .toggle(flag))
        IntDirectChild(variable: count, written: RemoteInt(otherCount) + 1)
        FloatDirectChild(variable: width, written: otherWidth * 2)
        StringDirectChild(variable: title, written: "On")
      }
    }

    let actual = try bytes {
      RemoteVStack {
        BoolToggleMiddle(isOn: RemoteBinding(flag))
        IntMiddle(count: RemoteBinding(count), written: RemoteInt(otherCount) + 1)
        FloatMiddle(width: RemoteBinding(width), written: otherWidth * 2)
        StringMiddle(title: RemoteBinding(title), written: "On")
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
    let first = IntChild(count: RemoteBinding(count), written: 0)
    let second = IntChild(count: RemoteBinding(count), written: 0)

    #expect(first.$count.set(to: 4) == second.$count.set(to: 4))
    #expect(first.count == second.count)
  }

  @Test func twoBindingsToOneVariableWriteTheVariablesDocument() throws {
    let expected = try bytes {
      RemoteVStack {
        BoolDirectChild(variable: flag, tap: .toggle(flag))
        BoolDirectChild(variable: flag, tap: .toggle(flag))
        StringDirectChild(variable: title, written: "On")
        StringDirectChild(variable: title, written: "Off")
      }
    }

    let actual = try bytes {
      RemoteVStack {
        BoolToggleChild(isOn: RemoteBinding(flag))
        BoolToggleChild(isOn: RemoteBinding(flag))
        StringChild(title: RemoteBinding(title), written: "On")
        StringChild(title: RemoteBinding(title), written: "Off")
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
        BoolToggleButtonMiddle(isOn: RemoteBinding(flag))
      }
    }
    let session = try NativeSwiftDocumentSession.open(data: document.encodedData())
    func components(_ node: NativeSwiftNodeSnapshot) -> [NativeSwiftNodeSnapshot] {
      node.children.flatMap { child in child.kind == .content ? components(child) : [child] }
    }
    func stackChildren() throws -> [NativeSwiftNodeSnapshot] {
      components(try #require(components(try session.snapshot().root).first))
    }
    func indicatorVisibility() throws -> Int {
      try #require(try stackChildren().first).visibility
    }
    let button = try #require(try stackChildren().last)
    let before = try indicatorVisibility()

    _ = try session.click(componentID: button.componentID, timeSeconds: 0)
    let afterFirstTap = try indicatorVisibility()
    _ = try session.click(componentID: button.componentID, timeSeconds: 0)
    let afterSecondTap = try indicatorVisibility()

    #expect(button.visibility == NativeSwiftVisibility.visible)
    #expect(before == NativeSwiftVisibility.gone)
    #expect(afterFirstTap == NativeSwiftVisibility.visible)
    #expect(afterSecondTap == NativeSwiftVisibility.gone)
  }

}
