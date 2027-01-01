import RcCreation
import RcCreationAppleUI

/// A value of a theme, named as its property is, so that a walk over the theme can compare names.
enum ThemeField: String, CaseIterable, Sendable {
  case label, accent, dividerColor, dividerThickness
  case secondaryLabel, tertiaryLabel, separator, separatorThickness, fill, tertiaryFill
  case groupedBackground, groupedRowBackground, widgetBackground, toggleOn, toggleOff, thumb
  case stepperFill, stepperDivider, selectedSegment, destructive, onAccent

  /// The values `RemoteBaseTheme` holds; the others are `RemoteAppleTheme`'s own.
  static let baseFields: [ThemeField] = [.label, .accent, .dividerColor, .dividerThickness]

  typealias EnvironmentPath<Value> = WritableKeyPath<RemoteEnvironmentValues, Value> & Sendable

  /// Where a field stands among the expected numbers and in the environment.
  enum Place {
    case color(WritableKeyPath<ExpectedTheme, ExpectedColor>, EnvironmentPath<RemoteColor>)
    case length(WritableKeyPath<ExpectedTheme, Double>, EnvironmentPath<RemoteFloat>)
  }

  var place: Place {
    switch self {
    case .label: .color(\.label, \.baseTheme.label)
    case .accent: .color(\.accent, \.baseTheme.accent)
    case .dividerColor: .color(\.dividerColor, \.baseTheme.dividerColor)
    case .dividerThickness: .length(\.dividerThickness, \.baseTheme.dividerThickness)
    case .secondaryLabel: .color(\.secondaryLabel, \.appleTheme.secondaryLabel)
    case .tertiaryLabel: .color(\.tertiaryLabel, \.appleTheme.tertiaryLabel)
    case .separator: .color(\.separator, \.appleTheme.separator)
    case .separatorThickness: .length(\.separatorThickness, \.appleTheme.separatorThickness)
    case .fill: .color(\.fill, \.appleTheme.fill)
    case .tertiaryFill: .color(\.tertiaryFill, \.appleTheme.tertiaryFill)
    case .groupedBackground: .color(\.groupedBackground, \.appleTheme.groupedBackground)
    case .groupedRowBackground: .color(\.groupedRowBackground, \.appleTheme.groupedRowBackground)
    case .widgetBackground: .color(\.widgetBackground, \.appleTheme.widgetBackground)
    case .toggleOn: .color(\.toggleOn, \.appleTheme.toggleOn)
    case .toggleOff: .color(\.toggleOff, \.appleTheme.toggleOff)
    case .thumb: .color(\.thumb, \.appleTheme.thumb)
    case .stepperFill: .color(\.stepperFill, \.appleTheme.stepperFill)
    case .stepperDivider: .color(\.stepperDivider, \.appleTheme.stepperDivider)
    case .selectedSegment: .color(\.selectedSegment, \.appleTheme.selectedSegment)
    case .destructive: .color(\.destructive, \.appleTheme.destructive)
    case .onAccent: .color(\.onAccent, \.appleTheme.onAccent)
    }
  }

  /// The way to a base value through the Apple theme; an Apple value has one way only.
  var placeThroughAppleTheme: Place {
    switch self {
    case .label: .color(\.label, \.appleTheme.base.label)
    case .accent: .color(\.accent, \.appleTheme.base.accent)
    case .dividerColor: .color(\.dividerColor, \.appleTheme.base.dividerColor)
    case .dividerThickness: .length(\.dividerThickness, \.appleTheme.base.dividerThickness)
    default: place
    }
  }
}

/// A value for whichever kind of field it is given to.
struct ThemeFieldValue: Sendable {
  let color: ExpectedColor
  let length: Double

  /// Colours and widths no theme has, so that each one drawn names where it came from.
  static let nearest = ThemeFieldValue(color: .pair(0x112233, dark: 0x445566), length: 2)
  static let farther = ThemeFieldValue(color: .pair(0x771100, dark: 0x992200), length: 3)
  static let ofAnotherField = ThemeFieldValue(color: .pair(0x006611, dark: 0x008822), length: 4)
}

extension ExpectedTheme {
  mutating func set(_ field: ThemeField, to newValue: ThemeFieldValue) {
    switch field.place {
    case .color(let expected, _): self[keyPath: expected] = newValue.color
    case .length(let expected, _): self[keyPath: expected] = newValue.length
    }
  }
}

extension RemoteView {
  func environment(
    _ place: ThemeField.Place, setTo newValue: ThemeFieldValue
  ) -> AnyRemoteView {
    switch place {
    case .color(_, let path): AnyRemoteView(environment(path, newValue.color.remoteColor))
    case .length(_, let path): AnyRemoteView(environment(path, RemoteFloat(newValue.length)))
    }
  }
}

/// The themes the library has, with the numbers expected of each.
enum SystemTheme: CaseIterable, Sendable {
  case iOS18, iOS27, vibrant

  var theme: RemoteAppleTheme {
    switch self {
    case .iOS18: .iOS18
    case .iOS27: .iOS27
    case .vibrant: .vibrant
    }
  }

  var expected: ExpectedTheme {
    switch self {
    case .iOS18: .iOS18
    case .iOS27: .iOS27
    case .vibrant: .vibrant
    }
  }
}
