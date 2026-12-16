import Foundation
import RcWireOperations
import Testing

@testable import RcCreation
@_spi(RemoteComposeController) @testable import RcNativePlayerCore

/// Actions that write variables and bindings, and the text a setter or a view interpolates,
/// read back through the native player.
@Suite struct RemoteSetActionTests {
  private func components(_ node: NativeSwiftNodeSnapshot) -> [NativeSwiftNodeSnapshot] {
    node.children.flatMap { child in child.kind == .content ? components(child) : [child] }
  }

  private func open(_ document: RemoteDocument) throws -> NativeSwiftDocumentSession {
    try NativeSwiftDocumentSession.open(data: document.encodedData())
  }

  /// A tap writes the visibility its action names.
  @Test func setVisibilityShowsAGoneView() throws {
    let shown = RemoteVariable("shown", default: RemoteVisibility.gone)
    let document = RemoteDocument(width: Self.setterDocumentSide, height: Self.setterDocumentSide) {
      RemoteVStack {
        RemoteColor.green.frame(width: Self.setterWidth, height: Self.setterHeight).visibility(
          shown)
        RemoteColor.blue.frame(width: Self.setterWidth, height: Self.setterHeight)
          .onTapGesture(.set(shown, to: .visible))
      }
    }
    let session = try open(document)
    let stack = try #require(components(try session.snapshot().root).first)
    let button = try #require(components(stack).last)

    _ = try session.click(componentID: button.componentID, timeSeconds: 0)

    let shownStack = try #require(components(try session.snapshot().root).first)
    #expect(components(shownStack).first?.visibility == NativeSwiftVisibility.visible)
  }

  /// A tap writes a Swift `String` the author holds to a text variable.
  @Test func setWritesATypedStringToATextVariable() throws {
    let status = RemoteVariable("status", default: "Idle")
    let running: String = "Running"
    let session = try open(
      Self.textSetterDocument(showing: RemoteString(status), actions: [.set(status, to: running)]))

    try tapSetter(in: session)

    #expect(try setterText(in: session) == running)
  }

  /// An interpolated remote value is read when the action runs, not printed as Swift text.
  @Test func setWritesInterpolatedRemoteValuesAtPlayTime() throws {
    let status = RemoteVariable("status", default: "Idle")
    let count = RemoteVariable("count", default: 3)
    let session = try open(
      Self.textSetterDocument(
        showing: RemoteString(status), actions: [.set(status, to: "Count \(count)")]))

    try tapSetter(in: session)

    #expect(try setterText(in: session) == "Count 3")
  }

  /// A Swift value in an interpolation is written as Swift prints it, and a remote `Bool` as
  /// `true` or `false` when the tap runs, instead of Swift's description of the whole text.
  @Test func setWritesSwiftValuesAndRemoteBoolsInAnInterpolation() throws {
    let status = RemoteVariable("status", default: "Idle")
    let count = RemoteVariable("count", default: 3)
    let isOn = RemoteVariable("isOn", default: false)
    let ratio = 1.5
    let session = try open(
      Self.textSetterDocument(
        showing: RemoteString(status),
        actions: [.set(status, to: "\(count) of \(ratio), \(isOn) \(!RemoteBool(isOn))")]))
    #expect(session.setInteger(1, for: isOn.name))

    try tapSetter(in: session)

    #expect(try setterText(in: session) == "\(count.defaultValue) of \(ratio), \(true) \(false)")
  }

  @Test(arguments: StaleTextSetterCase.all)
  func computedTextCannotReadAnEarlierWriteInTheSameTap(_ stale: StaleTextSetterCase) {
    let document = Self.textSetterDocument(
      showing: RemoteString(Tapped.status),
      actions: [stale.write, .set(Tapped.status, to: stale.text)])

    #expect(throws: RemoteEncodingError.textSetterReadsEarlierWrite) { _ = try document.encode() }
  }

  /// Players run a view's tap modifiers in different orders, so two that share a value one of
  /// them writes fail to encode, in either order.
  @Test(arguments: StackedTapCase.all)
  func tapModifiersSharingAWrittenValueFailToEncode(_ stacked: StackedTapCase) {
    let document = Self.textSetterDocument { square in
      square.onTapGesture(stacked.first).onTapGesture(stacked.second)
    }

    #expect(throws: RemoteEncodingError.tapModifiersShareVariable) { _ = try document.encode() }
  }

  /// Tap modifiers over separate values encode and all run on one tap.
  @Test func tapModifiersOverSeparateValuesAllRun() throws {
    let session = try open(
      Self.textSetterDocument(showing: "\(Tapped.count) \(Tapped.level)") { square in
        square.onTapGesture(.set(Tapped.count, to: Tapped.writtenCount))
          .onTapGesture(.set(Tapped.level, to: Tapped.writtenLevel))
      })

    try tapSetter(in: session)

    #expect(try setterText(in: session) == AndroidX.separateValuesText)
  }

  /// A Swift value in an interpolation is the text Swift prints for the same interpolation,
  /// whether it is an untyped literal, a typed value or a generic one.
  @Test(arguments: [
    // Untyped on purpose: 16_777_217 is `SwiftValues.firstIntegerAFloatRounds`.
    SwiftValueCase(
      "untyped literals", text: "Value \(1.5) \(16_777_217)",
      swiftText: "Value \(1.5) \(16_777_217)"),
    SwiftValueCase(
      "an untyped Bool literal", text: "\(true)", swiftText: "\(true)"),
    SwiftValueCase(
      "an untyped String literal", text: "\("quoted")", swiftText: "\("quoted")"),
    SwiftValueCase(
      "typed values", text: "\(SwiftValues.double) \(SwiftValues.float) \(SwiftValues.int)",
      swiftText: "\(SwiftValues.double) \(SwiftValues.float) \(SwiftValues.int)"),
    SwiftValueCase(
      "a typed Bool and String", text: "\(SwiftValues.bool) \(SwiftValues.string)",
      swiftText: "\(SwiftValues.bool) \(SwiftValues.string)"),
    SwiftValueCase(
      "a generic BinaryInteger", text: interpolated(SwiftValues.largeInt64),
      swiftText: "\(SwiftValues.largeInt64)"),
    SwiftValueCase(
      "a generic unsigned BinaryInteger", text: interpolated(SwiftValues.byte),
      swiftText: "\(SwiftValues.byte)"),
    SwiftValueCase(
      "a generic BinaryFloatingPoint", text: interpolatedNumber(Float(SwiftValues.double)),
      swiftText: "\(Float(SwiftValues.double))"),
    SwiftValueCase(
      "a Substring", text: "\(SwiftValues.substring)", swiftText: "\(SwiftValues.substring)"),
    SwiftValueCase(
      "a generic StringProtocol", text: interpolatedText(SwiftValues.substring),
      swiftText: "\(SwiftValues.substring)"),
    SwiftValueCase(
      "a Character and a Unicode.Scalar beside a remote variable",
      text: "\(Tapped.count)\(SwiftValues.character)\(SwiftValues.scalar)",
      swiftText: "\(Tapped.count.defaultValue)\(SwiftValues.character)\(SwiftValues.scalar)"),
  ])
  func setWritesSwiftValuesAsSwiftPrintsThem(_ value: SwiftValueCase) throws {
    let session = try open(
      Self.textSetterDocument(
        showing: RemoteString(Tapped.status), actions: [.set(Tapped.status, to: value.text)]))

    try tapSetter(in: session)

    #expect(try setterText(in: session) == value.swiftText)
  }

  @Test(arguments: [
    TapCase(
      "a direct copy of a written variable",
      actions: [
        .set(Tapped.source, to: Tapped.writtenSource),
        .set(Tapped.status, to: RemoteString(Tapped.source)),
      ],
      expectedText: Tapped.writtenSource),
    TapCase(
      "a text that reads an unchanged variable",
      actions: [
        .set(Tapped.count, to: Tapped.writtenCount),
        .set(Tapped.status, to: "Value \(Tapped.source)"),
      ],
      expectedText: "Value \(Tapped.source.defaultValue)"),
    TapCase(
      "a text that reads a variable before it is written",
      actions: [
        .set(Tapped.status, to: "Count \(Tapped.count)"),
        .set(Tapped.count, to: Tapped.writtenCount),
      ],
      expectedText: "Count \(Tapped.count.defaultValue)"),
    // A flat number expression runs with its action (CoreDocument.java:683-711), so it reads the
    // earlier write; a nested one reads its last frame, a known limitation.
    TapCase(
      "an integer expression that reads an earlier write",
      actions: [
        .set(Tapped.count, to: Tapped.writtenCount),
        .set(RemoteBinding(Tapped.count), to: RemoteInt(Tapped.count) + 1),
      ],
      shown: "\(Tapped.count)", expectedText: "\(Tapped.writtenCount + 1)"),
  ])
  func settersAllowedInOneTapReadTheValuesTheyShould(_ tap: TapCase) throws {
    let session = try open(Self.textSetterDocument(showing: tap.shown, actions: tap.actions))

    try tapSetter(in: session)

    #expect(try setterText(in: session) == tap.expectedText)
  }

  /// Every way to write a variable, by value type: a constant through the variable, an
  /// expression through a ``RemoteBinding``.
  @Test(arguments: [
    TapCase(
      "a constant Double", actions: [.set(Tapped.level, to: Tapped.writtenLevel)],
      shown: "\(Tapped.level, decimals: 1)", expectedText: "\(Tapped.writtenLevel)"),
    TapCase(
      "a constant Int", actions: [.set(Tapped.count, to: Tapped.writtenCount)],
      shown: "\(Tapped.count)", expectedText: "\(Tapped.writtenCount)"),
    TapCase(
      "a constant Bool", actions: [.set(Tapped.selected, to: true)],
      shown: "\(Tapped.selected)", expectedText: "\(true)"),
    TapCase(
      "a Bool binding",
      actions: [.set(RemoteBinding(Tapped.selected), to: !RemoteBool(Tapped.selected))],
      shown: "\(Tapped.selected)", expectedText: "\(!Tapped.selected.defaultValue)"),
    TapCase(
      "an Int binding",
      actions: [.set(RemoteBinding(Tapped.count), to: RemoteInt(Tapped.count) + 1)],
      shown: "\(Tapped.count)", expectedText: "\(Tapped.count.defaultValue + 1)"),
    TapCase(
      "a Float binding",
      actions: [.set(RemoteBinding(Tapped.level), to: RemoteFloat(Tapped.level) * 2)],
      shown: "\(Tapped.level, decimals: 1)", expectedText: "\(Tapped.level.defaultValue * 2)"),
    TapCase(
      "a String binding",
      actions: [.set(RemoteBinding(Tapped.status), to: "Count \(Tapped.count)")],
      expectedText: "Count \(Tapped.count.defaultValue)"),
  ])
  func setWritesEachValueType(_ tap: TapCase) throws {
    let session = try open(Self.textSetterDocument(showing: tap.shown, actions: tap.actions))

    try tapSetter(in: session)

    #expect(try setterText(in: session) == tap.expectedText)
  }

  /// Variables the parameterized taps write and show, with the values they write.
  private enum Tapped {
    static let status = RemoteVariable("status", default: "Idle")
    static let source = RemoteVariable("source", default: "before")
    static let count = RemoteVariable("count", default: 3)
    static let level = RemoteVariable("level", default: 0.5)
    static let selected = RemoteVariable("selected", default: false)
    static let writtenSource = "after"
    static let writtenCount = 7
    static let writtenLevel = 1.5
  }

  /// Swift values of each kind, with digits a Float would round.
  private enum SwiftValues {
    /// 2^24 + 1, the first integer a Float cannot hold.
    static let firstIntegerAFloatRounds = 16_777_217
    static let double = 0.1
    static let float = Float(firstIntegerAFloatRounds)
    static let int = firstIntegerAFloatRounds
    static let bool = true
    static let string = "text"
    static let substring = string.dropFirst()
    static let character = string.first ?? " "
    static let scalar = string.unicodeScalars.first ?? " "
    static let largeInt64 = Int64.max
    static let byte = UInt8.max
  }

  /// `value` interpolated by a function that knows only that it is a `BinaryInteger`.
  private static func interpolated<Integer: BinaryInteger>(_ value: Integer) -> RemoteString {
    "\(value)"
  }

  /// `value` interpolated by a function that knows only that it is a `BinaryFloatingPoint`.
  private static func interpolatedNumber<Number: BinaryFloatingPoint>(_ value: Number)
    -> RemoteString
  {
    "\(value)"
  }

  /// `value` interpolated by a function that knows only that it is a `StringProtocol`.
  private static func interpolatedText<Text: StringProtocol>(_ value: Text) -> RemoteString {
    "\(value)"
  }

  /// An interpolation of Swift values, and the text Swift's own `String` makes of it.
  struct SwiftValueCase: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let text: RemoteString
    let swiftText: String

    init(_ testDescription: String, text: RemoteString, swiftText: String) {
      (self.testDescription, self.text, self.swiftText) = (testDescription, text, swiftText)
    }
  }

  /// A write, then a text setter that computes `text` in the same tap.
  struct StaleTextSetterCase: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let write: RemoteAction
    let text: RemoteString

    init(_ testDescription: String, write: RemoteAction, text: RemoteString) {
      (self.testDescription, self.write, self.text) = (testDescription, write, text)
    }

    /// Each way a text can read a value: through text, a select, a float and a concatenation.
    static let all = [
      StaleTextSetterCase(
        "an integer through text", write: .set(Tapped.count, to: Tapped.writtenCount),
        text: "Count \(RemoteInt(Tapped.count) + 1)"),
      StaleTextSetterCase(
        "a toggle through select", write: .toggle(Tapped.selected),
        text: RemoteBool(Tapped.selected).select(ifTrue: "On", ifFalse: "Off")),
      StaleTextSetterCase(
        "a selected branch", write: .set(Tapped.source, to: Tapped.writtenSource),
        text: RemoteBool(Tapped.selected).select(ifTrue: "On", ifFalse: RemoteString(Tapped.source))
      ),
      StaleTextSetterCase(
        "a truncated float", write: .set(Tapped.level, to: Tapped.writtenLevel),
        text: "\(RemoteInt(truncating: RemoteFloat(Tapped.level)))"),
      StaleTextSetterCase(
        "a concatenation", write: .set(Tapped.source, to: Tapped.writtenSource),
        text: "Value \(Tapped.source)"),
    ]
  }

  /// Two tap modifiers' actions that share a value one of them writes.
  struct StackedTapCase: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let first: RemoteAction
    let second: RemoteAction

    init(_ testDescription: String, _ first: RemoteAction, then second: RemoteAction) {
      (self.testDescription, self.first, self.second) = (testDescription, first, second)
    }

    static let all = [
      StackedTapCase(
        "a computed text, then a write it reads", .set(Tapped.status, to: "Count \(Tapped.count)"),
        then: .set(Tapped.count, to: Tapped.writtenCount)),
      StackedTapCase(
        "a write, then a computed text that reads it",
        .set(Tapped.count, to: Tapped.writtenCount),
        then: .set(Tapped.status, to: "Count \(Tapped.count)")),
      StackedTapCase(
        "a write, then a direct copy of it", .set(Tapped.source, to: Tapped.writtenSource),
        then: .set(Tapped.status, to: RemoteString(Tapped.source))),
      StackedTapCase(
        "a number expression reading a write", .set(Tapped.count, to: Tapped.writtenCount),
        then: .set(RemoteBinding(Tapped.count), to: RemoteInt(Tapped.count) + 1)),
      StackedTapCase(
        "a host value reading a write", .set(Tapped.count, to: Tapped.writtenCount),
        then: .host("report", value: Tapped.count)),
      StackedTapCase(
        "two writes of one variable", .set(Tapped.count, to: Tapped.writtenCount),
        then: .set(Tapped.count, to: Tapped.writtenCount + 1)),
    ]
  }

  /// A standard Swift optional, present and `nil`, in a `default:` interpolation, written once
  /// into Swift's own `String` and once beside `Tapped.count` into a remote text.
  struct DefaultCase: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let swiftText: @Sendable (FallbackCalls) -> String
    let remoteText: @Sendable (FallbackCalls) -> RemoteString
    /// The cases for `present` and for `nil`, each interpolated by `swift` and by `remote`.
    static func presentAndMissing<Value: Sendable>(
      _ typeName: String, _ present: Value,
      swift: @escaping @Sendable (Value?, FallbackCalls) -> String,
      remote: @escaping @Sendable (Value?, FallbackCalls) -> RemoteString
    ) -> [DefaultCase] {
      [Value?.some(present), nil].map { optional in
        DefaultCase(
          testDescription: optional == nil ? "no \(typeName)" : "a \(typeName)",
          swiftText: { swift(optional, $0) }, remoteText: { remote(optional, $0) })
      }
    }

    static let missing = "none"
    // One closure pair per type: each literal must pick its overload for the concrete type.
    static let all = [
      presentAndMissing(
        "Int", SwiftValues.int, swift: { "\($0, default: $1.fallback())" },
        remote: { "\(Tapped.count) \($0, default: $1.fallback())" }),
      presentAndMissing(
        "UInt8", SwiftValues.byte,
        swift: { "\($0, default: $1.fallback())" },
        remote: { "\(Tapped.count) \($0, default: $1.fallback())" }),
      presentAndMissing(
        "Double", SwiftValues.double,
        swift: { "\($0, default: $1.fallback())" },
        remote: { "\(Tapped.count) \($0, default: $1.fallback())" }),
      presentAndMissing(
        "Float", SwiftValues.float,
        swift: { "\($0, default: $1.fallback())" },
        remote: { "\(Tapped.count) \($0, default: $1.fallback())" }),
      // Not text-output-streamable, so its default stays lazy, unlike Double's.
      presentAndMissing(
        "CGFloat", CGFloat(SwiftValues.double),
        swift: { "\($0, default: $1.fallback())" },
        remote: { "\(Tapped.count) \($0, default: $1.fallback())" }),
      presentAndMissing(
        "Bool", SwiftValues.bool, swift: { "\($0, default: $1.fallback())" },
        remote: { "\(Tapped.count) \($0, default: $1.fallback())" }),
      presentAndMissing(
        "String", SwiftValues.string,
        swift: { "\($0, default: $1.fallback())" },
        remote: { "\(Tapped.count) \($0, default: $1.fallback())" }),
      presentAndMissing(
        "Substring", SwiftValues.substring,
        swift: { "\($0, default: $1.fallback())" },
        remote: { "\(Tapped.count) \($0, default: $1.fallback())" }),
      presentAndMissing(
        "Character", SwiftValues.character,
        swift: { "\($0, default: $1.fallback())" },
        remote: { "\(Tapped.count) \($0, default: $1.fallback())" }),
      presentAndMissing(
        "Unicode.Scalar", SwiftValues.scalar,
        swift: { "\($0, default: $1.fallback())" },
        remote: { "\(Tapped.count) \($0, default: $1.fallback())" }),
    ].flatMap(\.self)
  }

  /// A `default:` fallback that counts how often the interpolation calls it.
  final class FallbackCalls {
    private(set) var count = 0

    func fallback() -> String {
      count += 1
      return DefaultCase.missing
    }
  }

  /// A tap with a host action: `first`, then `second` (empty when unused) as `onTapGesture`s in
  /// call order.
  struct HostActionTapCase: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let first: [RemoteAction]
    let second: [RemoteAction]

    init(_ testDescription: String, _ first: [RemoteAction], then second: [RemoteAction] = []) {
      (self.testDescription, self.first, self.second) = (testDescription, first, second)
    }

    static let refresh = RemoteAction.host(HostCallback.refresh)
    static let copy = RemoteAction.set(Tapped.status, to: RemoteString(Tapped.source))
    static let done = RemoteAction.set(Tapped.status, to: HostCallback.doneText)

    /// Taps where AndroidX reads a variable after the host action.
    static let readingAVariableAfterTheHost = [
      HostActionTapCase("a direct copy", [refresh, copy]),
      HostActionTapCase(
        "a computed text", [refresh, .set(Tapped.status, to: "Value \(Tapped.source)")]),
      HostActionTapCase(
        "a number expression",
        [refresh, .set(RemoteBinding(Tapped.count), to: RemoteInt(Tapped.count) + 1)]),
      HostActionTapCase(
        "a float expression",
        [refresh, .set(RemoteBinding(Tapped.level), to: RemoteFloat(Tapped.level) * 2)]),
      HostActionTapCase("a toggle", [.host(id: HostCallback.actionID), .toggle(Tapped.selected)]),
      HostActionTapCase(
        "a host value", [refresh, .host(HostCallback.report, value: Tapped.count)]),
      HostActionTapCase(
        "a host float value",
        [refresh, .host(HostCallback.report, value: RemoteFloat(Tapped.level))]),
      HostActionTapCase(
        "a host text value",
        [refresh, .host(HostCallback.report, value: RemoteString(Tapped.source))]),
      // AndroidX runs the first `onTapGesture` called first (`ComponentModifiers.java:270`).
      HostActionTapCase("a copy in the next modifier", [refresh], then: [copy]),
    ]
  }

  /// A tap's actions, the text the document shows and that text after the tap.
  struct TapCase: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let actions: [RemoteAction]
    let shown: RemoteString
    let expectedText: String

    init(
      _ testDescription: String, actions: [RemoteAction],
      shown: RemoteString = RemoteString(Tapped.status), expectedText: String
    ) {
      (self.testDescription, self.actions) = (testDescription, actions)
      (self.shown, self.expectedText) = (shown, expectedText)
    }
  }

  /// An interpolation holding a value with no text form, written straight into a setter and a
  /// text, so each call picks its overload from the literal as an author's code does.
  struct NoTextCase: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let write: RemoteAction
    let shown: RemoteText
    /// The type the error names.
    let typeName: String

    /// A state stored in a variable.
    enum Phase: RemoteStateValue { case idle, busy }

    /// A Swift value of a type the interpolation does not print.
    enum Unit { case percent }

    init(_ testDescription: String, write: RemoteAction, shown: RemoteText, of type: Any.Type) {
      (self.testDescription, self.write, self.shown) = (testDescription, write, shown)
      typeName = String(describing: type)
    }

    static let colorVariable = RemoteVariable("accent", default: RemoteColorValue.blue)
    static let visibilityVariable = RemoteVariable("shown", default: RemoteVisibility.gone)
    static let stateVariable = RemoteVariable("phase", default: Phase.idle)
    static let color = RemoteColor.blue
    static let binding = RemoteBinding(Tapped.selected)

    @available(*, deprecated, message: "interpolates values with no text form on purpose")
    static let all = [
      NoTextCase(
        "a colour variable", write: .set(Tapped.status, to: "Shown \(colorVariable)"),
        shown: RemoteText("Shown \(colorVariable)"), of: type(of: colorVariable)),
      NoTextCase(
        "a visibility variable", write: .set(Tapped.status, to: "Shown \(visibilityVariable)"),
        shown: RemoteText("Shown \(visibilityVariable)"), of: type(of: visibilityVariable)),
      NoTextCase(
        "a state-enum variable", write: .set(Tapped.status, to: "Shown \(stateVariable)"),
        shown: RemoteText("Shown \(stateVariable)"), of: type(of: stateVariable)),
      NoTextCase(
        "a RemoteColor", write: .set(Tapped.status, to: "Shown \(color)"),
        shown: RemoteText("Shown \(color)"), of: RemoteColor.self),
      NoTextCase(
        "a RemoteBinding", write: .set(Tapped.status, to: "Shown \(binding)"),
        shown: RemoteText("Shown \(binding)"), of: type(of: binding)),
      // Beside a remote value: one segment with no text form must not send the whole literal to
      // the `String` overload, which would print the remote value's description.
      NoTextCase(
        "an optional remote variable with a default",
        write: .set(Tapped.status, to: "\(Optional(Tapped.count), default: "none")"),
        shown: RemoteText("\(Optional(Tapped.count), default: "none")"),
        of: RemoteVariable<Int>?.self),
      NoTextCase(
        "a Swift enum beside a remote variable",
        write: .set(Tapped.status, to: "\(Tapped.count) \(Unit.percent)"),
        shown: RemoteText("\(Tapped.count) \(Unit.percent)"), of: Unit.self),
    ]
  }

  /// A value with no text form fails encoding in a tap's text setter, naming its type, instead
  /// of the `String` overload storing Swift's description of the text.
  @Test(arguments: NoTextCase.all)
  func interpolatingAValueWithoutATextFormIntoASetterFailsToEncode(_ value: NoTextCase) {
    let document = Self.textSetterDocument(
      showing: RemoteString(Tapped.status), actions: [value.write])

    #expect(throws: RemoteEncodingError.interpolationWithoutText(value.typeName)) {
      _ = try document.encode()
    }
  }

  /// The same holds for a text the document shows.
  @Test(arguments: NoTextCase.all)
  func interpolatingAValueWithoutATextFormIntoARemoteTextFailsToEncode(_ value: NoTextCase) {
    let document = RemoteDocument(width: Self.setterDocumentSide, height: Self.setterDocumentSide) {
      RemoteVStack { value.shown }
    }

    #expect(throws: RemoteEncodingError.interpolationWithoutText(value.typeName)) {
      _ = try document.encode()
    }
  }

  /// A `Double` variable and a float expression take their own overloads, not the one that
  /// throws for values without text: whole numbers show with no decimals.
  @Test func aDoubleVariableAndAFloatExpressionInAnInterpolationShowTheirValues() throws {
    let level = RemoteVariable("level", default: 3.0)
    let session = try open(
      Self.textSetterDocument(showing: "\(level) \(RemoteFloat(level) * 2)", actions: []))

    #expect(
      try setterText(in: session) == "\(Int(level.defaultValue)) \(Int(level.defaultValue * 2))")
  }

  /// A `String` variable takes its own overload and shows its default.
  @Test func aStringVariableInAnInterpolationShowsItsDefault() throws {
    let session = try open(
      Self.textSetterDocument(showing: "Status \(Tapped.status)", actions: []))

    #expect(try setterText(in: session) == "Status \(Tapped.status.defaultValue)")
  }

  /// A child view given a host variable's binding writes it through `$isOn` and reads it back,
  /// as a SwiftUI view does with a `Binding`.
  @Test func bindingPropertyWritesAndReadsTheVariableItWasGiven() throws {
    let wifi = RemoteVariable("wifi", default: false)
    let session = try open(
      RemoteDocument(width: Self.setterDocumentSide, height: Self.setterDocumentSide) {
        BoundSwitch(isOn: RemoteBinding(wifi))
      })

    try tapSetter(in: session)
    #expect(try setterText(in: session) == "On")
    #expect(session.setInteger(0, for: wifi.name))
    #expect(try setterText(in: session) == "Off")
  }

  /// Swift's `\(value, default:)` beside a remote value keeps the remote value live in a setter,
  /// printing the Swift value or its default, and calling the fallback, as Swift's `String` does.
  @Test(arguments: DefaultCase.all)
  func aSetterInterpolationWithADefaultMatchesSwift(_ optional: DefaultCase) throws {
    let (swiftCalls, remoteCalls) = (FallbackCalls(), FallbackCalls())
    let swiftText = optional.swiftText(swiftCalls)
    let session = try open(
      Self.textSetterDocument(actions: [.set(Tapped.status, to: optional.remoteText(remoteCalls))]))
    #expect(session.setInteger(Self.hostWrittenCount, for: Tapped.count.name))

    try tapSetter(in: session)

    #expect(try setterText(in: session) == "\(Self.hostWrittenCount) \(swiftText)")
    #expect(remoteCalls.count == swiftCalls.count)
  }

  // Only Xcode's Swift 6.4 standard library takes a throwing fallback (see RemoteValues.swift).
  #if compiler(>=6.4) && canImport(Darwin)
    /// A fallback that throws builds wherever Swift's `String` takes it: for the types whose
    /// `default:` takes a `String` the caller evaluates first.
    @Test func aThrowingFallbackBuildsWhereSwiftTakesIt() throws {
      func fallback() throws -> String { DefaultCase.missing }
      let swiftText: String = try """
      \(Double?.none, default: fallback()) \(Float?.none, default: fallback())
      \(String?.none, default: fallback()) \(Substring?.none, default: fallback())
      \(Character?.none, default: fallback()) \(Unicode.Scalar?.none, default: fallback())
      """
      let remoteText: RemoteString = try """
      \(Double?.none, default: fallback()) \(Float?.none, default: fallback())
      \(String?.none, default: fallback()) \(Substring?.none, default: fallback())
      \(Character?.none, default: fallback()) \(Unicode.Scalar?.none, default: fallback())
      """

      let session = try open(Self.textSetterDocument(showing: remoteText) { square in square })

      #expect(try setterText(in: session) == swiftText)
    }

    /// Any other optional Swift prints with a `String` default fails to encode, naming its type,
    /// and still takes a fallback that throws.
    @available(*, deprecated, message: "interpolates values with no text form on purpose")
    @Test func aThrowingFallbackForAnotherTypeFailsToEncode() throws {
      struct Tag: CustomStringConvertible, TextOutputStreamable {
        var description: String { "tag" }
        func write(to target: inout some TextOutputStream) { target.write(description) }
      }
      func fallback() throws -> String { DefaultCase.missing }
      let text: RemoteString = try "\(Tag?.none, default: fallback())"

      let document = Self.textSetterDocument(showing: text) { square in square }

      #expect(throws: RemoteEncodingError.interpolationWithoutText(String(describing: Tag?.self))) {
        _ = try document.encode()
      }
    }
  #endif

  /// AndroidX calls the host in place (`CoreDocument.java:1053`), the native player after the
  /// tap, so reading a variable after a host action fails to encode.
  @Test(arguments: HostActionTapCase.readingAVariableAfterTheHost)
  func readingAVariableAfterAHostActionFailsToEncode(_ tap: HostActionTapCase) {
    let document = Self.textSetterDocument { square in
      square.onTapGesture(tap.first).onTapGesture(tap.second)
    }

    #expect(throws: RemoteEncodingError.variableReadAfterHostAction) {
      _ = try document.encode()
    }
  }

  /// A host action AndroidX runs after every variable read encodes, and the tap writes what
  /// AndroidX writes while its callback writes `source`.
  @Test(
    arguments: [
      (
        HostActionTapCase(
          "a copy, then the host", [HostActionTapCase.copy, HostActionTapCase.refresh]),
        AndroidX.copyBeforeHostCallbackText
      ),
      (
        HostActionTapCase(
          "a copy, then the host in the next modifier", [HostActionTapCase.copy],
          then: [HostActionTapCase.refresh]),
        AndroidX.copyBeforeHostCallbackText
      ),
      (
        HostActionTapCase(
          "the host, then a constant write", [HostActionTapCase.refresh, HostActionTapCase.done]),
        HostCallback.doneText
      ),
      (
        HostActionTapCase(
          "two host actions", [HostActionTapCase.refresh, .host(HostCallback.report)]),
        Tapped.status.defaultValue
      ),
    ])
  func aHostActionAndroidXRunsLastEncodes(_ tap: HostActionTapCase, androidXText: String) throws {
    let session = try open(
      Self.textSetterDocument { square in square.onTapGesture(tap.first).onTapGesture(tap.second) })

    try tapSetter(in: session)

    #expect(try setterText(in: session) == androidXText)
  }

  /// A computed text setter copies the text the last frame stored, as AndroidX does
  /// (`ValueStringChangeActionOperation.java:91`): a host write made just before the tap shows
  /// once a frame has run (probes no-frame.rc and with-frame.rc).
  @Test(arguments: [
    (paintsAFrame: false, expected: AndroidX.computedCountBeforeAFrame),
    (paintsAFrame: true, expected: AndroidX.computedCountAfterAFrame),
  ])
  func aComputedSetterCopiesTheLastFramesText(paintsAFrame: Bool, expected: String) throws {
    let session = try open(
      Self.textSetterDocument(actions: [.set(Tapped.status, to: "Count \(Tapped.count)")]))
    let square = try #require(try setterRows(session).last)
    #expect(session.setInteger(Tapped.writtenCount, for: Tapped.count.name))
    if paintsAFrame { _ = try session.snapshot() }

    _ = try session.click(componentID: square.componentID, timeSeconds: 0)

    #expect(try setterText(in: session) == expected)
  }

  /// A reopened session's first tap computes the text from the declared values, as on main.
  @Test(arguments: InitialTextSetter.allCases)
  func aTapBeforeTheFirstSnapshotComputesTheTextFromTheDeclaredValues(
    _ initial: InitialTextSetter
  ) throws {
    let prepared = try NativeSwiftPreparedDocument.decode(
      data: Self.textSetterDocument(actions: [.set(Tapped.status, to: initial.setter)])
        .encodedData())
    let painted = NativeSwiftDocumentSession.open(prepared: prepared)
    let square = try #require(try setterRows(painted).last)
    // Each document declares only the variable its setter reads; the other writes are refused.
    _ = painted.setInteger(Tapped.writtenCount, for: Tapped.count.name)
    _ = painted.setInteger(1, for: Tapped.selected.name)
    _ = painted.setFloat(Float(Tapped.writtenLevel), for: Tapped.level.name)
    _ = try painted.snapshot()
    _ = try painted.click(componentID: square.componentID, timeSeconds: 0)
    let reopened = NativeSwiftDocumentSession.open(prepared: prepared)

    _ = try reopened.click(componentID: square.componentID, timeSeconds: 0)

    #expect(try setterText(in: reopened) == initial.textBeforeAFrame)
  }

  /// Codex r10 P2 1: a tap after a host's writes, before the first frame, computes the text from
  /// the writes, as on main.
  @Test(arguments: InitialTextSetter.allCases)
  func aTapAfterAHostWriteBeforeTheFirstSnapshotComputesTheTextFromTheWrite(
    _ initial: InitialTextSetter
  ) throws {
    let prepared = try NativeSwiftPreparedDocument.decode(
      data: Self.textSetterDocument(actions: [.set(Tapped.status, to: initial.setter)])
        .encodedData())
    let square = try #require(
      try setterRows(NativeSwiftDocumentSession.open(prepared: prepared)).last)
    let session = NativeSwiftDocumentSession.open(prepared: prepared)
    // Each document declares only the variable its setter reads; the other writes are refused.
    _ = session.setInteger(Tapped.writtenCount, for: Tapped.count.name)
    _ = session.setInteger(1, for: Tapped.selected.name)
    _ = session.setFloat(Float(Tapped.writtenLevel), for: Tapped.level.name)

    _ = try session.click(componentID: square.componentID, timeSeconds: 0)

    #expect(try setterText(in: session) == initial.textAfterHostWritesBeforeAFrame)
  }

  /// A direct copy of a variable reads the host's write before the first tap (probe
  /// copy-host.rc: AndroidX copies "After").
  @Test func aDirectCopyBeforeTheFirstTapCopiesTheHostsWrite() throws {
    let prepared = try NativeSwiftPreparedDocument.decode(
      data: Self.textSetterDocument(actions: [.set(Tapped.status, to: RemoteString(Tapped.source))])
        .encodedData())
    let square = try #require(
      try setterRows(NativeSwiftDocumentSession.open(prepared: prepared)).last)
    let session = NativeSwiftDocumentSession.open(prepared: prepared)
    #expect(session.setString(Tapped.writtenSource, for: Tapped.source.name))

    _ = try session.click(componentID: square.componentID, timeSeconds: 0)

    #expect(try setterText(in: session) == Tapped.writtenSource)
  }

  /// The setters of `aTapBeforeTheFirstSnapshotComputesTheTextFromTheDeclaredValues`.
  enum InitialTextSetter: CaseIterable, Sendable {
    case count, countPlusOne, selectedBranch, doubledLevel

    var setter: RemoteString {
      switch self {
      case .count: "Count \(Tapped.count)"
      case .countPlusOne: "Count \(RemoteInt(Tapped.count) + 1)"
      case .selectedBranch:
        RemoteBool(Tapped.selected).select(
          ifTrue: RemoteString(AndroidX.selectedBranchText),
          ifFalse: RemoteString(AndroidX.unselectedBranchText))
      case .doubledLevel: "Level \(RemoteFloat(Tapped.level) * 2)"
      }
    }

    /// What a tap copies on a freshly loaded document.
    var textBeforeAFrame: String {
      switch self {
      case .count: BeforeAFrame.countText
      case .countPlusOne: BeforeAFrame.nextCountText
      case .selectedBranch: AndroidX.unselectedBranchText
      case .doubledLevel: BeforeAFrame.doubledLevelText
      }
    }

    /// What a tap copies after the host's writes on a freshly loaded document.
    var textAfterHostWritesBeforeAFrame: String {
      self == .count ? BeforeAFrame.writtenCountText : textBeforeAFrame
    }
  }

  /// A `select` setter copies the branch the last frame picked: the host's condition and text
  /// show once a frame has run (probes mixed-false.rc and mixed-true.rc). `throughAnd` puts the
  /// condition inside an expression.
  @Test(
    arguments: [
      (paintsAFrame: false, expected: AndroidX.copyBeforeHostCallbackText),
      (paintsAFrame: true, expected: AndroidX.unselectedBranchText),
    ], [false, true])
  func aSelectSetterCopiesTheLastFramesBranch(
    _ frame: (paintsAFrame: Bool, expected: String), throughAnd: Bool
  ) throws {
    let selected = RemoteVariable("selected", default: true)
    let armed = RemoteVariable("armed", default: true)
    let condition = throughAnd ? RemoteBool(selected) && RemoteBool(armed) : RemoteBool(selected)
    let picked = condition.select(
      ifTrue: RemoteString(Tapped.source), ifFalse: RemoteString(AndroidX.unselectedBranchText))
    let session = try open(Self.textSetterDocument(actions: [.set(Tapped.status, to: picked)]))
    let square = try #require(try setterRows(session).last)
    _ = try session.snapshot()
    #expect(session.setInteger(0, for: selected.name))
    #expect(session.setString(Tapped.writtenSource, for: Tapped.source.name))
    if frame.paintsAFrame { _ = try session.snapshot() }

    _ = try session.click(componentID: square.componentID, timeSeconds: 0)

    #expect(try setterText(in: session) == frame.expected)
  }

  /// A computed number in a setter copies the last frame's value, the host's write after a frame
  /// (probes arithmetic-false.rc and arithmetic-true.rc).
  @Test(arguments: [
    (paintsAFrame: false, expected: AndroidX.nextCountBeforeAFrame),
    (paintsAFrame: true, expected: AndroidX.nextCountAfterAFrame),
  ])
  func aSetterNumberExpressionCopiesTheLastFramesValue(paintsAFrame: Bool, expected: String)
    throws
  {
    let session = try open(
      Self.textSetterDocument(actions: [
        .set(Tapped.status, to: "Count \(RemoteInt(Tapped.count) + 1)")
      ]))
    let square = try #require(try setterRows(session).last)
    _ = try session.snapshot()
    #expect(session.setInteger(Tapped.writtenCount, for: Tapped.count.name))
    if paintsAFrame { _ = try session.snapshot() }

    _ = try session.click(componentID: square.componentID, timeSeconds: 0)

    #expect(try setterText(in: session) == expected)
  }

  /// The same for a float expression.
  @Test(arguments: [
    (paintsAFrame: false, expected: AndroidX.doubledLevelText),
    (paintsAFrame: true, expected: AndroidX.doubledWrittenLevelText),
  ])
  func aSetterFloatExpressionCopiesTheLastFramesValue(paintsAFrame: Bool, expected: String)
    throws
  {
    let session = try open(
      Self.textSetterDocument(actions: [
        .set(Tapped.status, to: "Level \(RemoteFloat(Tapped.level) * 2)")
      ]))
    let square = try #require(try setterRows(session).last)
    _ = try session.snapshot()
    #expect(session.setFloat(Float(Tapped.writtenLevel), for: Tapped.level.name))
    if paintsAFrame { _ = try session.snapshot() }

    _ = try session.click(componentID: square.componentID, timeSeconds: 0)

    #expect(try setterText(in: session) == expected)
  }

  /// The same holds for a text the document shows.
  @Test func aTextInterpolationWithADefaultKeepsRemoteValuesLive() throws {
    let missingLabel: String? = nil
    let session = try open(
      Self.textSetterDocument(showing: "\(Tapped.count) \(missingLabel, default: "none")") {
        square in square
      })

    #expect(session.setInteger(Self.hostWrittenCount, for: Tapped.count.name))

    #expect(try setterText(in: session) == "\(Self.hostWrittenCount) none")
  }

  /// A remote integer prints as a float's digits, as AndroidX prints it: 2^24 + 1 shows as 2^24.
  @Test func aRemoteIntegerPastTwoToThe24PrintsAsAFloat() throws {
    let count = RemoteVariable("count", default: SwiftValues.firstIntegerAFloatRounds)
    let session = try open(
      Self.textSetterDocument(actions: [.set(Tapped.status, to: "Count \(count)")]))

    try tapSetter(in: session)

    #expect(try setterText(in: session) == AndroidX.largeCountText)
  }

  /// A host can write any integer to a Bool variable; a `select` on it shows a branch for every
  /// value, as AndroidX does once the writer clamps the index.
  @Test(arguments: [
    (written: 2, expected: AndroidX.selectAfterTwo),
    (written: -1, expected: AndroidX.selectAfterMinusOne),
  ])
  func aSelectOnABoolVariableHoldingAnyIntegerShowsABranch(written: Int, expected: String) throws {
    let session = try open(
      Self.textSetterDocument(
        showing: RemoteBool(Tapped.selected).select(ifTrue: "On", ifFalse: "Off"), actions: []))

    #expect(session.setInteger(written, for: Tapped.selected.name))

    #expect(try setterText(in: session) == expected)
  }

  /// A `select`'s index on the wire stays in its two-entry list for any integer a host writes to
  /// the Bool variable: AndroidX throws past the list (`DataListIds.java:148`); the native player
  /// clamps on its own, so the expression is evaluated here.
  @Test(arguments: [(written: 2, index: 1), (written: -1, index: 0)])
  func aSelectsIndexExpressionStaysInItsList(written: Int, index: Int) throws {
    let document = Self.textSetterDocument(
      showing: RemoteBool(Tapped.selected).select(ifTrue: "On", ifFalse: "Off"), actions: [])
    let operations = try WireDocument.load(from: document.encode()).operations
    let variableID = try #require(namedVariableID(Tapped.selected.name, in: operations))
    let indexExpression = try #require(lookupIndexExpression(in: operations))

    let evaluated = try NativeSwiftIntegerExpression.evaluate(
      mask: Int(indexExpression.mask), tokens: indexExpression.values.map(Int.init),
      values: [Int(variableID): written], offset: 0)

    #expect(evaluated == index)
  }

  private func namedVariableID(_ name: String, in operations: [WireOperation]) -> Int32? {
    operations.lazy.compactMap { operation -> Int32? in
      if case .namedVariable(let variable) = operation, variable.name == name {
        variable.varId
      } else {
        nil
      }
    }.first
  }

  /// The integer expression a document's first `TextLookup` reads its index from.
  private func lookupIndexExpression(in operations: [WireOperation]) -> IntegerExpression? {
    let indexIDs = operations.compactMap { operation -> Int32? in
      if case .textLookup(let lookup) = operation {
        IdEncoding.idFromNanBits(Int32(bitPattern: lookup.index.bitPattern))
      } else {
        nil
      }
    }
    return operations.lazy.compactMap { operation -> IntegerExpression? in
      if case .integerExpression(let expression) = operation, expression.id == indexIDs.first {
        expression
      } else {
        nil
      }
    }.first
  }

  /// `false && x` and `x && false` are `false`, so a `select` on them folds and a write to its
  /// other branch is not a stale read.
  @Test(arguments: [true, false])
  func aWriteToABranchAConstantConditionNeverSelectsIsAllowed(constantFirst: Bool) throws {
    let never = RemoteBool(false)
    let selected = RemoteBool(Tapped.selected)
    let unreachable = (constantFirst ? never && selected : selected && never)
      .select(
        ifTrue: RemoteString(Tapped.source), ifFalse: RemoteString(AndroidX.unreachableBranchText))
    let session = try open(
      Self.textSetterDocument(
        showing: RemoteString(Tapped.status),
        actions: [
          .set(Tapped.source, to: Tapped.writtenSource), .set(Tapped.status, to: unreachable),
        ]))

    try tapSetter(in: session)

    #expect(try setterText(in: session) == AndroidX.unreachableBranchText)
  }

  /// `true || x` and `x || true` are `true`, so the same holds for its `false` branch.
  @Test(arguments: [true, false])
  func aWriteToTheBranchAnAlwaysTrueConditionSkipsIsAllowed(constantFirst: Bool) throws {
    let always = RemoteBool(true)
    let selected = RemoteBool(Tapped.selected)
    let unreachable = (constantFirst ? always || selected : selected || always)
      .select(
        ifTrue: RemoteString(Self.alwaysPickedText), ifFalse: RemoteString(Tapped.source))
    let session = try open(
      Self.textSetterDocument(
        actions: [
          .set(Tapped.source, to: Tapped.writtenSource), .set(Tapped.status, to: unreachable),
        ]))

    try tapSetter(in: session)

    #expect(try setterText(in: session) == Self.alwaysPickedText)
  }

  /// The branch an always-true condition picks.
  private static let alwaysPickedText = "On"

  /// The integer a host writes to `Tapped.count` before a tap.
  private static let hostWrittenCount = 8

  /// Texts AndroidX's CoreDocument showed for the bytes this writer encodes, select indices
  /// clamped, at eea249910d72.
  private enum AndroidX {
    static let largeCountText = "Count 16777216"
    /// `writtenCount` and `writtenLevel`, the level with no decimals.
    static let separateValuesText = "7 1"
    static let selectAfterTwo = "On"
    static let selectAfterMinusOne = "Off"
    static let unreachableBranchText = "Off"
    /// `Tapped.source`'s default: the copy runs before the host's callback writes it.
    static let copyBeforeHostCallbackText = "before"
    /// The host wrote `Tapped.writtenCount`, and no frame ran (probes/no-frame.rc).
    static let computedCountBeforeAFrame = "Count 3"
    /// The host wrote `Tapped.writtenCount`, then a frame ran.
    static let computedCountAfterAFrame = "Count 7"
    /// `count + 1` before and after a frame (probes/arithmetic-false.rc, arithmetic-true.rc).
    static let nextCountBeforeAFrame = "Count 4"
    static let nextCountAfterAFrame = "Count 8"
    /// What `select` shows once its condition is false (probes/select-no-frame.rc).
    static let unselectedBranchText = "Off"
    /// `Tapped.writtenLevel` doubled, 3, which a remote float prints without decimals.
    static let doubledWrittenLevelText = "Level 3"
    /// `Tapped.level`'s default doubled, 1, as the frame before the host's write printed it.
    static let doubledLevelText = "Level 1"
    static let selectedBranchText = "On"
  }

  /// What a tap before the first frame copies: main computes the text again from the current
  /// values, and an expression no frame has run reads 0. AndroidX copies its load pass's texts
  /// (`Count 3`, `Count 4`, `Off`, `Level 1`; probes no-frame.rc, arithmetic-false.rc,
  /// select-no-frame.rc); matching it is tracked separately.
  private enum BeforeAFrame {
    static let countText = "Count 3"
    static let writtenCountText = "Count \(Tapped.writtenCount)"
    static let nextCountText = "Count 0"
    static let doubledLevelText = "Level 0"
  }

  /// The host actions the tap tests send. The AndroidX probe answers `refresh` by writing
  /// `Tapped.source`.
  private enum HostCallback {
    static let refresh = "refresh"
    static let report = "report"
    static let actionID = 1
    static let doneText = "Done"
  }

  /// Shows its binding as "On" or "Off" above a square that flips it.
  private struct BoundSwitch: RemoteView {
    @RemoteBinding var isOn: RemoteBool

    var body: some RemoteView {
      RemoteVStack {
        RemoteText(isOn.select(ifTrue: "On", ifFalse: "Off"))
        RemoteColor.blue.frame(width: setterWidth, height: setterHeight)
          .onTapGesture(.toggle($isOn))
      }
    }
  }

  /// A text showing `shown` above a square that runs `actions` when tapped.
  private static func textSetterDocument(
    showing shown: RemoteString = RemoteString(Tapped.status), actions: [RemoteAction]
  )
    -> RemoteDocument
  {
    textSetterDocument(showing: shown) { square in square.onTapGesture(actions) }
  }

  /// A text showing `shown` above a square given its tap modifiers by `tapping`.
  private static func textSetterDocument(
    showing shown: RemoteString = RemoteString(Tapped.status),
    tapping: (RemoteModifiedContent<RemoteColor>) -> some RemoteView
  ) -> RemoteDocument {
    let square = tapping(RemoteColor.blue.frame(width: setterWidth, height: setterHeight))
    return RemoteDocument(width: setterDocumentSide, height: setterDocumentSide) {
      RemoteVStack {
        RemoteText(shown)
        square
      }
    }
  }

  /// Any size that fits the text and the square; the tests tap the square by its id.
  private static let setterDocumentSide = 100.0
  private static let setterWidth: RemoteFloat = 40
  private static let setterHeight: RemoteFloat = 20

  /// The text and the square of a ``textSetterDocument(showing:actions:)``.
  private func setterRows(_ session: NativeSwiftDocumentSession) throws
    -> [NativeSwiftNodeSnapshot]
  {
    components(try #require(components(try session.snapshot().root).first))
  }

  private func tapSetter(in session: NativeSwiftDocumentSession) throws {
    let square = try #require(try setterRows(session).last)
    _ = try session.click(componentID: square.componentID, timeSeconds: 0)
  }

  private func setterText(in session: NativeSwiftDocumentSession) throws -> String? {
    try setterRows(session).first?.text?.value
  }
}
