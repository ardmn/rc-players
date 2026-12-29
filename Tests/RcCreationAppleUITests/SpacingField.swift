import RcCreation
import RcCreationAppleUI

/// A length of a theme, named as its property is, so that a walk over the theme can compare names.
enum SpacingField: String, CaseIterable, Sendable {
  case stackSpacing, defaultPadding, labelIconSpacing, labelIconScale, iconSize

  var path: ThemeField.EnvironmentPath<Double> {
    switch self {
    case .stackSpacing: \.baseTheme.stackSpacing
    case .defaultPadding: \.baseTheme.defaultPadding
    case .labelIconSpacing: \.baseTheme.labelIconSpacing
    case .labelIconScale: \.baseTheme.labelIconScale
    case .iconSize: \.baseTheme.iconSize
    }
  }

  var pathThroughAppleTheme: ThemeField.EnvironmentPath<Double> {
    switch self {
    case .stackSpacing: \.appleTheme.base.stackSpacing
    case .defaultPadding: \.appleTheme.base.defaultPadding
    case .labelIconSpacing: \.appleTheme.base.labelIconSpacing
    case .labelIconScale: \.appleTheme.base.labelIconScale
    case .iconSize: \.appleTheme.base.iconSize
    }
  }

  var themePath: WritableKeyPath<RemoteBaseTheme, Double> {
    switch self {
    case .stackSpacing: \.stackSpacing
    case .defaultPadding: \.defaultPadding
    case .labelIconSpacing: \.labelIconSpacing
    case .labelIconScale: \.labelIconScale
    case .iconSize: \.iconSize
    }
  }

  private static let lengthWithAFraction = 24.5
  private static let largerThanAnySystemIcon = 50.0

  /// Values no theme of the library has. A gap and a padding may be 0; a symbol's side may not.
  var themeValues: [Double] {
    switch self {
    case .stackSpacing, .defaultPadding, .labelIconSpacing: [0, 3, Self.lengthWithAFraction]
    case .labelIconScale: [0.5, 2, 3]
    case .iconSize: [3, Self.lengthWithAFraction, Self.largerThanAnySystemIcon]
    }
  }
}

/// The five lengths by the specification's numbers, the same in each of the library's themes.
struct ExpectedSpacing: Sendable, Equatable {
  private var changedValues: [SpacingField: Double] = [:]

  static let systemDefault = ExpectedSpacing()

  init(_ changedValues: [SpacingField: Double] = [:]) { self.changedValues = changedValues }

  subscript(field: SpacingField) -> Double {
    get { changedValues[field] ?? Self.defaultValue(of: field) }
    set { changedValues[field] = newValue }
  }

  static func defaultValue(of field: SpacingField) -> Double {
    switch field {
    case .stackSpacing: 8
    case .defaultPadding: 16
    case .labelIconSpacing: 8
    case .labelIconScale: 1.2
    case .iconSize: 20
    }
  }
}

/// One thing written around a view that changes its lengths.
enum SpacingLayer: Sendable {
  case field(SpacingField, Double)
  /// The same through `\.appleTheme.base`.
  case fieldThroughAppleTheme(SpacingField, Double)
  /// A client's theme: a system's, with lengths of its own.
  case theme(SystemTheme, ExpectedSpacing)
  /// `\.baseTheme` replaced as a whole.
  case baseTheme(ExpectedSpacing)

  func applied(to view: AnyRemoteView) -> AnyRemoteView {
    switch self {
    case .field(let field, let length): AnyRemoteView(view.environment(field.path, length))
    case .fieldThroughAppleTheme(let field, let length):
      AnyRemoteView(view.environment(field.pathThroughAppleTheme, length))
    case .theme(let system, let spacing):
      AnyRemoteView(view.appleTheme(Self.theme(system, with: spacing)))
    case .baseTheme(let spacing):
      AnyRemoteView(view.environment(\.baseTheme, Self.baseTheme(.iOS18, with: spacing)))
    }
  }

  /// The layer with a system's lengths, which leaves only its colours; `nil` where it has none.
  var colorsOnly: SpacingLayer? {
    switch self {
    case .field, .fieldThroughAppleTheme: nil
    case .theme(let system, _): .theme(system, .systemDefault)
    case .baseTheme: .baseTheme(.systemDefault)
    }
  }

  private static func theme(
    _ system: SystemTheme, with spacing: ExpectedSpacing
  ) -> RemoteAppleTheme {
    var theme = system.theme
    theme.base = baseTheme(theme.base, with: spacing)
    return theme
  }

  private static func baseTheme(
    _ original: RemoteBaseTheme, with spacing: ExpectedSpacing
  ) -> RemoteBaseTheme {
    SpacingField.allCases.reduce(into: original) { theme, field in
      theme[keyPath: field.themePath] = spacing[field]
    }
  }
}

extension [SpacingLayer] {
  /// The lengths inside these layers, the outermost first: the nearest value of each.
  var expectedSpacing: ExpectedSpacing {
    reduce(into: .systemDefault) { spacing, layer in
      switch layer {
      case .field(let field, let length), .fieldThroughAppleTheme(let field, let length):
        spacing[field] = length
      case .theme(_, let themeSpacing), .baseTheme(let themeSpacing): spacing = themeSpacing
      }
    }
  }
}

extension RemoteView {
  /// This view inside `layers`, the outermost first.
  func inside(_ layers: [SpacingLayer]) -> AnyRemoteView {
    layers.reversed().reduce(AnyRemoteView(self)) { view, layer in layer.applied(to: view) }
  }
}
