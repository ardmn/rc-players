import RcCreation
import Testing

/// A client model whose `VariableValue` defaults to `Double`, so `RemoteAction.set` picks the
/// `Double` setter for it.
private protocol FieldWithDoubleValue {
  associatedtype VariableValue: RemoteVariableValue & ExpressibleByIntegerLiteral = Double
}

/// A client model whose `VariableValue` defaults to `String`.
private protocol FieldWithStringValue {
  associatedtype VariableValue = String
}

extension RemoteInt: FieldWithDoubleValue {}
extension RemoteFloat: FieldWithStringValue {}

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
  private static func target() -> RemoteVariable<String> { status }
  private static func target() -> RemoteVariable<Bool> { flag }

  /// `set` with `status` as its target.
  private static func settingStatus<Value>(
    _ set: @escaping (RemoteVariable<String>, Value) -> RemoteAction
  ) -> (Value) -> RemoteAction {
    { value in set(status, value) }
  }

  /// `set` with `value`, for a target given later.
  private static func setting<Target, Value>(
    _ set: @escaping (Target, Value) -> RemoteAction, _ value: Value
  ) -> (Target) -> RemoteAction {
    { target in set(target, value) }
  }

  /// `set` with the literal `true`, for a target given later.
  private static func writingTrue<Target, Value: ExpressibleByBooleanLiteral>(
    _ set: @escaping (Target, Value) -> RemoteAction
  ) -> (Target) -> RemoteAction {
    { target in set(target, true) }
  }

  /// `set` with the literal `"written"` as a hashable string literal, for a target given later.
  private static func writingHashableLiteral<
    Target, Value: ExpressibleByStringLiteral & Hashable
  >(_ set: @escaping (Target, Value) -> RemoteAction) -> (Target) -> RemoteAction {
    { target in set(target, "written") }
  }

  /// `set` with the literal `"written"` as an interpolation, for a target given later.
  private static func writingInterpolation<Target, Value: ExpressibleByStringInterpolation>(
    _ set: @escaping (Target, Value) -> RemoteAction
  ) -> (Target) -> RemoteAction {
    { target in set(target, "written") }
  }

  /// `set` called on a variable of the model's value type, named `value`.
  private static func resetting<Field: FieldWithDoubleValue>(
    _ field: Field,
    _ set: (RemoteVariable<Field.VariableValue>, Field.VariableValue) -> RemoteAction
  ) -> RemoteAction {
    set(RemoteVariable("value", default: 0), 1)
  }

  /// A `String` setter labelled with the model's value.
  private static func labelling<Field: FieldWithStringValue>(
    _ field: Field, value: Field.VariableValue
  ) -> RemoteAction {
    .set(RemoteVariable("label", default: ""), to: String(describing: value))
  }

  /// A client protocol's own `VariableValue` default still decides which setter it calls, and
  /// the document that also reads that `Double` variable still encodes.
  @Test func aClientsVariableValueDefaultPicksTheSetter() throws {
    let value = RemoteVariable("value", default: 0.0)
    let expected = RemoteAction.set(value, to: 1.0)

    let action = Self.resetting(RemoteInt(0), RemoteAction.set)
    let document = RemoteDocument(width: 100, height: 80) {
      RemoteText("\(value)").onTapGesture(action)
    }
    let expectedDocument = RemoteDocument(width: 100, height: 80) {
      RemoteText("\(value)").onTapGesture(expected)
    }

    #expect(action == expected)
    #expect(try document.encodedData() == expectedDocument.encodedData())
  }

  /// A client protocol's `VariableValue = String` default still applies to a value type.
  @Test func aClientsStringVariableValueDefaultApplies() {
    let label = "42"

    #expect(
      Self.labelling(RemoteFloat(42), value: label)
        == .set(RemoteVariable("label", default: ""), to: label))
  }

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

  /// `RemoteAction.set` and `RemoteAction.set(_:to:)` as function values, with the target's type
  /// left to a later call, name main's variable setters; so does `RemoteAction.toggle`.
  @Test func setReferencesWithALaterTargetNameTheVariableSetters() {
    let count = 7
    let constant = RemoteAction.set(Self.status, to: Self.written as String)

    let bareText = Self.settingStatus(RemoteAction.set)
    let labelledText = Self.settingStatus(RemoteAction.set(_:to:))
    let bareTrue = Self.writingTrue(RemoteAction.set)
    let labelledTrue = Self.writingTrue(RemoteAction.set(_:to:))
    let bareLiteral = Self.writingHashableLiteral(RemoteAction.set)
    let labelledLiteral = Self.writingHashableLiteral(RemoteAction.set(_:to:))
    let bareInterpolation = Self.writingInterpolation(RemoteAction.set)
    let labelledInterpolation = Self.writingInterpolation(RemoteAction.set(_:to:))
    let bareFlag = Self.setting(RemoteAction.set, true as Bool)
    let labelledFlag = Self.setting(RemoteAction.set(_:to:), true as Bool)
    let bareCount = Self.setting(RemoteAction.set, RemoteInt(count))
    let labelledCount = Self.setting(RemoteAction.set(_:to:), RemoteInt(count))
    let bareLevel = Self.setting(RemoteAction.set, RemoteFloat(count))
    let labelledLevel = Self.setting(RemoteAction.set(_:to:), RemoteFloat(count))
    let bareStatus = Self.setting(RemoteAction.set, Self.written)
    let labelledStatus = Self.setting(RemoteAction.set(_:to:), Self.written)
    let flip = RemoteAction.toggle

    #expect([bareText, labelledText].map { $0(Self.written) } == [constant, constant])
    #expect(
      [bareTrue, labelledTrue, bareFlag, labelledFlag].map { $0(Self.flag) }
        == Array(repeating: .set(Self.flag, to: true), count: 4))
    #expect(
      [
        bareLiteral, labelledLiteral, bareInterpolation, labelledInterpolation, bareStatus,
        labelledStatus,
      ].map { $0(Self.status) } == Array(repeating: constant, count: 6))
    #expect(
      [bareCount, labelledCount].map { $0(Self.count) }
        == Array(repeating: .set(Self.count, to: RemoteInt(count)), count: 2))
    #expect(
      [bareLevel, labelledLevel].map { $0(Self.level) }
        == Array(repeating: .set(Self.level, to: RemoteFloat(count)), count: 2))
    #expect(flip(Self.flag) == .toggle(Self.flag))
  }

  /// A target chosen by its return type takes `.init(stringLiteral:)` as a Swift string.
  @Test func aTargetOverloadedOnItsTypeTakesAStringLiteralInitializer() {
    #expect(
      RemoteAction.set(Self.target(), to: .init(stringLiteral: Self.written))
        == .set(Self.status, to: Self.written as String))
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
