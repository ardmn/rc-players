/// The base values that text, dividers and the accent of controls take where a view names none of
/// its own. A design system's theme sets them all; one can be replaced on its own:
///
/// ```swift
/// SettingsScreen().environment(\.baseTheme.accent, .systemIndigo)
/// ```
///
/// There is no memberwise initialiser: start from a system's theme and change it, so a value added
/// later keeps that system's number.
public struct RemoteBaseTheme: Sendable {
  private struct Values: Sendable {
    var label = RemoteColor.label
    var accent: RemoteColor
    var dividerColor = RemoteColor.separator
    var dividerThickness = 0.5
    var own = RemoteEnvironmentValues()
  }

  /// The values, behind one reference: every view copies its environment, and few change a theme.
  private var shared: SharedThemeValues<Values>
  private var values: Values {
    get { shared.values }
    set { shared = SharedThemeValues(newValue) }
  }

  private init(accent: RemoteColor) { shared = SharedThemeValues(Values(accent: accent)) }

  /// Text and icons outside any `foregroundStyle`. A hierarchical style set here is the label it
  /// replaces, dimmed.
  public var label: RemoteColor {
    get { shared.values.label }
    set { values.label = newValue.resolved(against: label) }
  }
  /// The accent of controls outside any `tint`.
  public var accent: RemoteColor {
    get { shared.values.accent }
    set { values.accent = newValue }
  }
  /// A `RemoteDivider` that names no colour.
  public var dividerColor: RemoteColor {
    get { shared.values.dividerColor }
    set { values.dividerColor = newValue }
  }
  /// The width of the line of a `RemoteDivider` that names none, in points.
  public var dividerThickness: Double {
    get { shared.values.dividerThickness }
    set { values.dividerThickness = newValue }
  }

  /// A value of your own, which changes with the theme as the built-in ones do:
  ///
  /// ```swift
  /// struct RatingKey: RemoteEnvironmentKey { static let defaultValue = RatingMetrics() }
  /// extension RemoteBaseTheme {
  ///   var rating: RatingMetrics {
  ///     get { self[RatingKey.self] }
  ///     set { self[RatingKey.self] = newValue }
  ///   }
  /// }
  /// ```
  public subscript<Key: RemoteEnvironmentKey>(key: Key.Type) -> Key.Value {
    get { shared.values.own[key] }
    set { values.own[key] = newValue }
  }

  /// iOS 18 and earlier.
  public static let iOS18 = RemoteBaseTheme(accent: .blue)

  /// iOS 26 and 27.
  public static let iOS27 = RemoteBaseTheme(
    accent: .adaptive(light: .hex(0x0088FF), dark: .hex(0x0091FF)))
}

/// A theme's values behind a reference that is replaced, never written to.
package final class SharedThemeValues<Values: Sendable>: Sendable {
  package let values: Values

  package init(_ values: Values) { self.values = values }
}

extension RemoteEnvironmentValues {
  /// The base values of the nearest theme around this view.
  public var baseTheme: RemoteBaseTheme {
    get { nearestBaseTheme ?? .iOS18 }
    set { nearestBaseTheme = newValue }
  }
}
