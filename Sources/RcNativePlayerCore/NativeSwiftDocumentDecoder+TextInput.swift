import Foundation

extension NativeSwiftDocumentDecoder {
  /// Reads a `TextInputLayout`'s attributes, refusing any input but a plain single-line one: the
  /// only kind the native editors present.
  static func readPlainSingleLineTextInputAttributes(
    _ input: inout WireReader, opcode: Int, offset: Int
  ) throws {
    typealias Attribute = NativeSwiftTextInputAttribute
    let attributeCount = Int(try input.u16("text input attribute count"))
    var attributes: [Attribute: Int] = [:]
    for _ in 0..<attributeCount {
      let key = try input.u8("text input attribute id")
      let attributeValue = try input.int("text input attribute value")
      guard let attribute = Attribute(rawValue: key),
        attributes.updateValue(attributeValue, forKey: attribute) == nil
      else { throw input.malformed("Invalid or duplicate text input attribute \(key)") }
    }
    let keyboard =
      attributes.removeValue(forKey: .keyboardType) ?? Attribute.unspecifiedKeyboard
    let ime = attributes.removeValue(forKey: .imeAction) ?? Attribute.noIMEAction
    let flags = attributes.removeValue(forKey: .inputFlags)
    guard flags == Attribute.singleLine,
      keyboard == Attribute.unspecifiedKeyboard || keyboard == Attribute.textKeyboard,
      ime == Attribute.noIMEAction || ime == Attribute.defaultIMEAction,
      attributes.values.allSatisfy({ $0 == 0 })
    else {
      throw NativeSwiftCoreError.unsupported(
        opcode: opcode, offset: offset,
        reason: "Only plain single-line text input is supported")
    }
  }

  /// Checks that each text input edits a constant DATA_TEXT, which no text operation writes, and
  /// that the editor accepts its initial text.
  static func validateTextInputs(
    _ textInputNodes: [(node: ParsedNode, offset: Int)], texts: [Int: String],
    textOperations: [ParsedTextOperation]
  ) throws {
    guard !textInputNodes.isEmpty else { return }
    let producedTextIDs = Set(textOperations.map(\.outputID))
    for (node, offset) in textInputNodes {
      guard let textID = node.textInputID, let initialText = texts[textID],
        !producedTextIDs.contains(textID)
      else {
        throw NativeSwiftCoreError.malformed(
          offset: offset,
          reason:
            "\(NativeSwiftNodeSnapshot.textInputComponentKind) requires a constant DATA_TEXT")
      }
      if let refusal = NativeSwiftDocumentSession.textInputRefusal(initialText) {
        throw NativeSwiftCoreError.malformed(offset: offset, reason: refusal)
      }
    }
  }

  /// Each text input's DATA_TEXT id, by input component.
  static func textInputTextIDs(of textInputNodes: [(node: ParsedNode, offset: Int)]) -> [Int: Int] {
    Dictionary(
      textInputNodes.compactMap { input in
        input.node.textInputID.map { (input.node.componentID, $0) }
      },
      uniquingKeysWith: { first, _ in first })
  }
}
