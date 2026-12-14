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

  /// Every absent attribute's value: unspecified keyboard, no IME action, flag, limit, filter,
  /// hint or content type (`PARAMETERS`, TextInputLayout.java#151 at the revision above).
  static let defaultValue = 0

  /// AndroidX `KEYBOARD_*` (TextInputLayout.java#73 at the revision above).
  enum Keyboard: Int, CaseIterable {
    case unspecified = 0
    case text = 1
    case ascii = 2
    case number = 3
    case phone = 4
    case uri = 5
    case email = 6
    case password = 7
    case numberPassword = 8
    case decimal = 9
  }

  /// AndroidX `IME_ACTION_*` (TextInputLayout.java#85).
  enum IMEAction: Int, CaseIterable {
    case none = 0
    case `default` = 1
    case go = 2
    case search = 3
    case send = 4
    case previous = 5
    case next = 6
    case done = 7
  }

  /// AndroidX `FLAG_*` bits of `inputFlags` (TextInputLayout.java#96).
  enum Flag: Int, CaseIterable {
    case singleLine = 1
    case commitOnDone = 2
    case autoCorrect = 4
    case capitalizeCharacters = 8
    case capitalizeWords = 16
    case capitalizeSentences = 32
  }

  /// AndroidX `FILTER_*` (TextInputLayout.java#117).
  enum Filter: Int, CaseIterable {
    case none = 0
    case digits = 1
    case decimal = 2
    case alphanumeric = 3
    case hexadecimal = 4
  }

  /// AndroidX `CONTENT_TYPE_*` (TextInputLayout.java#125).
  enum ContentType: Int, CaseIterable {
    case none = 0
    case personName = 1
    case personFirstName = 2
    case personLastName = 3
    case emailAddress = 4
    case phoneNumber = 5
    case username = 6
    case password = 7
    case newPassword = 8
    case oneTimeCode = 9
    case postalAddress = 10
    case postalCode = 11
    case creditCardNumber = 12
    case creditCardExpirationDate = 13
    case creditCardSecurityCode = 14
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
      .keyboardType: [Attribute.Keyboard.unspecified.rawValue, Attribute.Keyboard.text.rawValue],
      .imeAction: [Attribute.IMEAction.none.rawValue, Attribute.IMEAction.default.rawValue],
      .inputFlags: [Attribute.Flag.singleLine.rawValue],
    ]
    let isPlainSingleLine = attributes.keys.allSatisfy { attribute in
      presentable[attribute, default: [Attribute.defaultValue]].contains(value(attribute))
    }
    guard isPlainSingleLine, value(.inputFlags) == Attribute.Flag.singleLine.rawValue else {
      throw NativeSwiftCoreError.unsupported(
        opcode: opcode, offset: offset, reason: "Only plain single-line text input is supported")
    }
  }
}
