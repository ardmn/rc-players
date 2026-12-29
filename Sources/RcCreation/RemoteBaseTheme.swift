/// The colours, distances and sizes that text, dividers, rows, spacers, paddings, icons and labels
/// take where a view names none of its own, and the accent of controls. Start from a system's theme
/// and change it:
///
/// ```swift
/// SettingsScreen().environment(\.baseTheme.accent, .systemIndigo)
/// ```
public struct RemoteBaseTheme: Sendable {
  /// Apart from the colours, so that a theme with a changed colour does not copy them.
  private struct Lengths: Sendable {
    var stackSpacing = 8.0
    var defaultPadding = 16.0
    var labelIconSpacing = 8.0
    var labelIconScale = 1.2
    var iconSize = 20.0
  }

  private struct Values: Sendable {
    var label: RemoteColor
    var accent: RemoteColor
    var dividerColor: RemoteColor
    var dividerThickness = 0.5
    var lengths = SharedThemeValues(Lengths())
    var own = RemoteKeyedValues()
  }

  /// The values, behind one reference: every view copies its environment, and few change a theme.
  private var shared: SharedThemeValues<Values>

  package init(
    label: RemoteColor = .label, accent: RemoteColor, dividerColor: RemoteColor = .separator
  ) {
    shared = SharedThemeValues(
      Values(
        label: label.resolved(against: .label), accent: accent, dividerColor: dividerColor))
  }

  /// Text and icons outside any `foregroundStyle`. A hierarchical style set here is the label it
  /// replaces, dimmed.
  public var label: RemoteColor {
    get { shared.values.label }
    set { shared.values.label = newValue.resolved(against: label) }
  }
  /// The accent of controls outside any `tint`.
  public var accent: RemoteColor {
    get { shared.values.accent }
    set { shared.values.accent = newValue }
  }
  /// A `RemoteDivider` that names no colour.
  public var dividerColor: RemoteColor {
    get { shared.values.dividerColor }
    set { shared.values.dividerColor = newValue }
  }
  /// The width of the line of a `RemoteDivider` that names none, and of a stepper's, in points.
  public var dividerThickness: Double {
    get { shared.values.dividerThickness }
    set { shared.values.dividerThickness = newValue }
  }
  /// Between the views of a row that names no spacing, and the least a spacer takes, in points. The
  /// views of a `RemoteVStack` that names none touch. `encode()` refuses a negative one.
  public var stackSpacing: Double {
    get { shared.values.lengths.values.stackSpacing }
    set { shared.values.lengths.values.stackSpacing = newValue }
  }
  /// What `padding()` adds without a length, in points.
  public var defaultPadding: Double {
    get { shared.values.lengths.values.defaultPadding }
    set { shared.values.lengths.values.defaultPadding = newValue }
  }
  /// Between a label's symbol and its title, in points.
  public var labelIconSpacing: Double {
    get { shared.values.lengths.values.labelIconSpacing }
    set { shared.values.lengths.values.labelIconSpacing = newValue }
  }
  /// The size of a label's symbol over its font's point size.
  public var labelIconScale: Double {
    get { shared.values.lengths.values.labelIconScale }
    set { shared.values.lengths.values.labelIconScale = newValue }
  }
  /// The size of an icon that names none, in points.
  public var iconSize: Double {
    get { shared.values.lengths.values.iconSize }
    set { shared.values.lengths.values.iconSize = newValue }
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
    get { shared.values.own[key] ?? Key.defaultValue }
    set { shared.values.own.set(newValue, for: key) }
  }

  /// iOS 18 and earlier.
  public static let iOS18 = RemoteBaseTheme(accent: .blue)

  /// iOS 26 and 27.
  public static let iOS27 = RemoteBaseTheme(
    accent: .adaptive(light: .hex(0x0088FF), dark: .hex(0x0091FF)))
}

/// A theme's values behind one reference, which copies of the theme share until one is changed.
@usableFromInline
package struct SharedThemeValues<Values: Sendable>: Sendable {
  /// Written only while a single theme refers to it, so nothing else can be reading it: a check at
  /// each access would only cost.
  @usableFromInline
  final class Storage: @unchecked Sendable {
    @exclusivity(unchecked) @usableFromInline var values: Values

    @inlinable
    init(_ values: Values) { self.values = values }
  }

  @usableFromInline var storage: Storage

  @inlinable
  package init(_ values: Values) { storage = Storage(values) }

  @inlinable package var values: Values {
    get { storage.values }
    _modify {
      if !isKnownUniquelyReferenced(&storage) { storage = Storage(storage.values) }
      yield &storage.values
    }
  }
}

extension RemoteEnvironmentValues {
  /// The base values of the nearest theme around this view.
  public var baseTheme: RemoteBaseTheme {
    get { nearestBaseTheme ?? .iOS18 }
    set { nearestBaseTheme = newValue }
  }
}
