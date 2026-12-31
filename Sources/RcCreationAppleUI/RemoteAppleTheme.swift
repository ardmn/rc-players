import RcCreation
import RcCreationFoundation

/// The colours Apple's controls draw with on one version of iOS, as `RemoteMaterialTheme` carries
/// Material's. Choose a version's theme, or change some of its values:
///
/// ```swift
/// SettingsScreen().appleTheme(.iOS27)
/// SettingsScreen().environment(\.appleTheme.toggleOn, .systemBlue)
/// ```
///
/// The nearest theme counts, and a `tint`, `foregroundStyle` or colour of the view is stronger than
/// any theme. The titles of controls, a switch's track and a destructive button do not take those
/// yet: they draw the theme's colours.
public struct RemoteAppleTheme: Sendable {
  /// The values that text and dividers take as well: the environment's `baseTheme`.
  public var base: RemoteBaseTheme
  public var secondaryLabel = RemoteColor.secondaryLabel
  public var tertiaryLabel = RemoteColor.tertiaryLabel
  /// The lines between a list's rows.
  public var separator = RemoteColor.separator
  /// The width of ``separator``'s lines, in points.
  public var separatorThickness: RemoteFloat = 0.5
  /// The track of a progress view and a gauge, and of a disabled switch that is off.
  public var fill = RemoteColor.systemFill
  /// A segmented control's background, a disabled button's and the track of a disabled switch that
  /// is on.
  public var tertiaryFill = RemoteColor.tertiarySystemFill
  /// Behind a list's sections.
  public var groupedBackground = RemoteColor.systemGroupedBackground
  /// A list section's rows.
  public var groupedRowBackground = RemoteColor.secondarySystemGroupedBackground
  /// A widget's container background.
  public var widgetBackground = RemoteColor.systemBackground
  /// A switch's on track: green, as iOS draws it, unless changed.
  public var toggleOn = RemoteColor.systemGreen
  /// A switch's off track.
  public var toggleOff = RemoteColor.systemFill
  /// A switch's knob.
  public var thumb = RemoteColor.white
  /// Behind a stepper's two buttons.
  public var stepperFill = RemoteColor.tertiarySystemFill
  /// The line between a stepper's two buttons.
  public var stepperDivider = RemoteColor.separator
  /// The selected segment of a segmented control.
  public var selectedSegment = RemoteColor.adaptive(light: .white, dark: .hex(0x636366))
  /// Destructive buttons and badges.
  public var destructive = RemoteColor.systemRed
  /// Text on an accent-coloured background.
  public var onAccent = RemoteColor.white

  /// `base.label`: the text of controls, and of every view outside any `foregroundStyle`.
  public var label: RemoteColor {
    get { base.label }
    set { base.label = newValue }
  }

  /// The colours of iOS 18 and earlier: the theme of a view outside any `appleTheme`.
  public static let iOS18 = RemoteAppleTheme(base: .iOS18)

  /// The colours of iOS 26 and 27, and the thicker lines of their lists. The sizes and shapes of
  /// controls are those of ``iOS18``.
  public static let iOS27 = RemoteAppleTheme(
    base: .iOS27,
    separator: .adaptive(
      light: .hex(0x3C3C43, opacity: 0.12), dark: .hex(0x545458, opacity: 0.5)),
    separatorThickness: 1,
    toggleOff: .adaptive(
      light: .hex(0x3C3C43, opacity: 0.298), dark: .hex(0xEBEBF5, opacity: 0.298)),
    stepperFill: .adaptive(
      light: .hex(0x3A3A46, opacity: 0.086), dark: .hex(0xE5E5F2, opacity: 0.078)),
    // The line and the selected segment are drawn over their control's fill.
    stepperDivider: .adaptive(
      light: .hex(0x3C3C43, opacity: 0.298), dark: .hex(0xEBEBF5, opacity: 0.298)),
    selectedSegment: .adaptive(light: .white, dark: .hex(0xEBEBF5, opacity: 0.298)),
    destructive: .adaptive(light: .hex(0xFF383C), dark: .hex(0xFF4245)))

  /// White on a clear background at decreasing opacities: how WidgetKit draws an accessory widget
  /// (its vibrant rendering mode) on the Lock Screen and in complications.
  public static let vibrant: RemoteAppleTheme = {
    func white(_ opacity: Double) -> RemoteColor { .fixed(.white.opacity(opacity)) }
    return RemoteAppleTheme(
      base: RemoteBaseTheme(label: .white, accent: .white, dividerColor: white(0.3)),
      secondaryLabel: white(0.7), tertiaryLabel: white(0.45), separator: white(0.3),
      fill: white(0.25), tertiaryFill: white(0.15), groupedBackground: .clear,
      groupedRowBackground: white(0.15), widgetBackground: .clear,
      toggleOn: .white, toggleOff: white(0.25), thumb: .black, stepperFill: white(0.15),
      stepperDivider: white(0.3), selectedSegment: white(0.4), destructive: .white,
      onAccent: .black)
  }()
}

private final class NearestAppleTheme: NearestTheme {
  static let iOS18 = NearestAppleTheme(.iOS18)

  /// Changed only by the one who made the object, before the environment holds it.
  nonisolated(unsafe) fileprivate(set) var theme: RemoteAppleTheme

  init(_ theme: RemoteAppleTheme) { self.theme = theme }

  /// The Apple theme of a view under `nearest`. Not inlined, or every change of a theme reserves
  /// room for one more.
  @inline(never)
  init(under nearest: (any NearestTheme)?) { theme = Self.appleTheme(of: nearest) }

  /// The nearest theme if it is Apple's, else the theme of iOS 18 on the nearest base values.
  static func appleTheme(of nearest: (any NearestTheme)?) -> RemoteAppleTheme {
    guard let nearest else { return .iOS18 }
    if let nearest = nearest as? NearestAppleTheme { return nearest.theme }
    var theme = RemoteAppleTheme.iOS18
    theme.base = nearest.base
    return theme
  }

  var base: RemoteBaseTheme { theme.base }
  var label: RemoteColor { theme.base.label }
  var accent: RemoteColor { theme.base.accent }
  var iconSize: RemoteFloat { theme.base.iconSize }
  var stackSpacing: RemoteFloat { theme.base.stackSpacing }
  var defaultPadding: RemoteFloat { theme.base.defaultPadding }

  func replacingBase(_ base: RemoteBaseTheme) -> any NearestTheme {
    var theme = theme
    theme.base = base
    return NearestAppleTheme(theme)
  }
}

extension RemoteEnvironmentValues {
  /// The theme the Apple controls in this view draw with. Its `base` is the environment's
  /// `baseTheme`, whichever of the two set it last.
  public var appleTheme: RemoteAppleTheme {
    // Lent by its owner, not copied.
    _read { yield nearestAppleTheme.theme }
    set { nearestTheme = NearestAppleTheme(newValue) }
    _modify {
      // Changed before the environment holds it, so nobody else sees the change.
      let changed = NearestAppleTheme(under: nearestTheme)
      defer { nearestTheme = changed }
      yield &changed.theme
    }
  }

  /// Not inlined, or every reader of the theme reserves room for one made here.
  private var nearestAppleTheme: NearestAppleTheme {
    @inline(never) get {
      guard let nearestTheme else { return .iOS18 }
      return nearestTheme as? NearestAppleTheme ?? NearestAppleTheme(under: nearestTheme)
    }
  }
}

extension RemoteView {
  /// Draws the Apple controls inside this view with `theme`.
  public func appleTheme(_ theme: RemoteAppleTheme) -> RemoteEnvironmentContent<Self> {
    environment(\.appleTheme, theme)
  }
}

/// The theme as a control draws with it: under `.disabled()` its labels, accents and tracks are
/// dimmed, as iOS dims a control.
struct ControlTheme: Sendable {
  /// The surrounding theme, for the values that look the same on a disabled control.
  let undimmed: RemoteAppleTheme
  let isEnabled: Bool

  var label: RemoteColor { isEnabled ? undimmed.label : undimmed.tertiaryLabel }
  var secondaryLabel: RemoteColor { isEnabled ? undimmed.secondaryLabel : undimmed.tertiaryLabel }
  var destructive: RemoteColor { isEnabled ? undimmed.destructive : undimmed.tertiaryLabel }
  var toggleOn: RemoteColor { isEnabled ? undimmed.toggleOn : undimmed.tertiaryFill }
  var toggleOff: RemoteColor { isEnabled ? undimmed.toggleOff : undimmed.fill }
}

/// A view built from the theme and tint it is written under: what every control's body is.
struct ThemedView<Content: RemoteView>: RemoteView {
  let content: @Sendable (ControlTheme, RemoteColor) -> Content

  init(@RemoteViewBuilder _ content: @escaping @Sendable (ControlTheme, RemoteColor) -> Content) {
    self.content = content
  }

  /// Read under `.disabled()`, the theme and tint are dimmed, so every control draws itself
  /// disabled without its own code for it.
  var body: some RemoteView {
    RemoteEnvironmentReader { environment in
      let theme = ControlTheme(undimmed: environment.appleTheme, isEnabled: environment.isEnabled)
      content(theme, environment.isEnabled ? environment.tint : theme.undimmed.tertiaryLabel)
    }
  }
}

extension RemoteView {
  /// Runs `actions` when tapped, unless the view is inside a disabled one: how every Apple control
  /// takes taps.
  func onTapGestureIfEnabled(_ actions: RemoteAction...) -> some RemoteView {
    let view = self
    return RemoteEnvironmentReader { environment in
      if environment.isEnabled { view.onTapGesture(actions) } else { view }
    }
  }
}
