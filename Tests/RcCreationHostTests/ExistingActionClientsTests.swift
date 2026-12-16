import RcCreation
import Testing

/// Clients of the actions main had compile and build the same actions, from a module that sees
/// only the public API.
@Suite struct ExistingActionClientsTests {
  private static let status = RemoteVariable("status", default: "Idle")
  private static let count = RemoteVariable("count", default: 3)
  private static let level = RemoteVariable("level", default: 0.5)
  private static let flag = RemoteVariable("flag", default: false)
  private static let written = "written"

  private static func title() -> String { written }
  private static func title() -> RemoteString { RemoteString("remote") }
  private static func make<Text: ExpressibleByStringLiteral>() -> Text { "written" }
  private static func passThrough<Text>(_ text: Text) -> Text { text }

  /// A `String` from a typed value, a return-type overload or a generic writes the constant.
  @Test func aSwiftStringFromAnyExpressionWritesTheConstantSetter() {
    let text: String = Self.written
    var builtText = ""
    builtText += Self.written
    let constant = RemoteAction.set(Self.status, to: Self.written as String)

    let actions: [RemoteAction] = [
      .set(Self.status, to: .init(stringLiteral: text)),
      .set(Self.status, to: .init(stringLiteral: builtText)),
      .set(Self.status, to: .init(stringLiteral: Self.title())),
      .set(Self.status, to: .init(stringLiteral: "written")),
      .set(Self.status, to: Self.title()),
      .set(Self.status, to: Self.make()),
      .set(Self.status, to: Self.passThrough(text)),
    ]

    #expect(actions.allSatisfy { $0 == constant })
  }

  /// `RemoteAction.set(_:to:)` and `RemoteAction.toggle` as function values name main's actions.
  @Test func actionReferencesNameTheVariableActions() {
    func setter<Value>(_ set: @escaping (RemoteVariable<String>, Value) -> RemoteAction)
      -> (Value) -> RemoteAction
    {
      { value in set(Self.status, value) }
    }
    let write = setter(RemoteAction.set(_:to:))
    let flip = RemoteAction.toggle

    #expect(write(Self.written) == .set(Self.status, to: Self.written as String))
    #expect(flip(Self.flag) == .toggle(Self.flag))
  }

  /// A constant and an expression of the same value are different actions, and so are two
  /// `Double`s a `Float` cannot tell apart.
  @Test func actionsKeepTheValueTheyWereGiven() {
    let roundedAlike = (1.000_000_01, 1.000_000_02)

    #expect(RemoteAction.set(Self.count, to: 7 as Int) != .set(Self.count, to: RemoteInt(7)))
    #expect(Float(roundedAlike.0) == Float(roundedAlike.1))
    #expect(
      RemoteAction.set(Self.level, to: roundedAlike.0) != .set(Self.level, to: roundedAlike.1))
  }

  /// An action interpolated into a Swift string prints as main printed it.
  @Test func anActionPrintsAsOnMain() {
    let printedOnMain =
      "RemoteAction(kind: RcCreation.RemoteAction.Kind.setInt(RcCreation.RemoteVariable<Swift.Int>"
      + "(name: \"count\", defaultValue: 3), 7))"

    #expect("\(RemoteAction.set(Self.count, to: 7))" == printedOnMain)
  }
}
