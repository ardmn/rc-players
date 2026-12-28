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
/// Where a view takes `tint`, `foregroundStyle` or a colour of its own, that is stronger than any
/// theme, wherever the theme is set. The title of a toggle, stepper, segment, row, progress view or
/// gauge, a switch's track and a destructive button do not take them yet: they draw the theme's
/// colours. Between themes, the nearest one's value is taken.
public struct RemoteAppleTheme: Sendable {
  private struct Surfaces: Sendable {
    var secondaryLabel = RemoteColor.secondaryLabel
    var tertiaryLabel = RemoteColor.tertiaryLabel
    var separator = RemoteColor.separator
    var separatorThickness = 0.5
    var fill = RemoteColor.systemFill
    var tertiaryFill = RemoteColor.tertiarySystemFill
    var groupedBackground = RemoteColor.systemGroupedBackground
    var groupedRowBackground = RemoteColor.secondarySystemGroupedBackground
    var widgetBackground = RemoteColor.systemBackground
  }

  private struct Controls: Sendable {
    var toggleOn = RemoteColor.systemGreen
    var toggleOff = RemoteColor.systemFill
    var thumb = RemoteColor.white
    var stepperFill = RemoteColor.tertiarySystemFill
    var stepperDivider = RemoteColor.separator
    var selectedSegment = RemoteColor.adaptive(light: .white, dark: .hex(0x636366))
    var destructive = RemoteColor.systemRed
    var onAccent = RemoteColor.white
  }

  /// The values that text and dividers take as well: the environment's `baseTheme`.
  public var base = RemoteBaseTheme.iOS18

  /// Two references, so that a theme is cheap to copy and changing a colour copies half of them.
  private var sharedSurfaces = SharedThemeValues(Surfaces())
  private var sharedControls = SharedThemeValues(Controls())
  private var surfaces: Surfaces {
    get { sharedSurfaces.values }
    set { sharedSurfaces = SharedThemeValues(newValue) }
  }
  private var controls: Controls {
    get { sharedControls.values }
    set { sharedControls = SharedThemeValues(newValue) }
  }

  public var secondaryLabel: RemoteColor {
    get { sharedSurfaces.values.secondaryLabel }
    set { surfaces.secondaryLabel = newValue }
  }
  public var tertiaryLabel: RemoteColor {
    get { sharedSurfaces.values.tertiaryLabel }
    set { surfaces.tertiaryLabel = newValue }
  }
  /// The lines between a list's rows.
  public var separator: RemoteColor {
    get { sharedSurfaces.values.separator }
    set { surfaces.separator = newValue }
  }
  /// The width of ``separator``'s lines, in points.
  public var separatorThickness: Double {
    get { sharedSurfaces.values.separatorThickness }
    set { surfaces.separatorThickness = newValue }
  }
  /// The track of a progress view and a gauge.
  public var fill: RemoteColor {
    get { sharedSurfaces.values.fill }
    set { surfaces.fill = newValue }
  }
  /// A segmented control's background and a disabled button's.
  public var tertiaryFill: RemoteColor {
    get { sharedSurfaces.values.tertiaryFill }
    set { surfaces.tertiaryFill = newValue }
  }
  /// Behind a list's sections.
  public var groupedBackground: RemoteColor {
    get { sharedSurfaces.values.groupedBackground }
    set { surfaces.groupedBackground = newValue }
  }
  /// A list section's rows.
  public var groupedRowBackground: RemoteColor {
    get { sharedSurfaces.values.groupedRowBackground }
    set { surfaces.groupedRowBackground = newValue }
  }
  /// A widget's container background.
  public var widgetBackground: RemoteColor {
    get { sharedSurfaces.values.widgetBackground }
    set { surfaces.widgetBackground = newValue }
  }
  /// A switch's on track: green, as iOS draws it, unless changed.
  public var toggleOn: RemoteColor {
    get { sharedControls.values.toggleOn }
    set { controls.toggleOn = newValue }
  }
  /// A switch's off track.
  public var toggleOff: RemoteColor {
    get { sharedControls.values.toggleOff }
    set { controls.toggleOff = newValue }
  }
  /// A switch's knob.
  public var thumb: RemoteColor {
    get { sharedControls.values.thumb }
    set { controls.thumb = newValue }
  }
  /// Behind a stepper's two buttons.
  public var stepperFill: RemoteColor {
    get { sharedControls.values.stepperFill }
    set { controls.stepperFill = newValue }
  }
  /// The line between a stepper's two buttons.
  public var stepperDivider: RemoteColor {
    get { sharedControls.values.stepperDivider }
    set { controls.stepperDivider = newValue }
  }
  /// The selected segment of a segmented control.
  public var selectedSegment: RemoteColor {
    get { sharedControls.values.selectedSegment }
    set { controls.selectedSegment = newValue }
  }
  /// Destructive buttons and badges.
  public var destructive: RemoteColor {
    get { sharedControls.values.destructive }
    set { controls.destructive = newValue }
  }
  /// Text on an accent-coloured background.
  public var onAccent: RemoteColor {
    get { sharedControls.values.onAccent }
    set { controls.onAccent = newValue }
  }

  /// `base.label`: the text of controls, and of every view outside any `foregroundStyle`.
  public var label: RemoteColor {
    get { base.label }
    set { base.label = newValue }
  }

  private init() {}

  /// The colours of iOS 18 and earlier: the theme of a view outside any `appleTheme`.
  public static let iOS18 = RemoteAppleTheme()

  /// The colours of iOS 26 and 27. The sizes and shapes of controls are those of ``iOS18``.
  public static let iOS27: RemoteAppleTheme = {
    var theme = iOS18
    theme.base = .iOS27
    theme.separator = .adaptive(
      light: .hex(0x3C3C43, opacity: 0.12), dark: .hex(0x545458, opacity: 0.5))
    theme.separatorThickness = 1
    theme.toggleOff = .tertiaryLabel
    theme.stepperFill = .adaptive(
      light: .hex(0x3A3A46, opacity: 0.086), dark: .hex(0xE5E5F2, opacity: 0.078))
    theme.stepperDivider = .adaptive(
      light: .hex(0x3C3C43, opacity: 0.357), dark: .hex(0xEBEBF5, opacity: 0.353))
    theme.destructive = .adaptive(light: .hex(0xFF383C), dark: .hex(0xFF4245))
    return theme
  }()

  /// White on a clear background at decreasing opacities: how WidgetKit draws an accessory widget
  /// (its vibrant rendering mode) on the Lock Screen and in complications.
  public static let vibrant: RemoteAppleTheme = {
    func white(_ opacity: Double) -> RemoteColor { .fixed(.white.opacity(opacity)) }
    var theme = iOS18
    theme.base.label = .white
    theme.base.accent = .white
    theme.base.dividerColor = white(0.3)
    theme.secondaryLabel = white(0.7)
    theme.tertiaryLabel = white(0.45)
    theme.separator = white(0.3)
    theme.fill = white(0.25)
    theme.tertiaryFill = white(0.15)
    theme.groupedBackground = .clear
    theme.groupedRowBackground = white(0.15)
    theme.widgetBackground = .clear
    theme.toggleOn = .white
    theme.toggleOff = white(0.25)
    theme.thumb = .black
    theme.stepperFill = white(0.15)
    theme.stepperDivider = white(0.3)
    theme.selectedSegment = white(0.4)
    theme.destructive = .white
    theme.onAccent = .black
    return theme
  }()
}

private struct AppleThemeKey: RemoteEnvironmentKey {
  static let defaultValue = RemoteAppleTheme.iOS18
}

extension RemoteEnvironmentValues {
  /// The theme the Apple controls in this view draw with. Its `base` is the environment's
  /// `baseTheme`, whichever of the two set it last.
  public var appleTheme: RemoteAppleTheme {
    get {
      var theme = self[AppleThemeKey.self]
      theme.base = baseTheme
      return theme
    }
    set {
      self[AppleThemeKey.self] = newValue
      baseTheme = newValue.base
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
