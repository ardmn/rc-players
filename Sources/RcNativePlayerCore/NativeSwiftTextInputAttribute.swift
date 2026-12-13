/// Sparse wire attributes of AndroidX `TextInputLayout` (60) and every value AndroidX defines for
/// them, from its `P_*`, `KEYBOARD_*`, `IME_ACTION_*`, `FLAG_*`, `FILTER_*` and `CONTENT_TYPE_*`
/// constants (<https://android.googlesource.com/platform/frameworks/support/+/eea249910d72/compose/remote/remote-core/src/main/java/androidx/compose/remote/core/operations/layout/managers/TextInputLayout.java#73>).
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
  var defaultValue: Int {
    switch self {
    case .keyboardType: Keyboard.unspecified
    case .imeAction: IMEAction.none
    case .inputFlags: Flag.none
    case .maxLength: Self.unlimitedLength
    case .filter: Filter.none
    case .hintID: Self.noHint
    case .contentType: ContentType.none
    }
  }

  /// A `maxLength` that sets no limit.
  static let unlimitedLength = 0
  /// A `hintID` that names no hint text.
  static let noHint = 0

  /// `KEYBOARD_*`, the same values as Compose `KeyboardType`.
  enum Keyboard {
    static let unspecified = 0
    static let text = 1
    static let ascii = 2
    static let number = 3
    static let phone = 4
    static let uri = 5
    static let email = 6
    static let password = 7
    static let numberPassword = 8
    static let decimal = 9
  }

  /// `IME_ACTION_*`, the same values as Compose `ImeAction`.
  enum IMEAction {
    static let none = 0
    static let `default` = 1
    static let go = 2
    static let search = 3
    static let send = 4
    static let previous = 5
    static let next = 6
    static let done = 7
  }

  /// `FLAG_*` bits of `inputFlags`.
  enum Flag {
    /// No flag set.
    static let none = 0
    static let singleLine = 1
    static let commitOnDone = 1 << 1
    static let autoCorrect = 1 << 2
    static let capitalizeCharacters = 1 << 3
    static let capitalizeWords = 1 << 4
    static let capitalizeSentences = 1 << 5
  }

  /// `FILTER_*`, what the editor lets a keystroke add.
  enum Filter {
    static let none = 0
    static let digits = 1
    static let decimal = 2
    static let alphanumeric = 3
    static let hexadecimal = 4
  }

  /// `CONTENT_TYPE_*`, what the string holds, for autofill and suggestions.
  enum ContentType {
    static let none = 0
    static let personName = 1
    static let personFirstName = 2
    static let personLastName = 3
    static let emailAddress = 4
    static let phoneNumber = 5
    static let username = 6
    static let password = 7
    static let newPassword = 8
    static let oneTimeCode = 9
    static let postalAddress = 10
    static let postalCode = 11
    static let creditCardNumber = 12
    static let creditCardExpirationDate = 13
    static let creditCardSecurityCode = 14
  }
}
