import RcCreation
import RcCreationAppleUI
import RcCreationFoundation

/// A view that draws with values of the theme, and the colours it is expected to draw.
enum ThemeReader: Hashable, Sendable {
  case text, secondaryText, icon, label, primaryColor
  case switchOn, switchOff, stepper, segments, navigationRow
  case borderlessButton, borderedButton, prominentButton
  case destructiveBorderlessButton, destructiveBorderedButton, destructiveProminentButton, badge
  case linearProgress, circularProgress, spinner, circularGauge, capacityGauge, linearGauge
  case horizontalDivider, verticalDivider, list
  case clientsTint, clientsForegroundStyle
  /// A client's component that reads one value of the theme.
  case client(ThemeField)

  /// The side of a square of plain colour, in points.
  fileprivate static let markSide: RemoteFloat = 10

  /// The library's own views.
  static let builtIn: [ThemeReader] = [
    .text, .secondaryText, .icon, .label, .primaryColor, .switchOn, .switchOff, .stepper,
    .segments, .navigationRow, .borderlessButton, .borderedButton, .prominentButton,
    .destructiveBorderlessButton, .destructiveBorderedButton, .destructiveProminentButton,
    .badge, .linearProgress, .circularProgress, .spinner, .circularGauge, .capacityGauge,
    .linearGauge, .horizontalDivider, .verticalDivider, .list,
  ]

  static let all: [ThemeReader] =
    builtIn + [.clientsTint, .clientsForegroundStyle] + ThemeField.allCases.map(ThemeReader.client)

  /// The style of an author this view takes in place of the theme's value.
  enum AuthorsStyle { case foregroundStyle, tint }

  var authorsStyle: AuthorsStyle? {
    switch self {
    case .text, .secondaryText, .icon, .label, .primaryColor, .clientsForegroundStyle:
      .foregroundStyle
    case .navigationRow, .borderlessButton, .borderedButton, .prominentButton, .linearProgress,
      .circularProgress, .circularGauge, .capacityGauge, .linearGauge, .clientsTint:
      .tint
    default: nil
    }
  }

  /// The values this view draws with while it is enabled.
  var fields: [ThemeField] {
    switch self {
    case .text, .secondaryText, .icon, .label, .primaryColor, .clientsForegroundStyle: [.label]
    case .switchOn: [.label, .toggleOn, .thumb]
    case .switchOff: [.label, .toggleOff, .thumb]
    case .stepper: [.label, .stepperFill, .stepperDivider, .dividerThickness]
    case .segments: [.label, .tertiaryFill, .selectedSegment]
    case .navigationRow: [.label, .accent, .onAccent, .secondaryLabel, .tertiaryLabel]
    case .borderlessButton, .borderedButton, .clientsTint: [.accent]
    case .prominentButton: [.accent, .onAccent]
    case .destructiveBorderlessButton, .destructiveBorderedButton: [.destructive]
    case .destructiveProminentButton, .badge: [.destructive, .onAccent]
    case .linearProgress, .circularProgress: [.label, .fill, .accent]
    case .spinner: [.secondaryLabel]
    case .circularGauge, .linearGauge: [.label, .secondaryLabel, .fill, .accent]
    case .capacityGauge: [.label, .fill, .accent]
    case .horizontalDivider, .verticalDivider: [.dividerColor, .dividerThickness]
    case .list:
      [
        .label, .secondaryLabel, .groupedBackground, .groupedRowBackground, .separator,
        .separatorThickness,
      ]
    case .client(let field): [field]
    }
  }

  @RemoteViewBuilder var view: some RemoteView {
    switch self {
    case .text: RemoteText("Text")
    case .secondaryText: RemoteText("Text").foregroundStyle(.secondary)
    case .icon: RemoteIcon(.heartFill)
    case .label: RemoteLabel("Favourites", symbol: .starFill)
    case .primaryColor:
      RemoteColor.primary.frame(width: ThemeReader.markSide, height: ThemeReader.markSide)
    case .switchOn: RemoteToggle("Wi-Fi", isOn: RemoteVariable("on", default: true))
    case .switchOff: RemoteToggle("Wi-Fi", isOn: RemoteVariable("off", default: false))
    case .stepper:
      RemoteStepper("Guests", value: RemoteVariable("guests", default: 2.0), in: 1...8)
    case .segments:
      RemoteSegmentedPicker(
        selection: RemoteVariable("range", default: 0), options: ["Day", "Week"])
    case .navigationRow:
      RemoteNavigationRow("VPN", symbol: .boltFill, value: "On", action: .host("vpn"))
    case .clientsTint:
      RemoteEnvironmentReader {
        $0.tint.frame(width: ThemeReader.markSide, height: ThemeReader.markSide)
      }
    case .clientsForegroundStyle:
      RemoteEnvironmentReader {
        $0.foregroundStyle.frame(width: ThemeReader.markSide, height: ThemeReader.markSide)
      }
    case .client(let field): ThemeFieldReader(field: field)
    case .horizontalDivider: RemoteDivider()
    case .verticalDivider: RemoteDivider(.vertical)
    case .list:
      RemoteList {
        RemoteSection("Network", footer: "Footer") {
          RemoteText("First")
          RemoteText("Second")
        }
      }
    default: buttonOrMeter
    }
  }

  @RemoteViewBuilder private var buttonOrMeter: some RemoteView {
    let half: RemoteFloat = 0.5
    switch self {
    case .borderlessButton: button().buttonStyle(.borderless)
    case .borderedButton: button().buttonStyle(.bordered)
    case .prominentButton: button().buttonStyle(.borderedProminent)
    case .destructiveBorderlessButton: button(role: .destructive).buttonStyle(.borderless)
    case .destructiveBorderedButton: button(role: .destructive).buttonStyle(.bordered)
    case .destructiveProminentButton: button(role: .destructive).buttonStyle(.borderedProminent)
    case .badge: RemoteBadge(count: 3)
    case .linearProgress: RemoteProgressView("Loading", value: half)
    case .circularProgress:
      RemoteProgressView("Loading", value: half).progressViewStyle(.circular)
    case .spinner: RemoteProgressView()
    case .circularGauge: RemoteGauge(value: half, label: "Load", currentValueLabel: "50")
    case .capacityGauge:
      RemoteGauge(value: half, currentValueLabel: "50").gaugeStyle(.accessoryCircularCapacity)
    case .linearGauge:
      RemoteGauge(value: half, label: "Load", minimumValueLabel: "0", maximumValueLabel: "1")
        .gaugeStyle(.linearCapacity)
    default: EmptyRemoteView()
    }
  }

  private func button(role: RemoteButtonRole? = nil) -> RemoteButton<RemoteText> {
    RemoteButton("Go", role: role, action: .host("go"))
  }
}

/// A client's component: it reads a value of the theme as the library's own controls do.
private struct ThemeFieldReader: RemoteView {
  let field: ThemeField

  var body: some RemoteView {
    RemoteEnvironmentReader { [field] environment in
      switch field.place {
      case .color(_, let path):
        environment[keyPath: path].frame(width: ThemeReader.markSide, height: ThemeReader.markSide)
      case .length(_, let path):
        RemoteColor.black.frame(
          width: ThemeReader.markSide, height: RemoteFloat(environment[keyPath: path]))
      }
    }
  }
}

/// A line a view draws, across which its thickness is measured.
struct ExpectedLine {
  let color: ExpectedColor
  let thickness: Double
}

extension ThemeReader {
  /// A bordered button's fill as a fraction of its accent.
  private static let borderedFillLevel = 0.15

  /// Whether the thickness of this view's line is a width: a vertical line.
  var hasVerticalLine: Bool { self == .verticalDivider || self == .stepper }

  func line(in environment: ExpectedEnvironment) -> ExpectedLine? {
    let theme = environment.theme
    return switch self {
    case .horizontalDivider, .verticalDivider:
      ExpectedLine(color: theme.dividerColor, thickness: theme.dividerThickness)
    case .stepper: ExpectedLine(color: theme.stepperDivider, thickness: theme.dividerThickness)
    case .list: ExpectedLine(color: theme.separator, thickness: theme.separatorThickness)
    case .client(.dividerThickness):
      ExpectedLine(color: .black, thickness: theme.dividerThickness)
    case .client(.separatorThickness):
      ExpectedLine(color: .black, thickness: theme.separatorThickness)
    default: nil
    }
  }

  /// Every colour this view paints with inside `environment`, its line's included.
  func colors(in environment: ExpectedEnvironment) -> [ExpectedColor] {
    let theme = environment.theme
    let lineColors = [line(in: environment)?.color].compactMap { $0 }
    return switch self {
    case .text, .icon, .label, .primaryColor, .clientsForegroundStyle:
      [environment.foregroundStyle]
    case .secondaryText:
      [environment.foregroundStyle.dimmed(by: ExpectedEnvironment.secondaryLevel)]
    case .switchOn: [environment.controlLabel, environment.controlToggleOn, theme.thumb]
    case .switchOff: [environment.controlLabel, environment.controlToggleOff, theme.thumb]
    case .stepper: [environment.controlLabel, theme.stepperFill] + lineColors
    case .segments: [environment.controlLabel, theme.tertiaryFill, theme.selectedSegment]
    case .navigationRow:
      [
        environment.controlLabel, environment.controlAccent, theme.onAccent,
        environment.controlSecondaryLabel, theme.tertiaryLabel,
      ]
    case .borderlessButton, .borderedButton, .prominentButton:
      buttonColors(accent: environment.tint, in: environment)
    case .destructiveBorderlessButton, .destructiveBorderedButton, .destructiveProminentButton:
      buttonColors(accent: theme.destructive, in: environment)
    case .badge: [environment.controlDestructive, theme.onAccent]
    case .linearProgress, .circularProgress, .capacityGauge:
      [environment.controlLabel, theme.fill, environment.controlAccent]
    case .spinner: [environment.controlSecondaryLabel]
    case .circularGauge, .linearGauge:
      [
        environment.controlLabel, environment.controlSecondaryLabel, theme.fill,
        environment.controlAccent,
      ]
    case .horizontalDivider, .verticalDivider: lineColors
    case .list:
      [
        environment.foregroundStyle, environment.controlSecondaryLabel, theme.groupedBackground,
        theme.groupedRowBackground,
      ] + lineColors
    case .clientsTint: [environment.tint]
    case .client(let field):
      switch field.place {
      case .color(let expected, _): [theme[keyPath: expected]]
      case .length: lineColors
      }
    }
  }

  private func buttonColors(
    accent: ExpectedColor, in environment: ExpectedEnvironment
  ) -> [ExpectedColor] {
    let theme = environment.theme
    let isBorderless = self == .borderlessButton || self == .destructiveBorderlessButton
    let isBordered = self == .borderedButton || self == .destructiveBorderedButton
    if !environment.isEnabled {
      return isBorderless ? [theme.tertiaryLabel] : [theme.tertiaryLabel, theme.tertiaryFill]
    }
    if isBorderless { return [accent] }
    return isBordered
      ? [accent, accent.dimmed(by: Self.borderedFillLevel)] : [theme.onAccent, accent]
  }
}
