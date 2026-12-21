import Foundation
import RcWireOperations

/// Compares a document RcCreation writes with main's for the same views, field by field. Only the
/// expressions that read a host Bool `h` (`h SIGN ABS`) and toggle it (`h SIGN ABS 1 XOR`, main's
/// `1 h SUB`) may differ, and main's reads of `h` that ours makes through the first.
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
  /// Fields that name what an action writes: a write goes to the variable, never to the
  /// expression that reads it, so these are never rewritten through a read's alias.
  private static let writeTargetLabels: Set<String> = ["targetValueId"]
  private static let toggleLabel = "toggle of variable"
  private static let idLabelSuffixes = ["id", "ids"]
  /// Fields that hold an id without it in the name: `TextLayout.color` is the id of a color.
  private static let otherIDLabels: Set<String> = ["color"]
  private static let lowWordMask: Int64 = 0xFFFF_FFFF
  /// The bits of a NaN that hold an id (Utils.asNan).
  private static let nanPayloadMask: UInt32 = 0x7F_FFFF
  private static let nanExponentMask: UInt32 = 0x7F80_0000

  private enum Leaf: Equatable, CustomStringConvertible {
    case integer(Int64)
    case float(UInt32)
    case text(String)
    /// The name of the field the leaves after it belong to.
    case label(String)

    var description: String {
      switch self {
      case .integer(let integer): "\(integer)"
      case .float(let bits): "float(0x\(String(bits, radix: 16)))"
      case .text(let text): text
      case .label(let name): name + ":"
      }
    }
  }

  /// An operation as the labels and values of all its fields, and the id it defines, if any.
  private struct Flat {
    let leaves: [Leaf]
    let definedID: Int64?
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
      let expected = rewritingIDs(mainOperation.leaves, with: idMap)
      if ourOperation.leaves != expected {
        found.append("operation \(index): ours \(ourOperation.leaves) main \(expected)")
      }
    }
    let ourVariables = intVariableIDs(in: ourDocument.operations)
    let mainVariables = Set(intVariableIDs(in: mainDocument.operations).compactMap { idMap[$0] })
    let toggled = ourDocument.operations.compactMap { operation -> Int64? in
      guard case .integerExpression(let expression) = operation else { return nil }
      return toggledVariable(expression, isMain: false)
    }
    for variable in aliases.values + toggled
    where !ourVariables.contains(variable) || !mainVariables.contains(variable) {
      found.append("a Bool read or toggle of \(variable), not an Int variable of both documents")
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
            leaves: [
              .label(toggleLabel), .label("id"), .integer(Int64(expression.id)),
              .label("variableId"), .integer(variable),
            ],
            definedID: Int64(expression.id))
        }
      }
      var leaves: [Leaf] = []
      append(operation, label: nil, to: &leaves)
      leaves = rewritingIDs(leaves, with: aliases, skipping: writeTargetLabels)
      return Flat(leaves: leaves, definedID: definedID(operation))
    }
  }

  /// The id an operation defines: its first field, when that field is labelled as an id.
  private static func definedID(_ operation: WireOperation) -> Int64? {
    guard let payload = Mirror(reflecting: operation).children.first?.value,
      let first = Mirror(reflecting: payload).children.first,
      let label = first.label, idDefiningLabels.contains(label),
      let rawID = first.value as? any BinaryInteger
    else { return nil }
    return Int64(truncatingIfNeeded: rawID) & lowWordMask
  }

  /// Appends the field labels and values of `value`, depth first; labels make two operations
  /// with equal values but other fields or other kinds differ.
  private static func append(_ value: Any, label: String?, to leaves: inout [Leaf]) {
    if let label { leaves.append(.label(label)) }
    switch value {
    case let integer as any BinaryInteger:
      leaves.append(.integer(Int64(truncatingIfNeeded: integer)))
    case let float as Float: leaves.append(.float(float.bitPattern))
    case let double as Double: leaves.append(.integer(Int64(bitPattern: double.bitPattern)))
    case let flag as Bool: leaves.append(.integer(flag ? 1 : 0))
    case let text as String: leaves.append(.text(text))
    case let expression as IntegerExpression: appendWords(of: expression, to: &leaves)
    default:
      let children = Mirror(reflecting: value).children
      if children.isEmpty {
        leaves.append(.text(String(describing: value)))
      } else {
        for child in children { append(child.value, label: child.label, to: &leaves) }
      }
    }
  }

  /// An expression's id and mask, then each word under a label that says whether it is an id: a
  /// word whose mask bit is set and that is not an operator.
  private static func appendWords(of expression: IntegerExpression, to leaves: inout [Leaf]) {
    append(expression.id, label: "id", to: &leaves)
    append(expression.mask, label: "mask", to: &leaves)
    for (index, word) in expression.values.enumerated() {
      let isReference =
        index < Int32.bitWidth && expression.mask >> Int32(index) & 1 == 1
        && word < IntegerExpressionOperator.offset
      append(word, label: isReference ? "referencedID" : "word", to: &leaves)
    }
  }

  /// `leaves` with each integer of a field (but those in `skippedLabels`) named as an id (`id`, `varId`, `srcId1`, `ids`), and each NaN
  /// float, replaced by `ids[its id]`; a literal that equals an id is left alone.
  private static func rewritingIDs(
    _ leaves: [Leaf], with ids: [Int64: Int64], skipping skippedLabels: Set<String> = []
  ) -> [Leaf] {
    var fieldHoldsIDs = false
    return leaves.map { leaf in
      switch leaf {
      case .label(let name):
        let nameWithoutNumber = name.lowercased().trimmingCharacters(in: .decimalDigits)
        fieldHoldsIDs =
          !skippedLabels.contains(name)
          && (otherIDLabels.contains(name)
            || idLabelSuffixes.contains(where: nameWithoutNumber.hasSuffix))
        return leaf
      case .integer(let integer):
        guard fieldHoldsIDs, let rewritten = ids[integer & lowWordMask] else { return leaf }
        return .integer(integer & ~lowWordMask | rewritten)
      case .float(let bits):
        guard let payload = idPayload(bits), let rewritten = ids[Int64(payload)] else {
          return leaf
        }
        return .float(bits & ~nanPayloadMask | UInt32(rewritten))
      case .text: return leaf
      }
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

  /// The id a float word holds when it is a NaN: how a float field refers to a value.
  private static func idPayload(_ bits: UInt32) -> UInt32? {
    guard bits & nanExponentMask == nanExponentMask, bits & nanPayloadMask != 0 else { return nil }
    return bits & nanPayloadMask
  }

  private static func intVariableIDs(in operations: [WireOperation]) -> Set<Int64> {
    var variableIDs: Set<Int64> = []
    for case .namedVariable(let named) in operations where named.varType == NamedVariable.int {
      variableIDs.insert(Int64(named.varId))
    }
    return variableIDs
  }
}
