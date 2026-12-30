/// The base values that text, dividers and the accent of controls take where a view names none of
/// its own. Start from a system's theme and change it:
///
/// ```swift
/// SettingsScreen().environment(\.baseTheme.accent, .hex(0x5856D6))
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
  public var dividerThickness: RemoteFloat = 0.5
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

/// The nearest theme as the environment holds it: every view copies its environment, and few change a
/// theme. A design system's theme has values of its own on the base ones.
package protocol NearestTheme: AnyObject, Sendable {
  var base: RemoteBaseTheme { get }
  // Every text reads one of these; `base` would copy all values for it.
  var label: RemoteColor { get }
  var accent: RemoteColor { get }

  /// The same theme on other base values.
  func replacingBase(_ base: RemoteBaseTheme) -> any NearestTheme
}

/// Base values outside any design system's theme.
private final class NearestBaseTheme: NearestTheme {
  let base: RemoteBaseTheme

  init(_ base: RemoteBaseTheme) { self.base = base }

  var label: RemoteColor { base.label }
  var accent: RemoteColor { base.accent }

  func replacingBase(_ base: RemoteBaseTheme) -> any NearestTheme { NearestBaseTheme(base) }
}

extension RemoteEnvironmentValues {
  /// The base values of the nearest theme around this view.
  public var baseTheme: RemoteBaseTheme {
    get { nearestTheme?.base ?? .iOS18 }
    set { nearestTheme = nearestTheme?.replacingBase(newValue) ?? NearestBaseTheme(newValue) }
  }
}
