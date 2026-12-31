/// The colours, distances and sizes that text, dividers, rows, spacers, paddings, icons and labels
/// take where a view names none of its own, and the accent of controls. Start from a system's theme
/// and change it:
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
  public var dividerThickness: RemoteFloat {
    get { metricsOwner.metrics.dividerThickness }
    set { metrics.dividerThickness = newValue }
  }
  /// Between the views of a row that names no spacing, and the least a spacer takes, in points. The
  /// views of a `RemoteVStack` that names none touch. `encode()` refuses a negative one.
  public var stackSpacing: RemoteFloat {
    get { metricsOwner.metrics.stackSpacing }
    set { metrics.stackSpacing = newValue }
  }
  /// What `padding()` adds without a length, in points.
  public var defaultPadding: RemoteFloat {
    get { metricsOwner.metrics.defaultPadding }
    set { metrics.defaultPadding = newValue }
  }
  /// Between a label's symbol and its title, in points.
  public var labelIconSpacing: RemoteFloat {
    get { metricsOwner.metrics.labelIconSpacing }
    set { metrics.labelIconSpacing = newValue }
  }
  /// The size of a label's symbol over its font's point size.
  public var labelIconScale: Double {
    get { metricsOwner.metrics.labelIconScale }
    set { metrics.labelIconScale = newValue }
  }
  /// The size of an icon that names none, in points. `encode()` refuses a variable: the lines of a
  /// symbol are written at one size.
  public var iconSize: RemoteFloat {
    get { metricsOwner.metrics.iconSize }
    set { metrics.iconSize = newValue }
  }
  /// `nil` for the system's own metrics, so that a theme of other colours is copied without them.
  private var changedMetrics: MetricsOwner?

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
    get { metricsOwner.metrics.ownValues[key] }
    set { metrics.ownValues[key] = newValue }
  }

  /// iOS 18 and earlier.
  public static let iOS18 = RemoteBaseTheme(accent: .blue)

  /// iOS 26 and 27.
  public static let iOS27 = RemoteBaseTheme(
    accent: .adaptive(light: .hex(0x0088FF), dark: .hex(0x0091FF)))
}

extension RemoteBaseTheme {
  /// The values that are no colours.
  package struct Metrics: Sendable {
    var dividerThickness: RemoteFloat = 0.5
    package var stackSpacing: RemoteFloat = 8
    package var defaultPadding: RemoteFloat = 16
    var labelIconSpacing: RemoteFloat = 8
    var labelIconScale = 1.2
    package var iconSize: RemoteFloat = 20
    var ownValues = RemoteEnvironmentValues()
  }

  /// Never changed itself, as copies of a theme share it.
  package final class MetricsOwner: Sendable {
    static let system = MetricsOwner(Metrics())

    package let metrics: Metrics

    fileprivate init(_ metrics: Metrics) { self.metrics = metrics }
  }

  /// A value is read through it: one read of `metrics` would copy them all.
  package var metricsOwner: MetricsOwner { changedMetrics ?? .system }

  private var metrics: Metrics {
    get { metricsOwner.metrics }
    _modify {
      var metrics = self.metrics
      // Lets go of the values, which are copied at a change if they have two owners.
      changedMetrics = nil
      defer { changedMetrics = MetricsOwner(metrics) }
      yield &metrics
    }
  }
}

/// The nearest theme as the environment holds it: every view copies its environment, and few change a
/// theme. A design system's theme has values of its own on the base ones.
package protocol NearestTheme: AnyObject, Sendable {
  var base: RemoteBaseTheme { get }
  // Every text, icon or padding reads one of these; `base` would copy all values for it.
  var label: RemoteColor { get }
  var accent: RemoteColor { get }
  var metricsOwner: RemoteBaseTheme.MetricsOwner { get }

  /// The same theme on other base values.
  func replacingBase(_ base: RemoteBaseTheme) -> any NearestTheme
}

/// Base values outside any design system's theme.
private final class NearestBaseTheme: NearestTheme {
  let base: RemoteBaseTheme

  init(_ base: RemoteBaseTheme) { self.base = base }

  var label: RemoteColor { base.label }
  var accent: RemoteColor { base.accent }
  var metricsOwner: RemoteBaseTheme.MetricsOwner { base.metricsOwner }

  func replacingBase(_ base: RemoteBaseTheme) -> any NearestTheme { NearestBaseTheme(base) }
}

extension RemoteEnvironmentValues {
  /// The base values of the nearest theme around this view.
  public var baseTheme: RemoteBaseTheme {
    get { nearestTheme?.base ?? .iOS18 }
    set { nearestTheme = nearestTheme?.replacingBase(newValue) ?? NearestBaseTheme(newValue) }
  }

  /// The lengths of `baseTheme` without a copy of the theme.
  package var nearestMetricsOwner: RemoteBaseTheme.MetricsOwner {
    nearestTheme?.metricsOwner ?? .system
  }
}
