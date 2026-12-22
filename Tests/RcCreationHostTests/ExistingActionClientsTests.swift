import RcCreation
import Testing

/// A client model whose `VariableValue` defaults to `Double`, so `RemoteAction.set` picks the
/// `Double` setter for it.
private protocol FieldWithDoubleValue {
  associatedtype VariableValue: RemoteVariableValue & ExpressibleByIntegerLiteral = Double
}

extension RemoteInt: FieldWithDoubleValue {}

/// A client protocol `RemoteAction` meets with main's `toggle`; its target type is inferred.
private protocol TogglingAction {
  associatedtype ToggleTarget
  static func toggle(_ target: ToggleTarget) -> Self
}

/// A client protocol `RemoteAction` meets with main's `String` setter.
private protocol TextSettingAction {
  associatedtype TextTarget
  static func set(_ target: TextTarget, to value: String) -> Self
}

/// A client protocol `RemoteAction` meets with main's `RemoteInt` setter.
private protocol CountSettingAction {
  associatedtype CountTarget
  static func set(_ target: CountTarget, to value: RemoteInt) -> Self
}

/// A client protocol `RemoteAction` meets with main's `RemoteFloat` setter.
private protocol LevelSettingAction {
  associatedtype LevelTarget
  static func set(_ target: LevelTarget, to value: RemoteFloat) -> Self
}

/// A client protocol whose `RemoteBool` setter main does not have, so its default applies and
/// its target stays a `Bool` variable.
private protocol SwitchSettingAction {
  associatedtype SwitchTarget = RemoteVariable<Bool>
  static func set(_ target: SwitchTarget, to value: RemoteBool) -> Self
}

extension SwitchSettingAction where Self == RemoteAction {
  static func set(_ target: SwitchTarget, to value: RemoteBool) -> Self { .host(id: 1) }
}

extension SwitchSettingAction {
  /// Sets a `Double` variable, for a switch whose target is not a `Bool` variable.
  static func switchOn() -> RemoteAction { .set(RemoteVariable("value", default: 0.0), to: 1.0) }
}

extension SwitchSettingAction where SwitchTarget == RemoteVariable<Bool> {
  /// Sets the `Bool` variable, for a switch whose target is one.
  static func switchOn() -> RemoteAction { .set(RemoteVariable("value", default: false), to: true) }
}

extension RemoteAction: TogglingAction, TextSettingAction, CountSettingAction, LevelSettingAction,
  SwitchSettingAction
{}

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

  /// `set` with a string literal, for a setter of a `RemoteVariable<String>` and any literal type.
  private static func writingLiteralToStatus<Value: ExpressibleByStringLiteral>(
    _ set: @escaping (RemoteVariable<String>, Value) -> RemoteAction
  ) -> RemoteAction {
    set(status, "written")
  }

  /// `set` with a string literal, for a setter of a binding and any literal type.
  private static func writingLiteralThroughBinding<Value: ExpressibleByStringLiteral>(
    _ set: @escaping (Value) -> RemoteAction
  ) -> RemoteAction {
    set("written")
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

  /// A client protocol's own `VariableValue` default still decides which setter it calls, and
  /// the document that also reads that `Double` variable still encodes.
  @Test func aClientsVariableValueDefaultPicksTheSetter() throws {
    let resetVariable = RemoteVariable("value", default: 0.0)
    let expected = RemoteAction.set(resetVariable, to: 1.0)

    let action = Self.resetting(RemoteInt(0), RemoteAction.set)
    let document = RemoteDocument(width: 100, height: 80) {
      RemoteText("\(resetVariable)").onTapGesture(action)
    }
    let expectedDocument = RemoteDocument(width: 100, height: 80) {
      RemoteText("\(resetVariable)").onTapGesture(expected)
    }

    #expect(action == expected)
    #expect(try document.encodedData() == expectedDocument.encodedData())
  }

  /// A client protocol `RemoteAction` conforms to still infers main's variable as each target.
  @Test func aClientProtocolOnRemoteActionInfersTheVariableTarget() {
    #expect(RemoteAction.ToggleTarget.self == RemoteVariable<Bool>.self)
    #expect(RemoteAction.TextTarget.self == RemoteVariable<String>.self)
    #expect(RemoteAction.CountTarget.self == RemoteVariable<Int>.self)
    #expect(RemoteAction.LevelTarget.self == RemoteVariable<Double>.self)
    #expect(RemoteAction.SwitchTarget.self == RemoteVariable<Bool>.self)
  }

  /// The protocol's requirements, called generically, are main's variable actions.
  @Test func aClientProtocolOnRemoteActionCallsTheVariableActions() {
    let count = RemoteInt(Self.count) + 1
    let level = RemoteFloat(Self.level) * 2

    #expect(Self.toggling(RemoteAction.self, Self.flag) == .toggle(Self.flag))
    #expect(
      Self.settingText(RemoteAction.self, Self.status) == .set(Self.status, to: Self.written))
    #expect(Self.settingCount(RemoteAction.self, Self.count, count) == .set(Self.count, to: count))
    #expect(Self.settingLevel(RemoteAction.self, Self.level, level) == .set(Self.level, to: level))
  }

  /// A client protocol's extension chosen by its inferred target writes the `Bool` flag, and a
  /// document that also reads the flag still encodes, with the bytes of main's action.
  @Test func aClientProtocolsTargetPicksItsExtension() throws {
    let flag = RemoteVariable("value", default: false)
    let expected = RemoteAction.set(flag, to: true)

    let action = RemoteAction.switchOn()
    let document = RemoteDocument(width: 100, height: 80) {
      RemoteColor.blue.visible(if: RemoteBool(flag)).onTapGesture(action)
    }
    let expectedDocument = RemoteDocument(width: 100, height: 80) {
      RemoteColor.blue.visible(if: RemoteBool(flag)).onTapGesture(expected)
    }

    #expect(action == expected)
    #expect(try document.encodedData() == expectedDocument.encodedData())
  }

  /// `toggle`, as the protocol names it, on `target`.
  private static func toggling<Action: TogglingAction>(
    _ action: Action.Type, _ target: Action.ToggleTarget
  ) -> Action { Action.toggle(target) }

  /// The protocol's `String` setter writing `written` to `target`.
  private static func settingText<Action: TextSettingAction>(
    _ action: Action.Type, _ target: Action.TextTarget
  ) -> Action { Action.set(target, to: written) }

  /// The protocol's `RemoteInt` setter writing `value` to `target`.
  private static func settingCount<Action: CountSettingAction>(
    _ action: Action.Type, _ target: Action.CountTarget, _ value: RemoteInt
  ) -> Action { Action.set(target, to: value) }

  /// The protocol's `RemoteFloat` setter writing `value` to `target`.
  private static func settingLevel<Action: LevelSettingAction>(
    _ action: Action.Type, _ target: Action.LevelTarget, _ value: RemoteFloat
  ) -> Action { Action.set(target, to: value) }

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

  /// An unapplied `binding.set` handed to a client generic over string literals keeps main's
  /// `String` setter, though `set(toText:)` takes a literal too.
  @Test func anUnappliedBindingSetWithALiteralKeepsTheStringSetter() {
    let bareBindingSet = Self.writingLiteralThroughBinding(RemoteBinding(Self.status).set)

    #expect(bareBindingSet == .set(Self.status, to: Self.written as String))
  }

  /// `RemoteAction.set` and `RemoteAction.set(_:to:)` as function values, with the target's type
  /// left to a later call, name main's variable setters; so does `RemoteAction.toggle`.
  @Test func setReferencesWithALaterTargetNameTheVariableSetters() {
    let count = 7
    let constant = RemoteAction.set(Self.status, to: Self.written as String)

    let bareStatusLiteral = Self.writingLiteralToStatus(RemoteAction.set)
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

    #expect(bareStatusLiteral == constant)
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

  /// `RemoteAction.set(_:toText:)` as a function value, called from outside the module.
  @Test func theTextSetterIsUsableAsAFunctionValue() {
    let write: (RemoteVariable<String>, RemoteString) -> RemoteAction = RemoteAction.set(
      _:toText:)

    #expect(
      write(Self.status, RemoteString(Self.written))
        == .set(Self.status, toText: RemoteString(Self.written)))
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
