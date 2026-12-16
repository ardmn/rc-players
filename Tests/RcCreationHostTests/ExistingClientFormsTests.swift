import RcCreation
import Testing

/// A currency an app formats with its own interpolation.
private enum Currency { case euros }

extension DefaultStringInterpolation {
  fileprivate mutating func appendInterpolation(_ currency: Currency) { appendLiteral("€") }
}

/// Client forms the reviews built on main's actions and errors: each still compiles and gives
/// main's action or error, from a module that sees only the public API.
@Suite struct ExistingClientFormsTests {
  private static let status = RemoteVariable("status", default: "idle")
  private static let flag = RemoteVariable("flag", default: false)
  private static let count = RemoteVariable("n", default: 7)
  private static let level = RemoteVariable("level", default: 1.1)
  private static let written = "abc"
  private static let writtenCount = 9
  /// The longest string a document can hold, in UTF-8 bytes: AndroidX `Limits.MAX_STRING_SIZE`.
  private static let maxStringBytes = 4000

  /// A setter taking its value first, for a target given later.
  private static func valueFirst<Target, Value>(
    _ set: @escaping (Target, Value) -> RemoteAction, _ valueType: Value.Type
  ) -> (Value, Target) -> RemoteAction {
    { value, target in set(target, value) }
  }

  /// `set` with `true` when it equals `toggle`, else `toggle`, for a target given later.
  private static func trueOrToggle<Target, Value: ExpressibleByBooleanLiteral>(
    _ set: @escaping (Target, Value) -> RemoteAction,
    _ toggle: @escaping (Target) -> RemoteAction
  ) -> (Target) -> RemoteAction {
    { target in set(target, true) == toggle(target) ? .host(id: 1) : toggle(target) }
  }

  /// `make`, by default `RemoteAction.toggle`, as a value.
  private static func factory<Target>(
    _ make: @escaping (Target) -> RemoteAction = RemoteAction.toggle
  ) -> (Target) -> RemoteAction { make }

  /// `make`, by default `RemoteAction.toggle`, with no stated function type.
  private static func defaulted<Make>(_ make: Make = RemoteAction.toggle) -> Make { make }

  /// `set` curried: the value first, then the target.
  private static func curried<Target, Value>(
    _ set: @escaping (Target, Value) -> RemoteAction
  ) -> (Value) -> (Target) -> RemoteAction {
    { value in { target in set(target, value) } }
  }

  /// `make`, evaluated from an autoclosure.
  private static func captured<Make>(_ make: @autoclosure () -> Make) -> Make { make() }

  /// `set` with `true` when it equals `toggle`, else `toggle`, on `target`.
  private static func both<Target, Value: ExpressibleByBooleanLiteral>(
    _ set: (Target, Value) -> RemoteAction, _ toggle: (Target) -> RemoteAction, _ target: Target
  ) -> RemoteAction {
    set(target, true) == toggle(target) ? .host(id: 2) : toggle(target)
  }

  /// `make` called with a parameter pack.
  private static func built<each Argument>(
    _ make: (repeat each Argument) -> RemoteAction, _ arguments: repeat each Argument
  ) -> RemoteAction {
    make(repeat each arguments)
  }

  /// `set` on a state variable named `screen` that starts at the first case.
  private static func putting<State: RemoteStateValue>(
    _ set: (RemoteVariable<State>, State) -> RemoteAction, _ state: State
  ) -> RemoteAction {
    set(RemoteVariable("screen", default: State.allCases.first ?? state), state)
  }

  /// A screen a state variable selects.
  enum Screen: RemoteStateValue { case first, other }

  /// The name of every `RemoteEncodingError` case, by an exhaustive `switch` with no `default`.
  private static func caseName(_ error: RemoteEncodingError) -> String {
    switch error {
    case .conflictingVariable: "conflictingVariable"
    case .expressionTooLong: "expressionTooLong"
    case .invalidDisplayScale: "invalidDisplayScale"
    case .invalidDocumentSize: "invalidDocumentSize"
    case .invalidFontWeight: "invalidFontWeight"
    case .invalidFlexWeight: "invalidFlexWeight"
    case .invalidScrollOffset: "invalidScrollOffset"
    case .invalidSpacerMinLength: "invalidSpacerMinLength"
    case .invalidPageCount: "invalidPageCount"
    case .scrollPositionReused: "scrollPositionReused"
    case .invalidNumberFormat: "invalidNumberFormat"
    case .nonFiniteValue: "nonFiniteValue"
    case .integerOutOfRange: "integerOutOfRange"
    case .invalidImageSize: "invalidImageSize"
    case .unsupportedContent: "unsupportedContent"
    case .canvasSizeOutsideCanvas: "canvasSizeOutsideCanvas"
    case .wire: "wire"
    }
  }

  /// The error encoding a document that taps `action` throws, or `nil`.
  private static func encodingError(_ action: RemoteAction) -> RemoteEncodingError? {
    do {
      _ = try RemoteDocument(width: 100, height: 80) {
        RemoteColor.blue.onTapGesture(.set(count, to: writtenCount), action)
      }.encodedData()
      return nil
    } catch {
      return error
    }
  }

  @Test func aSetterTakingItsValueFirstInfersMainsSetter() {
    let write = Self.valueFirst(RemoteAction.set(_:to:), RemoteInt.self)

    #expect(write(1, Self.count) == .set(Self.count, to: RemoteInt(1)))
  }

  @Test func aBoolLiteralSetterBesideToggleInfersMainsActions() {
    let write = Self.trueOrToggle(RemoteAction.set(_:to:), RemoteAction.toggle(_:))

    #expect(write(Self.flag) == .toggle(Self.flag))
    #expect(
      Self.both(RemoteAction.set, RemoteAction.toggle, Self.flag) == .toggle(Self.flag))
  }

  @Test func toggleStoredAsAValueIsMainsToggle() throws {
    let erased: Any = RemoteAction.toggle
    let erasedToggle = try #require(erased as? @Sendable (RemoteVariable<Bool>) -> RemoteAction)
    let toggles = [RemoteAction.toggle, RemoteAction.toggle(_:)]

    #expect(erasedToggle(Self.flag) == .toggle(Self.flag))
    #expect([Self.flag].map(toggles[0]) == [.toggle(Self.flag)])
    #expect(Self.factory()(Self.flag) == .toggle(Self.flag))
    #expect(Self.defaulted()(Self.flag) == .toggle(Self.flag))
    #expect(Self.captured(RemoteAction.toggle)(Self.flag) == .toggle(Self.flag))
  }

  @Test func aCurriedSetterInfersMainsSetter() {
    let level = RemoteFloat(Self.count.defaultValue)

    #expect(Self.curried(RemoteAction.set)(level)(Self.level) == .set(Self.level, to: level))
  }

  @Test func aSetterThroughAParameterPackIsMainsSetter() {
    #expect(
      Self.built(RemoteAction.set, Self.status, Self.written)
        == .set(Self.status, to: Self.written))
  }

  @Test func aStateSetterAsAValueIsMainsSetter() {
    let screen = RemoteVariable("screen", default: Screen.first)

    #expect(Self.putting(RemoteAction.set, Screen.other) == .set(screen, to: Screen.other))
  }

  /// A Swift string literal that interpolates Swift and remote values is written as Swift text,
  /// through a variable as on main and through a binding the same way.
  @Test func anInterpolatedLiteralIsSwiftText() {
    let binding = RemoteBinding(Self.status)

    // The first integer a `Float` rounds.
    #expect(
      RemoteAction.set(
        Self.status, to: "Outer \("Inner \(1.5) \(1 << (Float.significandBitCount + 1) + 1)")")
        == .set(Self.status, to: "Outer Inner 1.5 16777217" as String))
    #expect(
      binding.set(to: "Flag \(Self.flag)") == .set(Self.status, to: "Flag \(Self.flag)"))
    #expect(
      binding.set(to: "Result \(1.5 + 0.25)") == .set(Self.status, to: "Result 1.75" as String))
  }

  /// An app's own `DefaultStringInterpolation` overload formats text, as on main.
  @Test func anAppsInterpolationOverloadFormatsTheText() throws {
    let euroText = "€"

    let shown = try RemoteDocument(width: 100, height: 80) {
      RemoteText("\(Currency.euros)")
    }.encodedData()
    let expected = try RemoteDocument(width: 100, height: 80) { RemoteText(euroText) }.encodedData()

    #expect(
      RemoteAction.set(Self.status, to: "\(Currency.euros)") == .set(Self.status, to: euroText))
    #expect(
      RemoteBinding(Self.status).set(to: "\(Currency.euros)") == .set(Self.status, to: euroText))
    #expect(shown == expected)
  }

  /// Main's refusals, read through an exhaustive switch over `RemoteEncodingError`.
  @Test func refusalsAreMainsErrors() {
    let tooLongText = String(repeating: "a", count: Self.maxStringBytes + 1)

    let refusals = [
      RemoteAction.set(Self.count, to: Int.max),
      .set(RemoteVariable("n", default: 1), to: RemoteInt(2)),
      .set(RemoteVariable("k", default: 1.2), to: Double.infinity),
      .set(Self.status, to: tooLongText),
    ].map { Self.encodingError($0).map(Self.caseName) }

    #expect(
      refusals == ["integerOutOfRange", "conflictingVariable", "nonFiniteValue", "wire"])
    #expect(Self.encodingError(.set(Self.count, to: Int(Int32.max))) == nil)
  }
}
