import RcCreation
@_spi(RemoteComposeController) import RcNativePlayerCore

/// The two appearances a document is drawn in.
enum ThemeAppearance: CaseIterable, Sendable {
  case light, dark

  var playerTheme: Int { self == .light ? NativeSwiftTheme.light : NativeSwiftTheme.dark }
}

/// What a colour is expected to be drawn as in light and in dark, from literal numbers.
struct ExpectedColor: Hashable, Sendable {
  struct Shade: Hashable, Sendable {
    let rgb: UInt32
    let opacity: Double

    /// The word the player draws: AndroidX rounds an opacity to its byte by adding a half.
    var argb: UInt32 { UInt32(Float(opacity) * 255 + 0.5) << 24 | rgb }

    var colorValue: RemoteColorValue { .hex(rgb, opacity: opacity) }
  }

  let light: Shade
  let dark: Shade

  static func pair(
    _ light: UInt32, _ lightOpacity: Double = 1, dark: UInt32, _ darkOpacity: Double = 1
  ) -> ExpectedColor {
    ExpectedColor(
      light: Shade(rgb: light, opacity: lightOpacity),
      dark: Shade(rgb: dark, opacity: darkOpacity))
  }

  static func same(_ rgb: UInt32, _ opacity: Double = 1) -> ExpectedColor {
    pair(rgb, opacity, dark: rgb, opacity)
  }

  static func white(_ opacity: Double = 1) -> ExpectedColor { same(0xFFFFFF, opacity) }

  static let black = same(0x000000)
  static let clear = same(0x000000, 0)

  func dimmed(by level: Double) -> ExpectedColor {
    .pair(light.rgb, light.opacity * level, dark: dark.rgb, dark.opacity * level)
  }

  func argb(in appearance: ThemeAppearance) -> UInt32 {
    appearance == .light ? light.argb : dark.argb
  }

  var remoteColor: RemoteColor { .adaptive(light: light.colorValue, dark: dark.colorValue) }
}

/// Every value of a theme as literal numbers, one property for each ``ThemeField``.
struct ExpectedTheme: Sendable {
  var label: ExpectedColor
  var accent: ExpectedColor
  var dividerColor: ExpectedColor
  var dividerThickness: Double
  var secondaryLabel: ExpectedColor
  var tertiaryLabel: ExpectedColor
  var separator: ExpectedColor
  var separatorThickness: Double
  var fill: ExpectedColor
  var tertiaryFill: ExpectedColor
  var groupedBackground: ExpectedColor
  var groupedRowBackground: ExpectedColor
  var widgetBackground: ExpectedColor
  var toggleOn: ExpectedColor
  var toggleOff: ExpectedColor
  var thumb: ExpectedColor
  var stepperFill: ExpectedColor
  var stepperDivider: ExpectedColor
  var selectedSegment: ExpectedColor
  var destructive: ExpectedColor
  var onAccent: ExpectedColor

  /// The palette of iOS 18: the colours every control was drawn in before there were themes, but for
  /// a switch that is off.
  static let iOS18 = ExpectedTheme(
    label: .pair(0x000000, dark: 0xFFFFFF),
    accent: .pair(0x007AFF, dark: 0x0A84FF),
    dividerColor: .pair(0x3C3C43, 0.29, dark: 0x545458, 0.6),
    dividerThickness: 0.5,
    secondaryLabel: .pair(0x3C3C43, 0.6, dark: 0xEBEBF5, 0.6),
    tertiaryLabel: .pair(0x3C3C43, 0.3, dark: 0xEBEBF5, 0.3),
    separator: .pair(0x3C3C43, 0.29, dark: 0x545458, 0.6),
    separatorThickness: 0.5,
    fill: .pair(0x787880, 0.2, dark: 0x787880, 0.36),
    tertiaryFill: .pair(0x767680, 0.12, dark: 0x767680, 0.24),
    groupedBackground: .pair(0xF2F2F7, dark: 0x000000),
    groupedRowBackground: .pair(0xFFFFFF, dark: 0x1C1C1E),
    widgetBackground: .pair(0xFFFFFF, dark: 0x000000),
    toggleOn: .pair(0x34C759, dark: 0x30D158),
    // What makes the measured E9E9EB and, on black, 262629.
    toggleOff: .pair(0x787880, 0.16, dark: 0x787880, 0.32),
    thumb: .white(),
    stepperFill: .pair(0x767680, 0.12, dark: 0x767680, 0.24),
    stepperDivider: .pair(0x3C3C43, 0.29, dark: 0x545458, 0.6),
    selectedSegment: .pair(0xFFFFFF, dark: 0x636366),
    destructive: .pair(0xFF3B30, dark: 0xFF453A),
    onAccent: .white())

  /// iOS 27.2 on an iPhone 17, measured: the eight values that differ from ``iOS18``.
  static let iOS27: ExpectedTheme = {
    var theme = iOS18
    theme.accent = .pair(0x0088FF, dark: 0x0091FF)
    theme.separator = .pair(0x3C3C43, 0.12, dark: 0x545458, 0.5)
    theme.separatorThickness = 1
    theme.toggleOff = .pair(0x3C3C43, 0.298, dark: 0xEBEBF5, 0.298)
    theme.stepperFill = .pair(0x3A3A46, 0.086, dark: 0xE5E5F2, 0.078)
    // What makes the measured B9B9BC and 535356 on the stepper's own fill.
    theme.stepperDivider = .pair(0x3C3C43, 0.298, dark: 0xEBEBF5, 0.298)
    // What makes the measured 5A5A5F on the control's own fill.
    theme.selectedSegment = .pair(0xFFFFFF, dark: 0xEBEBF5, 0.298)
    theme.destructive = .pair(0xFF383C, dark: 0xFF4245)
    return theme
  }()

  /// An accessory widget on the Lock Screen: white at decreasing opacities on clear.
  static let vibrant = ExpectedTheme(
    label: .white(), accent: .white(), dividerColor: .white(0.3), dividerThickness: 0.5,
    secondaryLabel: .white(0.7), tertiaryLabel: .white(0.45), separator: .white(0.3),
    separatorThickness: 0.5, fill: .white(0.25), tertiaryFill: .white(0.15),
    groupedBackground: .clear, groupedRowBackground: .white(0.15), widgetBackground: .clear,
    toggleOn: .white(), toggleOff: .white(0.25), thumb: .black, stepperFill: .white(0.15),
    stepperDivider: .white(0.3), selectedSegment: .white(0.4), destructive: .white(),
    onAccent: .black)
}
