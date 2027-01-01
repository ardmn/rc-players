import RcCreation
import RcCreationAppleUI

/// One thing written around a view.
enum ThemeLayer: Sendable {
  case theme(SystemTheme)
  case field(ThemeField, ThemeFieldValue)
  /// The same through `\.appleTheme.base`.
  case fieldThroughAppleTheme(ThemeField, ThemeFieldValue)
  case secondaryAsLabel
  case foregroundStyle(ExpectedColor)
  case primaryForegroundStyle
  case tint(ExpectedColor)
  case noTint
  case disabled

  /// What an author chose, which no theme sets.
  static let authorsColor = ExpectedColor.pair(0xAA00BB, dark: 0xCC00DD)

  /// The track that main gave a switch that is off: `systemFill`, more opaque than iOS 18 has it.
  static let mainsSwitchGrey = field(
    .toggleOff,
    ThemeFieldValue(color: .pair(0x787880, 0.2, dark: 0x787880, 0.36), length: 0))

  /// Main did not dim that track on a disabled switch, whose theme is now drawn at half its opacity.
  static let mainsDisabledSwitchGrey = field(
    .toggleOff,
    ThemeFieldValue(color: .pair(0x787880, 0.4, dark: 0x787880, 0.72), length: 0))

  func applied(to view: AnyRemoteView) -> AnyRemoteView {
    switch self {
    case .theme(let system): AnyRemoteView(view.appleTheme(system.theme))
    case .field(let field, let newValue): view.environment(field.place, setTo: newValue)
    case .fieldThroughAppleTheme(let field, let newValue):
      view.environment(field.placeThroughAppleTheme, setTo: newValue)
    case .secondaryAsLabel: AnyRemoteView(view.environment(\.baseTheme.label, .secondary))
    case .foregroundStyle(let color): AnyRemoteView(view.foregroundStyle(color.remoteColor))
    case .primaryForegroundStyle: AnyRemoteView(view.foregroundStyle(.primary))
    case .tint(let color): AnyRemoteView(view.tint(color.remoteColor))
    case .noTint: AnyRemoteView(view.tint(nil))
    case .disabled: AnyRemoteView(view.disabled())
    }
  }
}

extension RemoteView {
  /// This view as main wrote it, whose recorded documents have another grey.
  func withMainsSwitchGrey() -> AnyRemoteView { inside([.mainsSwitchGrey]) }

  /// This view inside `layers`, the outermost first.
  func inside(_ layers: [ThemeLayer]) -> AnyRemoteView {
    layers.reversed().reduce(AnyRemoteView(self)) { view, layer in layer.applied(to: view) }
  }
}

/// The rules of who wins, over literal numbers: the author, then the nearest theme, then iOS 18.
struct ExpectedEnvironment: Sendable {
  /// `.secondary` as a fraction of the foreground.
  static let secondaryLevel = 0.6

  private(set) var theme = ExpectedTheme.iOS18
  private var authorsForeground: ExpectedColor?
  private var authorsTint: ExpectedColor?
  private(set) var isEnabled = true

  init(_ layers: [ThemeLayer] = []) {
    for layer in layers { enter(layer) }
  }

  var foregroundStyle: ExpectedColor { authorsForeground ?? theme.label }
  var tint: ExpectedColor { authorsTint ?? theme.accent }

  /// What a disabled control draws instead.
  var controlLabel: ExpectedColor { isEnabled ? theme.label : theme.tertiaryLabel }
  var controlSecondaryLabel: ExpectedColor {
    isEnabled ? theme.secondaryLabel : theme.tertiaryLabel
  }
  var controlDestructive: ExpectedColor { isEnabled ? theme.destructive : theme.tertiaryLabel }
  var controlAccent: ExpectedColor { isEnabled ? tint : theme.tertiaryLabel }
  var controlToggleOn: ExpectedColor { isEnabled ? theme.toggleOn : theme.tertiaryFill }
  var controlToggleOff: ExpectedColor { theme.toggleOff.dimmed(by: isEnabled ? 1 : 0.5) }

  private mutating func enter(_ layer: ThemeLayer) {
    switch layer {
    case .theme(let system): theme = system.expected
    case .field(let field, let newValue), .fieldThroughAppleTheme(let field, let newValue):
      theme.set(field, to: newValue)
    case .secondaryAsLabel: theme.label = theme.label.dimmed(by: Self.secondaryLevel)
    case .foregroundStyle(let color): authorsForeground = color
    case .primaryForegroundStyle: authorsForeground = foregroundStyle
    case .tint(let color): authorsTint = color
    case .noTint: authorsTint = nil
    case .disabled: isEnabled = false
    }
  }
}
