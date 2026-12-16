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

  /// A binding's text setter, new with bindings, also keeps a `String` built by
  /// `.init(stringLiteral:)` a Swift string.
  @Test func aBindingTakesAStringBuiltByItsLiteralInitializer() {
    let text: String = Self.written
    let binding = RemoteBinding(Self.status)

    #expect(
      RemoteAction.set(binding, to: .init(stringLiteral: text))
        == .set(binding, to: Self.written as String))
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

  /// `RemoteAction.set` as a function value, typed by its value or by a generic first argument,
  /// names main's variable setters.
  @Test func setReferencesTypedByEitherArgumentNameTheVariableSetters() {
    func setter<Value>(_ set: @escaping (RemoteVariable<String>, Value) -> RemoteAction)
      -> (Value) -> RemoteAction
    {
      { value in set(Self.status, value) }
    }
    func target<Target, Value>(
      _ set: @escaping (Target, Value) -> RemoteAction, _ value: Value
    ) -> (Target) -> RemoteAction {
      { variable in set(variable, value) }
    }
    let count = 7

    let writeText = setter(RemoteAction.set(_:to:))
    let setCount = target(RemoteAction.set(_:to:), RemoteInt(count))
    let setLevel = target(RemoteAction.set(_:to:), RemoteFloat(count))
    let setStatus = target(RemoteAction.set(_:to:), Self.written)
    let setStatusText = target(
      RemoteAction.set(_:toText:), RemoteSetterText(stringLiteral: Self.written))

    #expect(writeText(Self.written) == .set(Self.status, to: Self.written as String))
    #expect(setCount(Self.count) == .set(Self.count, to: RemoteInt(count)))
    #expect(setLevel(Self.level) == .set(Self.level, to: RemoteFloat(count)))
    #expect(setStatus(Self.status) == .set(Self.status, to: Self.written as String))
    #expect(
      setStatusText(Self.status)
        == .set(Self.status, toText: RemoteSetterText(stringLiteral: Self.written)))
  }

  /// A constant and an expression of the same value are different actions, and so are two
  /// `Double`s a `Float` cannot tell apart.
  @Test func actionsKeepTheValueTheyWereGiven() {
    let roundedAlike = (1.000_000_01, 1.000_000_02)

    #expect(RemoteAction.set(Self.count, to: 7 as Int) != .set(Self.count, to: RemoteInt(7)))
    #expect(
      RemoteAction.set(Self.status, to: Self.written as String)
        != .set(Self.status, to: RemoteString(Self.written)))
    #expect(Float(roundedAlike.0) == Float(roundedAlike.1))
    #expect(
      RemoteAction.set(Self.level, to: roundedAlike.0) != .set(Self.level, to: roundedAlike.1))
  }

  /// An action interpolated into a Swift string prints as main printed it.
  @Test(arguments: [
    ActionPrintCase(
      .set(count, to: 7),
      printedOnMain:
        "setInt(RcCreation.RemoteVariable<Swift.Int>(name: \"count\", defaultValue: 3), 7)"),
    ActionPrintCase(
      .set(level, to: 0.25),
      printedOnMain:
        "setDouble(RcCreation.RemoteVariable<Swift.Double>(name: \"level\", defaultValue: 0.5), 0.25)"
    ),
    ActionPrintCase(
      .set(status, to: "x"),
      printedOnMain:
        "setString(RcCreation.RemoteVariable<Swift.String>(name: \"status\", defaultValue: \"Idle\"), \"x\")"
    ),
    ActionPrintCase(
      .toggle(flag),
      printedOnMain:
        "toggle(RcCreation.RemoteVariable<Swift.Bool>(name: \"flag\", defaultValue: false))"),
  ])
  func anActionPrintsAsOnMain(_ action: ActionPrintCase) {
    #expect("\(action.action)" == "RemoteAction(kind: RcCreation.RemoteAction.Kind.\(action.kind))")
  }

  /// An action and the kind main printed for it.
  struct ActionPrintCase: Sendable, CustomTestStringConvertible {
    let action: RemoteAction
    let kind: String
    var testDescription: String { kind }

    init(_ action: RemoteAction, printedOnMain kind: String) {
      self.action = action
      self.kind = kind
    }
  }
}
