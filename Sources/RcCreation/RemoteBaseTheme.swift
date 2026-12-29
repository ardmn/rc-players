/// The base values that text, dividers and the accent of controls take where a view names none of
/// its own. Start from a system's theme and change it:
///
/// ```swift
/// SettingsScreen().environment(\.baseTheme.accent, .systemIndigo)
/// ```
public struct RemoteBaseTheme: Sendable {
  /// Text and icons outside any `foregroundStyle`. A hierarchical style set here is the label it
  /// replaces, dimmed.
  public var label: RemoteColor {
    didSet { label = label.resolved(against: oldValue) }
  }
  /// The accent of controls outside any `tint`.
  public var accent: RemoteColor
  /// A `RemoteDivider` that names no colour.
  public var dividerColor: RemoteColor
  /// The width of the line of a `RemoteDivider` that names none, and of a stepper's, in points.
  public var dividerThickness = 0.5
  private var ownValues = RemoteEnvironmentValues()

  package init(
    label: RemoteColor = .label, accent: RemoteColor, dividerColor: RemoteColor = .separator
  ) {
    self.label = label.resolved(against: .label)
    self.accent = accent
    self.dividerColor = dividerColor
  }

  /// A value of your own, which changes with the theme as the built-in ones do:
  ///
  /// ```swift
  /// extension RemoteBaseTheme {
  ///   var rating: RatingMetrics {
  ///     get { self[RatingKey.self] }
  ///     set { self[RatingKey.self] = newValue }
  ///   }
  /// }
  /// ```
  public subscript<Key: RemoteEnvironmentKey>(key: Key.Type) -> Key.Value {
    get { ownValues[key] }
    set { ownValues[key] = newValue }
  }

  /// iOS 18 and earlier.
  public static let iOS18 = RemoteBaseTheme(accent: .blue)

  /// iOS 26 and 27.
  public static let iOS27 = RemoteBaseTheme(
    accent: .adaptive(light: .hex(0x0088FF), dark: .hex(0x0091FF)))
}

/// The base values as the environment holds them: every view copies its environment, and few change
/// a theme.
package final class BaseThemeReference: Sendable {
  let theme: RemoteBaseTheme

  init(_ theme: RemoteBaseTheme) { self.theme = theme }
}

/// A design system's theme as the environment holds it, on the environment's base values.
package protocol ThemeOnBase: AnyObject, Sendable {
  /// The same theme on other base values.
  func replacingBase(_ base: RemoteBaseTheme) -> any ThemeOnBase
}

extension RemoteEnvironmentValues {
  /// The base values of the nearest theme around this view.
  public var baseTheme: RemoteBaseTheme {
    get { nearestBaseTheme?.theme ?? .iOS18 }
    set {
      nearestBaseTheme = BaseThemeReference(newValue)
      nearestTheme = nearestTheme?.replacingBase(newValue)
    }
  }

  /// Sets a design system's theme and the base values it stands on.
  package mutating func setTheme(_ theme: any ThemeOnBase, base: RemoteBaseTheme) {
    nearestBaseTheme = BaseThemeReference(base)
    nearestTheme = theme
  }
}
