import Foundation

extension NativeSwiftDocumentDecoder {
  /// Reads a `TextInputLayout`'s attributes, refusing any input but a plain single-line one: the
  /// only kind the native editors present.
  ///
  /// - Returns: Whether its action key is Done: AndroidX `AndroidTextInputSupport.imeOptions`
  ///   gives a single-line input's IME_ACTION_DEFAULT IME_ACTION_DONE, and IME_ACTION_NONE none
  ///   (<https://android.googlesource.com/platform/frameworks/support/+/eea249910d72/compose/remote/remote-player-view/src/main/java/androidx/compose/remote/player/view/platform/AndroidTextInputSupport.java#358>).
  static func readPlainSingleLineTextInputAttributes(
    _ input: inout WireReader, opcode: Int, offset: Int
  ) throws -> Bool {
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
    let checkedAttributes: Set<Attribute> = [.keyboardType, .imeAction, .inputFlags]
    func value(_ attribute: Attribute) -> Int { attributes[attribute] ?? attribute.defaultValue }
    let keyboard = value(.keyboardType)
    let ime = value(.imeAction)
    let othersAreDefault = attributes.allSatisfy { attribute, value in
      checkedAttributes.contains(attribute) || value == attribute.defaultValue
    }
    guard value(.inputFlags) == Attribute.Flag.singleLine, othersAreDefault,
      keyboard == Attribute.Keyboard.unspecified || keyboard == Attribute.Keyboard.text,
      ime == Attribute.IMEAction.none || ime == Attribute.IMEAction.default
    else {
      throw NativeSwiftCoreError.unsupported(
        opcode: opcode, offset: offset,
        reason: "Only plain single-line text input is supported")
    }
    return ime == Attribute.IMEAction.default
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
