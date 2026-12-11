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
}
