import RcCreation
import RcCreationFoundation

/// The colours and lengths Apple's controls draw with on one version of iOS, as
/// `RemoteMaterialTheme` carries Material's. Choose a version's theme, or change some of its
/// values:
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
  /// The track of a progress view and a gauge.
  public var fill = RemoteColor.systemFill
  /// A segmented control's background and a disabled button's.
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
  public var toggleOff = RemoteColor.secondarySystemFill
  /// A switch's thumb: the round part that moves.
  public var thumb = RemoteColor.white
  /// The width of a switch's track, in points. Its ends are half circles.
  public var toggleWidth: RemoteFloat {
    get { metricsOwner.metrics.toggleWidth }
    set { metrics.toggleWidth = newValue }
  }
  /// The height of a switch's track, in points.
  public var toggleHeight: RemoteFloat {
    get { metricsOwner.metrics.toggleHeight }
    set { metrics.toggleHeight = newValue }
  }
  /// The width of a switch's ``thumb``, in points.
  public var toggleThumbWidth: RemoteFloat {
    get { metricsOwner.metrics.toggleThumbWidth }
    set { metrics.toggleThumbWidth = newValue }
  }
  /// Between a switch's ``thumb`` and the edges of its track, in points.
  public var toggleThumbInset: RemoteFloat {
    get { metricsOwner.metrics.toggleThumbInset }
    set { metrics.toggleThumbInset = newValue }
  }
  /// How far a switch is drawn to the right of the room it takes in its row, in points. ``iOS18``
  /// and ``iOS27`` have 2, so their switches end 2 points beyond the row's other content.
  public var toggleOverhang: RemoteFloat {
    get { metricsOwner.metrics.toggleOverhang }
    set { metrics.toggleOverhang = newValue }
  }
  /// Between a switch's title and its track, in points. A spacing below ``toggleOverhang`` counts
  /// as the overhang. In a right-to-left layout a player that doesn't mirror offsets, as those for
  /// iPhone and Mac, leaves a gap narrower by twice the overhang.
  public var toggleTitleSpacing: RemoteFloat {
    get { metricsOwner.metrics.toggleTitleSpacing }
    set { metrics.toggleTitleSpacing = newValue }
  }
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
  /// `nil` for the lengths of iOS 18, so that a theme of other colours is copied without them.
  var changedMetrics: MetricsOwner?

  /// `base.label`: the text of controls, and of every view outside any `foregroundStyle`.
  public var label: RemoteColor {
    get { base.label }
    set { base.label = newValue }
  }

  /// The colours and lengths of iOS 18 and earlier: the theme of a view outside any `appleTheme`.
  public static let iOS18 = RemoteAppleTheme(base: .iOS18)

  /// The colours, the switch and the thicker lines of lists of iOS 27.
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
    destructive: .adaptive(light: .hex(0xFF383C), dark: .hex(0xFF4245)),
    changedMetrics: .iOS27)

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

extension RemoteAppleTheme {
  /// The lengths of a switch, in points. The defaults are those of iOS 18.
  struct Metrics: Sendable {
    var toggleWidth: RemoteFloat = 51
    var toggleHeight: RemoteFloat = 31
    var toggleThumbWidth: RemoteFloat = 27
    var toggleThumbInset: RemoteFloat = 2
    var toggleOverhang: RemoteFloat = 2
    var toggleTitleSpacing: RemoteFloat = 8

    var thumbHeight: RemoteFloat { toggleHeight - 2 * toggleThumbInset }
    /// How far the thumb moves from off to on.
    var travel: RemoteFloat { toggleWidth - 2 * toggleThumbInset - toggleThumbWidth }
  }

  /// Never changed itself, as copies of a theme share it.
  final class MetricsOwner: Sendable {
    static let iOS18 = MetricsOwner(Metrics())
    static let iOS27 = MetricsOwner(
      Metrics(toggleWidth: 63, toggleHeight: 28, toggleThumbWidth: 37))

    let metrics: Metrics

    init(_ metrics: Metrics) { self.metrics = metrics }
  }

  var metricsOwner: MetricsOwner { changedMetrics ?? .iOS18 }

  private var metrics: Metrics {
    get { metricsOwner.metrics }
    set { changedMetrics = MetricsOwner(newValue) }
  }
}

final class NearestAppleTheme: NearestTheme {
  static let iOS18 = NearestAppleTheme(.iOS18)

  /// Changed only by the one who made the object, before the environment holds it.
  nonisolated(unsafe) fileprivate(set) var theme: RemoteAppleTheme

  init(_ theme: RemoteAppleTheme) { self.theme = theme }

  /// The nearest theme if it is Apple's, else the theme of iOS 18 on the nearest base values. Not
  /// inlined, or every change of a theme reserves room for one more.
  @inline(never)
  init(under nearest: (any NearestTheme)?) {
    if let nearest = nearest as? NearestAppleTheme {
      theme = nearest.theme
    } else {
      theme = .iOS18
      if let nearest { theme.base = nearest.base }
    }
  }

  var base: RemoteBaseTheme { theme.base }
  var label: RemoteColor { theme.base.label }
  var accent: RemoteColor { theme.base.accent }
  var metricsOwner: RemoteBaseTheme.MetricsOwner { theme.base.metricsOwner }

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
    get { nearestAppleTheme.theme }
    set { nearestTheme = NearestAppleTheme(newValue) }
    _modify {
      // Changed before the environment holds it, so nobody else sees the change.
      let changed = NearestAppleTheme(under: nearestTheme)
      defer { nearestTheme = changed }
      yield &changed.theme
    }
  }

  /// The owner of `appleTheme`, which the controls read. Not inlined, or every reader reserves
  /// room for a theme made here.
  var nearestAppleTheme: NearestAppleTheme {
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
  var toggleOn: RemoteColor { isEnabled ? undimmed.toggleOn : undimmed.toggleOn.opacity(0.5) }
  var toggleOff: RemoteColor { isEnabled ? undimmed.toggleOff : undimmed.toggleOff.opacity(0.5) }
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
      let theme = ControlTheme(
        undimmed: environment.nearestAppleTheme.theme, isEnabled: environment.isEnabled)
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
