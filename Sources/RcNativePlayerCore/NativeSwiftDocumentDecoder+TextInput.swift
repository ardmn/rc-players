import Foundation

/// The sparse attributes of AndroidX `TextInputLayout` (opcode 60), its `P_*` ids
/// (<https://android.googlesource.com/platform/frameworks/support/+/eea249910d72/compose/remote/remote-core/src/main/java/androidx/compose/remote/core/operations/layout/managers/TextInputLayout.java#143>).
enum NativeSwiftTextInputAttribute: Int {
  case keyboardType = 1
  case imeAction = 2
  case inputFlags = 3
  case maxLength = 4
  case filter = 5
  case hintID = 6
  case contentType = 7

  /// The value an absent attribute takes: AndroidX `TextInputLayout.PARAMETERS`
  /// (<https://android.googlesource.com/platform/frameworks/support/+/eea249910d72/compose/remote/remote-core/src/main/java/androidx/compose/remote/core/operations/layout/managers/TextInputLayout.java#151>).
  /// Every attribute's is 0: unspecified keyboard, no IME action, no flags, no length limit, no
  /// filter, no hint and no content type.
  static let defaultValue = 0

  /// The `KEYBOARD_*` values a plain text field takes.
  enum Keyboard {
    static let unspecified = 0
    static let text = 1
  }

  /// The `IME_ACTION_*` values a plain text field takes.
  enum IMEAction {
    static let none = 0
    static let `default` = 1
  }

  /// `FLAG_*` bits of `inputFlags`.
  enum Flag {
    static let singleLine = 1
  }
}

extension NativeSwiftDocumentDecoder {
  /// Reads a `TextInputLayout`'s attributes as AndroidX `TextInputLayout.read` does (a repeated
  /// attribute keeps its last value, an unknown one fails the document), then refuses any input
  /// but a plain single-line one: the only kind the native player presents.
  static func readPlainSingleLineTextInputAttributes(
    _ input: inout WireReader, opcode: Int, offset: Int
  ) throws {
    typealias Attribute = NativeSwiftTextInputAttribute
    let attributeCount = Int(try input.u16("text input attribute count"))
    var attributes: [Attribute: Int] = [:]
    for _ in 0..<attributeCount {
      let key = try input.u8("text input attribute id")
      guard let attribute = Attribute(rawValue: key) else {
        throw input.malformed("Unknown text input attribute \(key)")
      }
      attributes[attribute] = try input.int("text input attribute value")
    }
    func value(_ attribute: Attribute) -> Int { attributes[attribute] ?? Attribute.defaultValue }

    let presentable: [Attribute: Set<Int>] = [
      .keyboardType: [Attribute.Keyboard.unspecified, Attribute.Keyboard.text],
      .imeAction: [Attribute.IMEAction.none, Attribute.IMEAction.default],
      .inputFlags: [Attribute.Flag.singleLine],
    ]
    let isPlainSingleLine = attributes.keys.allSatisfy { attribute in
      presentable[attribute, default: [Attribute.defaultValue]].contains(value(attribute))
    }
    guard isPlainSingleLine, value(.inputFlags) == Attribute.Flag.singleLine else {
      throw NativeSwiftCoreError.unsupported(
        opcode: opcode, offset: offset, reason: "Only plain single-line text input is supported")
    }
  }
}
