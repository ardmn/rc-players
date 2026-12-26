import RcCreation

/// Apple's system colours (`UIColor`'s semantic and system colours), each a light/dark pair the
/// player picks between by appearance. Values are the iOS defaults Apple documents in the Human
/// Interface Guidelines' Color page.
extension RemoteColor {
  // MARK: Labels

  /// Primary text: `UIColor.label`.
  public static let label = adaptive(light: .black, dark: .white)
  /// Secondary text: `UIColor.secondaryLabel`.
  public static let secondaryLabel = adaptive(
    light: .hex(0x3C3C43, opacity: 0.6), dark: .hex(0xEBEBF5, opacity: 0.6))
  /// Tertiary text: `UIColor.tertiaryLabel`.
  public static let tertiaryLabel = adaptive(
    light: .hex(0x3C3C43, opacity: 0.3), dark: .hex(0xEBEBF5, opacity: 0.3))
  /// Disabled and placeholder text: `UIColor.quaternaryLabel`.
  public static let quaternaryLabel = adaptive(
    light: .hex(0x3C3C43, opacity: 0.18), dark: .hex(0xEBEBF5, opacity: 0.16))

  // MARK: Separators and fills

  /// Hairlines between content: `UIColor.separator`.
  public static let separator = adaptive(
    light: .hex(0x3C3C43, opacity: 0.29), dark: .hex(0x545458, opacity: 0.6))
  /// Thin and small shapes, such as a switch's track: `UIColor.systemFill`.
  public static let systemFill = adaptive(
    light: .hex(0x787880, opacity: 0.2), dark: .hex(0x787880, opacity: 0.36))
  /// Medium shapes: `UIColor.secondarySystemFill`.
  public static let secondarySystemFill = adaptive(
    light: .hex(0x787880, opacity: 0.16), dark: .hex(0x787880, opacity: 0.32))
  /// Large shapes, such as a text field or a segmented control: `UIColor.tertiarySystemFill`.
  public static let tertiarySystemFill = adaptive(
    light: .hex(0x767680, opacity: 0.12), dark: .hex(0x767680, opacity: 0.24))

  // MARK: Backgrounds

  public static let systemBackground = adaptive(light: .white, dark: .black)
  public static let secondarySystemBackground = adaptive(
    light: .hex(0xF2F2F7), dark: .hex(0x1C1C1E))
  public static let tertiarySystemBackground = adaptive(light: .white, dark: .hex(0x2C2C2E))
  /// Behind grouped content, such as a settings list: `UIColor.systemGroupedBackground`.
  public static let systemGroupedBackground = adaptive(light: .hex(0xF2F2F7), dark: .black)
  /// A grouped section's rows.
  public static let secondarySystemGroupedBackground = adaptive(
    light: .white, dark: .hex(0x1C1C1E))

  // MARK: System colours

  public static let systemBlue = blue
  public static let systemGreen = green
  public static let systemRed = red
  public static let systemOrange = orange
  public static let systemYellow = yellow
  public static let systemPink = adaptive(light: .hex(0xFF2D55), dark: .hex(0xFF375F))
  public static let systemPurple = purple
  public static let systemIndigo = adaptive(light: .hex(0x6155F5), dark: .hex(0x6D7CFF))
  public static let systemTeal = adaptive(light: .hex(0x00C3D0), dark: .hex(0x00D2E0))
  public static let systemMint = adaptive(light: .hex(0x00C8B3), dark: .hex(0x00DAC3))
  public static let systemCyan = adaptive(light: .hex(0x00C0E8), dark: .hex(0x3CD3FE))
  public static let systemBrown = adaptive(light: .hex(0xAC7F5E), dark: .hex(0xB78A66))
  public static let systemGray = gray
  public static let systemGray5 = adaptive(light: .hex(0xE5E5EA), dark: .hex(0x2C2C2E))
}
