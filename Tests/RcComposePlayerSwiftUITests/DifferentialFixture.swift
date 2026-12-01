import Foundation

@_spi(Conformance) @_spi(RemoteComposeController) @testable import RcNativePlayerCore

/// A kind of step, by the letter the fixture spells it with (the Kotlin side's
/// `DifferentialStepKind`).
enum DifferentialStepKind: String, CaseIterable, Decodable {
  case setFloat = "F"
  case setInteger = "I"
  case setBoolean = "B"
  case setString = "S"
  case setColor = "C"
  case setLong = "L"
  case setFloatArray = "A"
  /// A host's clear: answered by the controller, but no write of a value.
  case clear = "X"
  case click = "K"
  case reopen = "R"
  case frame = "P"

  var isHostWrite: Bool {
    switch self {
    case .setFloat, .setInteger, .setBoolean, .setString, .setColor, .setLong, .setFloatArray: true
    case .clear, .click, .reopen, .frame: false
    }
  }
}

/// What a click action writes, as the fixture spells it (Kotlin's `DifferentialClickKind`).
enum DifferentialClickKind: String, CaseIterable, Decodable {
  case integer = "int"
  case integerExpression = "intExpression"
  case float
  case floatExpression
  case text
}

/// The variable types the fixture declares, from their wire type.
enum DifferentialVariableType {
  case integer, float, string, color, long, floatArray

  init(wireType: Int) throws {
    switch wireType {
    case NativeSwiftNamedVariableType.int: self = .integer
    case NativeSwiftNamedVariableType.float: self = .float
    case NativeSwiftNamedVariableType.string: self = .string
    case NativeSwiftNamedVariableType.color: self = .color
    case NativeSwiftNamedVariableType.long: self = .long
    case NativeSwiftNamedVariableType.floatArray: self = .floatArray
    default: throw DifferentialFixture.Malformed(reason: "no spelling for type \(wireType)")
    }
  }
}

/// One step: `[letter, arguments...]`, a float as its bits and a colour as its unsigned ARGB.
enum DifferentialOp: CustomStringConvertible, Decodable {
  case setFloat(name: String, float: Float)
  case setInteger(name: String, integer: Int32)
  case setBoolean(name: String, boolean: Bool)
  case setString(name: String, stringIndex: Int)
  case setColor(name: String, argb: UInt32)
  case setLong(name: String, long: Int64)
  case setFloatArray(name: String, floats: [Float])
  case clear(name: String)
  case click(componentID: Int)
  case reopen
  case frame

  init(from decoder: Decoder) throws {
    var row = try decoder.unkeyedContainer()
    switch try row.decode(DifferentialStepKind.self) {
    case .setFloat:
      self = .setFloat(
        name: try row.decode(String.self), float: Float(bitPattern: try row.decode(UInt32.self)))
    case .setInteger:
      self = .setInteger(name: try row.decode(String.self), integer: try row.decode(Int32.self))
    case .setBoolean:
      self = .setBoolean(name: try row.decode(String.self), boolean: try row.decode(Bool.self))
    case .setString:
      self = .setString(name: try row.decode(String.self), stringIndex: try row.decode(Int.self))
    case .setColor:
      self = .setColor(name: try row.decode(String.self), argb: try row.decode(UInt32.self))
    case .setLong:
      let name = try row.decode(String.self)
      let spelled = try row.decode(String.self)
      guard let long = Int64(spelled) else {
        throw DifferentialFixture.Malformed(reason: "long \(spelled) is not an Int64")
      }
      self = .setLong(name: name, long: long)
    case .setFloatArray:
      self = .setFloatArray(
        name: try row.decode(String.self),
        floats: try row.decode([UInt32].self).map(Float.init(bitPattern:)))
    case .clear: self = .clear(name: try row.decode(String.self))
    case .click: self = .click(componentID: try row.decode(Int.self))
    case .reopen: self = .reopen
    case .frame: self = .frame
    }
    try row.expectEnd()
  }

  /// The written value as the controllers compare it (a float by its bits, every NaN alike); nil
  /// for a step that writes nothing.
  var comparableWrittenValue: String? {
    switch self {
    case .setFloat(_, let float): "\(kind.rawValue)\(DifferentialSpelling.float(float))"
    case .setInteger(_, let integer): "\(kind.rawValue)\(integer)"
    case .setBoolean(_, let boolean): "\(kind.rawValue)\(boolean)"
    case .setString(_, let index): "\(kind.rawValue)\(index)"
    case .setColor(_, let argb): "\(kind.rawValue)\(argb)"
    case .setLong(_, let long): "\(kind.rawValue)\(long)"
    case .setFloatArray(_, let floats): "\(kind.rawValue)\(DifferentialSpelling.floatArray(floats))"
    case .clear, .click, .reopen, .frame: nil
    }
  }

  var kind: DifferentialStepKind {
    switch self {
    case .setFloat: .setFloat
    case .setInteger: .setInteger
    case .setBoolean: .setBoolean
    case .setString: .setString
    case .setColor: .setColor
    case .setLong: .setLong
    case .setFloatArray: .setFloatArray
    case .clear: .clear
    case .click: .click
    case .reopen: .reopen
    case .frame: .frame
    }
  }

  var description: String {
    switch self {
    case .setFloat(let name, let float):
      "setFloat(\(float) [bits \(DifferentialSpelling.float(float))], \"\(name)\")"
    case .setInteger(let name, let integer): "setInteger(\(integer), \"\(name)\")"
    case .setBoolean(let name, let boolean): "setBoolean(\(boolean), \"\(name)\")"
    case .setString(let name, let index): "setString(strings[\(index)], \"\(name)\")"
    case .setColor(let name, let argb): "setColor(\(DifferentialSpelling.color(argb)), \"\(name)\")"
    case .setLong(let name, let long): "setLong(\(long), \"\(name)\")"
    case .setFloatArray(let name, let floats):
      "setFloatArray(\(floats) [bits \(DifferentialSpelling.floatArray(floats))], \"\(name)\")"
    case .clear(let name): "clear(\"\(name)\")"
    case .click(let component): "click(\(component))"
    case .reopen: "reopen"
    case .frame: "frame"
    }
  }
}

/// `[op, accepted or null, [[variable, value], ...]]`.
struct DifferentialStep: Decodable {
  let op: DifferentialOp
  /// The Kotlin player's answer to a host write; nil for any other step.
  let kotlinAccepted: Bool?
  /// The variables the step changed on the Kotlin player.
  let changes: [Change]

  /// Whether the step sets its target to a value of its own: a host write Kotlin accepted and did
  /// not skip as equal to its last stored one, or a click that writes a literal, not an expression.
  func setsTargetOutright(
    clicks: [Int: DifferentialFixture.Click], kotlinLastStoredWrite: String?
  ) -> Bool {
    switch op {
    case .setFloat, .setInteger, .setBoolean, .setString, .setColor, .setLong, .setFloatArray:
      kotlinAccepted == true && op.comparableWrittenValue != kotlinLastStoredWrite
    case .clear:
      kotlinAccepted == true && kotlinLastStoredWrite != nil
    case .click(let component):
      switch clicks[component]?.kind {
      case .integer, .float, .text: true
      case .integerExpression, .floatExpression, nil: false
      }
    case .reopen, .frame:
      false
    }
  }

  /// `[variable index, new value]`.
  struct Change: Decodable {
    let variableIndex: Int
    let newValue: String

    init(from decoder: Decoder) throws {
      var row = try decoder.unkeyedContainer()
      variableIndex = try row.decode(Int.self)
      newValue = try row.decode(String.self)
      try row.expectEnd()
    }
  }

  init(from decoder: Decoder) throws {
    var row = try decoder.unkeyedContainer()
    op = try row.decode(DifferentialOp.self)
    kotlinAccepted = try row.decodeNil() ? nil : try row.decode(Bool.self)
    changes = try row.decode([Change].self)
    try row.expectEnd()
  }
}

struct DifferentialSequence: Decodable {
  /// Negative for a directed case, positive for a seeded one.
  let sequenceNumber: Int
  let steps: [DifferentialStep]
}

/// The fixture the Kotlin side writes, decoded and checked.
struct DifferentialFixture: Decodable {
  struct Malformed: Error, CustomStringConvertible {
    let reason: String
    var description: String { "named-value differential fixture: \(reason)" }
  }

  /// `[name, id, wireType]`.
  struct Variable: Decodable {
    let name: String
    let variableID: Int
    let type: DifferentialVariableType

    init(from decoder: Decoder) throws {
      var row = try decoder.unkeyedContainer()
      name = try row.decode(String.self)
      variableID = try row.decode(Int.self)
      type = try DifferentialVariableType(wireType: try row.decode(Int.self))
      try row.expectEnd()
    }
  }

  /// `[component, kind, target variable index]`: what a click on one component writes.
  struct Click: Decodable {
    let component: Int
    let kind: DifferentialClickKind
    let targetVariableIndex: Int

    init(from decoder: Decoder) throws {
      var row = try decoder.unkeyedContainer()
      component = try row.decode(Int.self)
      kind = try row.decode(DifferentialClickKind.self)
      targetVariableIndex = try row.decode(Int.self)
      try row.expectEnd()
    }
  }

  /// The fixture's field names (the Kotlin side's `DifferentialFixtureWriter.FixtureFieldName`).
  private enum CodingKeys: String, CodingKey {
    case format, stringLimitBytes, document, variables, clicks, strings, initialValues, sequences
  }

  /// Just the format, read first, so a fixture of another layout says so.
  private struct FormatProbe: Decodable {
    let format: Int
  }

  /// The layout this suite reads; the Kotlin side's `DifferentialFixtureWriter.FORMAT_VERSION`.
  static let formatVersion = 7
  /// From `Tests/`; the Kotlin test's `FIXTURE_PATH`.
  static let path = "RcComposePlayerSwiftUITests/Fixtures/named-value-differential.json"

  let stringLimitBytes: Int
  let document: Data
  let variables: [Variable]
  let clicks: [Int: Click]
  let strings: [String]
  /// Each variable as the Kotlin player spells it once the document opens.
  let initialValues: [String]
  let sequences: [DifferentialSequence]

  init(from decoder: Decoder) throws {
    let fields = try decoder.container(keyedBy: CodingKeys.self)
    stringLimitBytes = try fields.decode(Int.self, forKey: .stringLimitBytes)
    guard let document = Data(base64Encoded: try fields.decode(String.self, forKey: .document))
    else { throw Malformed(reason: "document is not base64") }

    self.document = document
    variables = try fields.decode([Variable].self, forKey: .variables)
    clicks = try Dictionary(
      fields.decode([Click].self, forKey: .clicks).map { ($0.component, $0) }
    ) { first, _ in throw Malformed(reason: "click \(first.component) is listed twice") }
    strings = try fields.decode([String].self, forKey: .strings)
    initialValues = try fields.decode([String].self, forKey: .initialValues)
    sequences = try fields.decode([DifferentialSequence].self, forKey: .sequences)
  }

  /// Reads the fixture from the checkout, where the Kotlin test writes it.
  static func load() throws -> DifferentialFixture {
    let testsDirectory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent()
    let fixtureJSON = try Data(contentsOf: testsDirectory.appendingPathComponent(path))
    let foundFormat = try JSONDecoder().decode(FormatProbe.self, from: fixtureJSON).format
    guard foundFormat == formatVersion else {
      throw Malformed(reason: "format \(foundFormat) is not \(formatVersion)")
    }

    let fixture = try JSONDecoder().decode(DifferentialFixture.self, from: fixtureJSON)
    try fixture.validate()
    return fixture
  }

  /// The checks decoding cannot make: the shared string limit, every index in range, and every
  /// kind of step and click used, so no case here goes unexercised.
  private func validate() throws {
    guard stringLimitBytes == NativeSwiftDocumentDecoder.maximumStringBytes else {
      throw Malformed(
        reason: "string limit \(stringLimitBytes) is not the native player's "
          + "\(NativeSwiftDocumentDecoder.maximumStringBytes)")
    }
    guard initialValues.count == variables.count else {
      throw Malformed(
        reason: "\(initialValues.count) initial values for \(variables.count) variables")
    }
    if let click = clicks.values.first(where: {
      !variables.indices.contains($0.targetVariableIndex)
    }) {
      throw Malformed(
        reason: "click \(click.component) targets variable \(click.targetVariableIndex)")
    }
    for sequence in sequences {
      try validate(sequence)
    }
    let stepKinds = Set(sequences.flatMap { $0.steps.map(\.op.kind) })
    guard stepKinds == Set(DifferentialStepKind.allCases) else {
      throw Malformed(reason: "steps cover \(stepKinds), not every DifferentialStepKind")
    }
    let clickKinds = Set(
      sequences.flatMap { sequence in
        sequence.steps.compactMap { step -> DifferentialClickKind? in
          guard case .click(let component) = step.op else { return nil }

          return clicks[component]?.kind
        }
      })
    guard clickKinds == Set(DifferentialClickKind.allCases) else {
      throw Malformed(reason: "clicks cover \(clickKinds), not every DifferentialClickKind")
    }
  }

  private func validate(_ sequence: DifferentialSequence) throws {
    for step in sequence.steps {
      if let change = step.changes.first(where: { !variables.indices.contains($0.variableIndex) }) {
        throw Malformed(
          reason: "sequence \(sequence.sequenceNumber) changes variable \(change.variableIndex)")
      }
      switch step.op {
      case .setString(_, let index) where !strings.indices.contains(index):
        throw Malformed(reason: "sequence \(sequence.sequenceNumber) writes string \(index)")
      case .click(let component) where clicks[component] == nil:
        throw Malformed(
          reason: "sequence \(sequence.sequenceNumber) clicks unknown component \(component)")
      default:
        break
      }
    }
  }
}

extension UnkeyedDecodingContainer {
  /// Throws unless every element of a positional row was read.
  fileprivate func expectEnd() throws {
    guard isAtEnd else { throw DifferentialFixture.Malformed(reason: "a row is too long") }
  }
}
