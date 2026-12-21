import Foundation
import RcWireOperations

/// Compares a document RcCreation writes with the document main wrote for the same views. They
/// must be equal operation by operation, field by field, except for the integer expressions that
/// read a host Bool and toggle it: ours are `h SIGN ABS` and `h SIGN ABS 1 XOR`, main's toggle is
/// `1 h SUB`, and main reads the variable `h` where ours reads the Bool's expression.
public enum MainDocumentComparison {
  /// Mask of an expression whose words 0 (the variable) and 1, 2 (the operators) are references.
  private static let boolReadMask: Int32 = 0b111
  /// The same for `h SIGN ABS 1 XOR`: the literal 1 at word 3 is not a reference.
  private static let toggleMask: Int32 = 0b10111
  /// The same for main's `1 h SUB`: words 1 and 2 are references.
  private static let mainToggleMask: Int32 = 0b110
  private static let literalOne: Int32 = 1

  /// The label of an operation's first field when that field defines the operation's id.
  private static let idDefiningLabels: Set<String> = ["id", "varId", "textId"]
  private static let toggleLabel = "toggle of variable"
  private static let lowWordMask: Int64 = 0xFFFF_FFFF
  /// The bits of a NaN that hold an id (Utils.asNan).
  private static let nanPayloadMask: UInt32 = 0x7F_FFFF
  private static let nanExponentMask: UInt32 = 0x7F80_0000

  private enum Leaf: Equatable, CustomStringConvertible {
    case integer(Int64)
    case float(UInt32)
    case text(String)

    var description: String {
      switch self {
      case .integer(let value): "\(value)"
      case .float(let bits): "float(0x\(String(bits, radix: 16)))"
      case .text(let text): text
      }
    }
  }

  /// An operation as the labels and values of all its fields, and the id it defines, if any.
  private struct Flat {
    var leaves: [Leaf]
    var definedID: Int64?
  }

  /// The differences between the documents, empty when they are equal but for the allowed
  /// expressions. Ids are matched by their defining operation, in document order.
  public static func differences(ours: [UInt8], mainBase64: String) throws -> [String] {
    guard let main = Data(base64Encoded: mainBase64, options: .ignoreUnknownCharacters) else {
      return ["main's document is not base64"]
    }
    let ourDocument = try WireDocument.load(from: ours)
    let mainDocument = try WireDocument.load(from: [UInt8](main))
    var found: [String] = []
    if documentFields(ourDocument) != documentFields(mainDocument) {
      found.append(
        "document fields: ours \(documentFields(ourDocument)) main \(documentFields(mainDocument))")
    }
    let aliases = boolReadAliases(in: ourDocument.operations)
    let ourOperations = flatten(ourDocument.operations, aliases: aliases, isMain: false)
    let mainOperations = flatten(mainDocument.operations, aliases: [:], isMain: true)
    guard ourOperations.count == mainOperations.count else {
      return found + ["\(ourOperations.count) operations, main has \(mainOperations.count)"]
    }
    let idMap = matchedIDs(main: mainOperations, ours: ourOperations)
    for (index, (ourOperation, mainOperation)) in zip(ourOperations, mainOperations).enumerated() {
      let expected = mainOperation.leaves.map { mapped($0, with: idMap) }
      if ourOperation.leaves != expected {
        found.append("operation \(index): ours \(ourOperation.leaves) main \(expected)")
      }
    }
    let ourVariables = intVariableIDs(in: ourDocument.operations)
    let mainVariables = Set(intVariableIDs(in: mainDocument.operations).compactMap { idMap[$0] })
    for variable in aliases.values
    where !ourVariables.contains(variable) || !mainVariables.contains(variable) {
      found.append("a Bool read of \(variable), which is not an Int variable of both documents")
    }
    return found
  }

  public static func equalExceptBoolReadAndToggleExpressions(
    _ ours: [UInt8], mainBase64: String
  ) throws -> Bool {
    try differences(ours: ours, mainBase64: mainBase64).isEmpty
  }

  private static func documentFields(_ document: WireDocument) -> [Leaf] {
    var leaves: [Leaf] = []
    for child in Mirror(reflecting: document).children where child.label != "operations" {
      append(child.value, label: child.label, to: &leaves)
    }
    return leaves
  }

  /// The id of each `h SIGN ABS` expression ours inserted, with the variable `h` it reads.
  private static func boolReadAliases(in operations: [WireOperation]) -> [Int64: Int64] {
    var aliases: [Int64: Int64] = [:]
    for case .integerExpression(let expression) in operations {
      if let variable = boolReadVariable(expression) { aliases[Int64(expression.id)] = variable }
    }
    return aliases
  }

  private static func boolReadVariable(_ expression: IntegerExpression) -> Int64? {
    let operators = [IntegerExpressionOperator.iSign, IntegerExpressionOperator.iAbs]
    guard expression.mask == boolReadMask, expression.values.dropFirst() == operators[...] else {
      return nil
    }
    return Int64(expression.values[0])
  }

  /// The variable a toggle expression flips: ours `h SIGN ABS 1 XOR`, or main's `1 h SUB`.
  private static func toggledVariable(_ expression: IntegerExpression, isMain: Bool) -> Int64? {
    let values = expression.values
    if isMain {
      guard expression.mask == mainToggleMask, values.count == 3, values[0] == literalOne,
        values[2] == IntegerExpressionOperator.iSub
      else { return nil }
      return Int64(values[1])
    }
    let tail = [
      IntegerExpressionOperator.iSign, IntegerExpressionOperator.iAbs, literalOne,
      IntegerExpressionOperator.iXor,
    ]
    guard expression.mask == toggleMask, values.count == tail.count + 1,
      values.dropFirst() == tail[...]
    else { return nil }
    return Int64(values[0])
  }

  private static func flatten(
    _ operations: [WireOperation], aliases: [Int64: Int64], isMain: Bool
  ) -> [Flat] {
    operations.compactMap { operation in
      if case .integerExpression(let expression) = operation {
        if !isMain, boolReadVariable(expression) != nil { return nil }
        if let variable = toggledVariable(expression, isMain: isMain) {
          return Flat(
            leaves: [.text(toggleLabel), .integer(Int64(expression.id)), .integer(variable)],
            definedID: Int64(expression.id))
        }
      }
      var leaves: [Leaf] = []
      append(operation, label: nil, to: &leaves)
      leaves = leaves.map { replacingAliases($0, aliases) }
      return Flat(leaves: leaves, definedID: definedID(operation))
    }
  }

  /// The id an operation defines: its first field, when that field is labelled as an id.
  private static func definedID(_ operation: WireOperation) -> Int64? {
    guard let payload = Mirror(reflecting: operation).children.first?.value,
      let first = Mirror(reflecting: payload).children.first,
      let label = first.label, idDefiningLabels.contains(label),
      let value = first.value as? any BinaryInteger
    else { return nil }
    return Int64(truncatingIfNeeded: value) & lowWordMask
  }

  /// Appends the field labels and values of `value`, depth first; labels make two operations
  /// with equal values but other fields or other kinds differ.
  private static func append(_ value: Any, label: String?, to leaves: inout [Leaf]) {
    if let label { leaves.append(.text(label)) }
    switch value {
    case let integer as any BinaryInteger:
      leaves.append(.integer(Int64(truncatingIfNeeded: integer)))
    case let float as Float: leaves.append(.float(float.bitPattern))
    case let double as Double: leaves.append(.integer(Int64(bitPattern: double.bitPattern)))
    case let flag as Bool: leaves.append(.integer(flag ? 1 : 0))
    case let text as String: leaves.append(.text(text))
    default:
      let children = Mirror(reflecting: value).children
      if children.isEmpty {
        leaves.append(.text(String(describing: value)))
      } else {
        for child in children { append(child.value, label: child.label, to: &leaves) }
      }
    }
  }

  private static func replacingAliases(_ leaf: Leaf, _ aliases: [Int64: Int64]) -> Leaf {
    switch leaf {
    case .integer(let value):
      guard let variable = aliases[value & lowWordMask] else { return leaf }
      return .integer(value & ~lowWordMask | variable)
    case .float(let bits):
      guard let payload = idPayload(bits), let variable = aliases[Int64(payload)] else {
        return leaf
      }
      return .float(bits & ~nanPayloadMask | UInt32(variable))
    case .text: return leaf
    }
  }

  /// Main's id to ours, by the order the documents define ids in.
  private static func matchedIDs(main: [Flat], ours: [Flat]) -> [Int64: Int64] {
    var map: [Int64: Int64] = [:]
    for (mainOperation, ourOperation) in zip(main, ours) {
      if let mainID = mainOperation.definedID, let ourID = ourOperation.definedID,
        map[mainID] == nil
      {
        map[mainID] = ourID
      }
    }
    return map
  }

  private static func mapped(_ leaf: Leaf, with idMap: [Int64: Int64]) -> Leaf {
    switch leaf {
    case .integer(let value):
      guard let id = idMap[value & lowWordMask] else { return leaf }
      return .integer(value & ~lowWordMask | id)
    case .float(let bits):
      guard let payload = idPayload(bits), let id = idMap[Int64(payload)] else { return leaf }
      return .float(bits & ~nanPayloadMask | UInt32(id))
    case .text: return leaf
    }
  }

  /// The id a float word holds when it is a NaN: how a float field refers to a value.
  private static func idPayload(_ bits: UInt32) -> UInt32? {
    guard bits & nanExponentMask == nanExponentMask, bits & nanPayloadMask != 0 else { return nil }
    return bits & nanPayloadMask
  }

  private static func intVariableIDs(in operations: [WireOperation]) -> Set<Int64> {
    var ids: Set<Int64> = []
    for case .namedVariable(let named) in operations where named.varType == NamedVariable.int {
      ids.insert(Int64(named.varId))
    }
    return ids
  }
}
