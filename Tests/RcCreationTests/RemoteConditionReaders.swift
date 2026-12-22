import Foundation
@_spi(RemoteComposeController) import RcNativePlayerCore
import Testing

@testable import RcCreation

/// One host write: the player takes an integer, a float or a string for a variable name.
enum ReaderHostWrite {
  case integer(String, Int)
  case float(String, Float)
  case string(String, String)

  /// The host variable name this write targets.
  var name: String {
    switch self {
    case .integer(let name, _), .float(let name, _), .string(let name, _): name
    }
  }
}

/// Every reader of a `RemoteBool` in one document: `RemoteIf`, `RemoteSwitch`, `visible(if:)` and
/// `RemoteBool.select` on text. A cell that shows a condition through this view asserts that the
/// four readers agree.
struct ConditionReadersView: RemoteView {
  let condition: RemoteBool

  var body: some RemoteView {
    RemoteVStack {
      RemoteIf(condition) {
        RemoteText(ConditionReaders.ifText)
      } else: {
        RemoteText(ConditionReaders.ifNotText)
      }
      RemoteSwitch(condition) { isTrue in
        if isTrue {
          RemoteText(ConditionReaders.switchText)
        } else {
          RemoteText(ConditionReaders.switchNotText)
        }
      }
      RemoteText(ConditionReaders.visibleText).visible(if: condition)
      RemoteText(
        condition.select(
          ifTrue: RemoteString(ConditionReaders.selectText),
          ifFalse: RemoteString(ConditionReaders.selectNotText)))
    }
  }
}

/// The host variables the condition cells read, and the observation of the player's shown texts.
enum ConditionReaders {
  static let ifText = "if"
  static let ifNotText = "ifNot"
  static let switchText = "switch"
  static let switchNotText = "switchNot"
  static let visibleText = "visible"
  static let selectText = "select"
  static let selectNotText = "selectNot"

  /// What the readers show, in tree order, for a true and a false condition. `visible(if:)`
  /// shows nothing when false.
  static let shownWhenTrue = [ifText, switchText, visibleText, selectText]
  static let shownWhenFalse = [ifNotText, switchNotText, selectNotText]

  static func expectedTexts(_ holds: Bool) -> [String] {
    holds ? shownWhenTrue : shownWhenFalse
  }

  /// The side of the box a tap cell clicks.
  static let tapBoxSide: RemoteFloat = 20

  /// The side of the square canvas every document uses.
  static let canvasSize = 200.0

  static func document(_ view: some RemoteView) -> RemoteDocument {
    RemoteDocument(width: canvasSize, height: canvasSize) { view }
  }

  static func open(_ view: some RemoteView) throws -> NativeSwiftDocumentSession {
    try NativeSwiftDocumentSession.open(data: document(view).encodedData())
  }

  /// Writes each value. A declared name must accept it; a name that is not declared must be listed
  /// in `namesTheFoldNeverReads` (a fold dropped it from the document) and the player must refuse
  /// it.
  static func apply(
    _ writes: [ReaderHostWrite], to session: NativeSwiftDocumentSession,
    declaredNames: Set<String>, namesTheFoldNeverReads: Set<String> = []
  ) {
    #expect(namesTheFoldNeverReads.isDisjoint(with: declaredNames), "\(namesTheFoldNeverReads)")
    for write in writes {
      let (name, isAccepted): (String, Bool) =
        switch write {
        case .integer(let name, let hostValue): (name, session.setInteger(hostValue, for: name))
        case .float(let name, let hostValue): (name, session.setFloat(hostValue, for: name))
        case .string(let name, let hostValue): (name, session.setString(hostValue, for: name))
        }
      if declaredNames.contains(name) {
        #expect(isAccepted, "\(write)")
      } else {
        #expect(
          namesTheFoldNeverReads.contains(name), "\(write) is neither declared nor fold-removed")
        #expect(!isAccepted, "\(write) targets a name the document no longer declares")
      }
    }
  }

  /// The player showing `view`, with the variable names its document declares, to write to and
  /// read from repeatedly. `namesTheFoldNeverReads` lists the host names a fold drops from the
  /// document.
  static func hosted(
    _ view: some RemoteView, namesTheFoldNeverReads: Set<String> = []
  ) throws -> HostedReaders {
    let encoded = try document(view).encode()
    return HostedReaders(
      player: try NativeSwiftDocumentSession.open(data: Data(encoded)),
      declaredNames: try DeclaredVariableNames.names(in: encoded),
      namesTheFoldNeverReads: namesTheFoldNeverReads)
  }

  /// The player showing `condition` through every reader.
  static func hosted(
    showing condition: RemoteBool, namesTheFoldNeverReads: Set<String> = []
  ) throws -> HostedReaders {
    try hosted(
      ConditionReadersView(condition: condition), namesTheFoldNeverReads: namesTheFoldNeverReads)
  }

  /// The texts every reader of `condition` shows after the host writes `writes`.
  static func shown(
    _ condition: RemoteBool, after writes: [ReaderHostWrite],
    namesTheFoldNeverReads: Set<String> = []
  ) throws -> [String] {
    let hosted = try hosted(showing: condition, namesTheFoldNeverReads: namesTheFoldNeverReads)
    hosted.apply(writes)
    return try hosted.player.readerTexts()
  }

  /// Taps the document's only clickable node.
  static func tapTheOnlyButton(in session: NativeSwiftDocumentSession, at second: Double) throws {
    try tapButton(number: 0, in: session, at: second)
  }

  /// Taps the clickable node at `number` in tree order, counting from 0.
  static func tapButton(
    number: Int, in session: NativeSwiftDocumentSession, at second: Double
  ) throws {
    let buttons = flatten(try session.snapshot().root).filter(\.isClickable)
    try #require(buttons.indices.contains(number), "no button \(number)")
    _ = try session.click(componentID: buttons[number].componentID, timeSeconds: second)
  }
}

/// A player running one condition's readers, and the variable names its document declares.
struct HostedReaders {
  let player: NativeSwiftDocumentSession
  let declaredNames: Set<String>
  let namesTheFoldNeverReads: Set<String>

  func apply(_ writes: [ReaderHostWrite]) {
    ConditionReaders.apply(
      writes, to: player, declaredNames: declaredNames,
      namesTheFoldNeverReads: namesTheFoldNeverReads)
  }
}

/// Host values and comparison rules the condition cells share, so no suite keeps its own copy.
enum ConditionFixtures {
  static let zeroHostInt = 0
  static let oneHostInt = 1

  /// Operands whose order decides a comparison: `smaller < larger`.
  static let smallerInt = 3
  static let largerInt = 5
  static let smallerFloat: Float = 1.5
  static let largerFloat: Float = 2.5

  /// Int32 values at the edges where a subtraction-based comparison overflows, and their
  /// neighbours (the Int32 range is the Int type of the AndroidX player).
  static let int32Min = Int(Int32.min)
  static let int32Max = Int(Int32.max)
  static let hostInts = [int32Min, int32Min + 1, -1, 0, 1, int32Max - 1, int32Max]

  /// Host Ints written into a Bool's name, outside the 0/1 contract.
  static let nonZeroHostInts = [-2, -1, 2, 3, int32Min, int32Max]

  /// The two values the Bool contract allows a host to write.
  static let boolContractHostInts = [zeroHostInt, oneHostInt]

  /// The inner condition's host values: both contract values and one non-zero value of each sign.
  static let innerHostInts = boolContractHostInts + [-1, 2]

  /// Float values a host can write, in the order: NaN, both infinities, both zeros, the largest
  /// finite magnitude of each sign, a subnormal (the smallest positive one), and one of each sign.
  static let hostFloats: [Float] = [
    .nan, .infinity, -.infinity, 0, -0.0, .greatestFiniteMagnitude, -.greatestFiniteMagnitude,
    .leastNonzeroMagnitude, 1, -1,
  ]

  /// Constants written in the document, non-finite ones included: a comparison with one folds or
  /// is written from finite constants only. Each is tried with itself, its neighbours and the
  /// host values above.
  static let constantFloats: [Float] = [
    .nan, .infinity, -.infinity, 0, -0.0, 1, -1, .greatestFiniteMagnitude,
    -.greatestFiniteMagnitude, .leastNonzeroMagnitude, -.leastNonzeroMagnitude,
  ]

  static let intRules = [
    IntRule(name: "<", build: { $0 < $1 }, holds: { $0 < $1 }),
    IntRule(name: "<=", build: { $0 <= $1 }, holds: { $0 <= $1 }),
    IntRule(name: ">", build: { $0 > $1 }, holds: { $0 > $1 }),
    IntRule(name: ">=", build: { $0 >= $1 }, holds: { $0 >= $1 }),
    IntRule(name: "==", build: { $0 == $1 }, holds: { $0 == $1 }),
    IntRule(name: "!=", build: { $0 != $1 }, holds: { $0 != $1 }),
  ]

  /// The DSL has `<`, `<=`, `>`, `>=` on `RemoteFloat` only; `==` and `!=` are not public API.
  static let floatRules = [
    FloatRule(name: "<", build: { $0 < $1 }, holds: { $0 < $1 }),
    FloatRule(name: "<=", build: { $0 <= $1 }, holds: { $0 <= $1 }),
    FloatRule(name: ">", build: { $0 > $1 }, holds: { $0 > $1 }),
    FloatRule(name: ">=", build: { $0 >= $1 }, holds: { $0 >= $1 }),
  ]

  static let hostIntPairs = hostInts.flatMap { first in
    hostInts.map { second in IntPair(first: first, second: second) }
  }
  static let hostFloatPairs = hostFloats.flatMap { first in
    hostFloats.map { second in FloatPair(first: first, second: second) }
  }
  static let constantFloatPairs = constantFloats.flatMap { first in
    constantFloats.map { second in FloatPair(first: first, second: second) }
  }

  /// A text select over two host text variables: the names the host writes, the defaults the
  /// document shows before a write, and the texts it writes.
  static let hostTrueName = "hostTrueText"
  static let hostFalseName = "hostFalseText"
  static let hostTrueDefault = "trueDefault"
  static let hostFalseDefault = "falseDefault"
  static let hostTrueWritten = "trueWritten"
  static let hostFalseWritten = "falseWritten"

  /// A text that shows one host text variable when `condition` holds and another when it does not.
  static func hostTextSelectView(_ condition: RemoteBool) -> RemoteText {
    let ifTrue: RemoteString = "\(RemoteVariable(hostTrueName, default: hostTrueDefault))"
    let ifFalse: RemoteString = "\(RemoteVariable(hostFalseName, default: hostFalseDefault))"
    return RemoteText(condition.select(ifTrue: ifTrue, ifFalse: ifFalse))
  }

  /// `x < 0` is tried at both Int32 edges, next to zero on each side, and at zero.
  static let signHostInts = [int32Min, -1, zeroHostInt, oneHostInt, int32Max]

  /// The order the Kotlin differential writes the host floats in. A write equal to the stored
  /// value (`-0.0 == 0`) keeps the old bits, so no zero (or NaN, written as 0/0) sits next to
  /// the other zero in this order.
  static let hostFloatWalk: [Float] = [
    .nan, .infinity, 0, -.infinity, -0.0, .greatestFiniteMagnitude, -.greatestFiniteMagnitude,
    .leastNonzeroMagnitude, 1, -1,
  ]
  static let hostFloatWalkPairs = hostFloatWalk.flatMap { first in
    hostFloatWalk.map { second in FloatPair(first: first, second: second) }
  }
}

struct IntRule: CustomTestStringConvertible {
  let name: String
  let build: @Sendable (RemoteInt, RemoteInt) -> RemoteBool
  let holds: @Sendable (Int, Int) -> Bool
  var testDescription: String { name }
}

struct FloatRule: CustomTestStringConvertible {
  let name: String
  let build: @Sendable (RemoteFloat, RemoteFloat) -> RemoteBool
  let holds: @Sendable (Float, Float) -> Bool
  var testDescription: String { name }
  var isLess: Bool { name == "<" }
  var isGreater: Bool { name == ">" }
  /// Whether `f op f` folds to a constant: `<` and `>` are false for every `f`; `<=` and `>=`
  /// are false for NaN, so they stay a comparison.
  var foldsOnItself: Bool { isLess || isGreater }
}

struct IntPair: CustomTestStringConvertible {
  let first: Int
  let second: Int
  var testDescription: String { "\(first),\(second)" }
}

struct FloatPair: CustomTestStringConvertible {
  let first: Float
  let second: Float
  var testDescription: String { "\(first),\(second)" }
}

/// The host variables and operands a condition cell builds from.
struct ConditionHost {
  let boolA = RemoteVariable("boolA", default: false)
  let boolB = RemoteVariable("boolB", default: false)
  let intX = RemoteVariable("intX", default: 0)
  let intY = RemoteVariable("intY", default: 0)
  let floatF = RemoteVariable("floatF", default: 0.0)
  let floatG = RemoteVariable("floatG", default: 0.0)
  let divisorF = RemoteVariable("divisorF", default: 1.0)
  let divisorG = RemoteVariable("divisorG", default: 1.0)

  var a: RemoteBool { RemoteBool(boolA) }
  var b: RemoteBool { RemoteBool(boolB) }
  var x: RemoteInt { RemoteInt(intX) }
  var y: RemoteInt { RemoteInt(intY) }
  /// A host float operand: the player refuses to write NaN or infinity into a float (`setFloat`
  /// returns false), so a host reaches them as `value / divisor`; a finite one has divisor 1.
  var f: RemoteFloat { RemoteFloat(floatF) / RemoteFloat(divisorF) }
  var g: RemoteFloat { RemoteFloat(floatG) / RemoteFloat(divisorG) }

  /// The writes that make operand `f` (or `g`) evaluate to `value`: 0/0, 1/0 or -1/0 for a NaN or
  /// an infinity.
  func floatWrites(_ value: Float, toG: Bool = false) -> [ReaderHostWrite] {
    let (valueName, divisorName) = toG ? (floatG.name, divisorG.name) : (floatF.name, divisorF.name)
    let (numerator, divisor): (Float, Float) =
      value.isNaN ? (0, 0) : value.isInfinite ? (value.sign == .minus ? -1 : 1, 0) : (value, 1)
    return [.float(valueName, numerator), .float(divisorName, divisor)]
  }
}

/// A condition a cell builds from the host variables, and the host writes that make it hold or
/// not: a host Bool, an Int `<`, an Int `==` a constant (whose negation unwraps to `!=`) and a
/// float `<`.
enum ConditionKind: CaseIterable, CustomTestStringConvertible {
  case hostBool
  case intComparison
  case intEqual
  case floatComparison

  var testDescription: String {
    switch self {
    case .hostBool: "host Bool"
    case .intComparison: "Int <"
    case .intEqual: "Int =="
    case .floatComparison: "float <"
    }
  }

  func condition(_ host: ConditionHost) -> RemoteBool {
    switch self {
    case .hostBool: host.a
    case .intComparison: host.x < host.y
    case .intEqual: host.x == RemoteInt(ConditionFixtures.largerInt)
    case .floatComparison: host.f < host.g
    }
  }

  func writes(holding holds: Bool, _ host: ConditionHost) -> [ReaderHostWrite] {
    typealias Operands = ConditionFixtures
    switch self {
    case .hostBool:
      return [.integer(host.boolA.name, holds ? Operands.oneHostInt : Operands.zeroHostInt)]
    case .intComparison:
      return [
        .integer(host.intX.name, holds ? Operands.smallerInt : Operands.largerInt),
        .integer(host.intY.name, holds ? Operands.largerInt : Operands.smallerInt),
      ]
    case .intEqual:
      return [.integer(host.intX.name, holds ? Operands.largerInt : Operands.smallerInt)]
    case .floatComparison:
      return host.floatWrites(holds ? Operands.smallerFloat : Operands.largerFloat)
        + host.floatWrites(holds ? Operands.largerFloat : Operands.smallerFloat, toG: true)
    }
  }
}
