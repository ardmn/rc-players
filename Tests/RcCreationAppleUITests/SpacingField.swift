import RcCreation
import RcCreationAppleUI

/// A length of a theme, named as its property is, so that a walk over the theme can compare names.
enum SpacingField: String, CaseIterable, Sendable {
  case stackSpacing, defaultPadding, labelIconSpacing, labelIconScale, iconSize

  /// Where a field stands under `Root`: a length may be a variable, a factor is a number.
  enum Place<Root> {
    case length(WritableKeyPath<Root, RemoteFloat> & Sendable)
    case factor(WritableKeyPath<Root, Double> & Sendable)
  }

  var place: Place<RemoteEnvironmentValues> {
    switch self {
    case .stackSpacing: .length(\.baseTheme.stackSpacing)
    case .defaultPadding: .length(\.baseTheme.defaultPadding)
    case .labelIconSpacing: .length(\.baseTheme.labelIconSpacing)
    case .labelIconScale: .factor(\.baseTheme.labelIconScale)
    case .iconSize: .length(\.baseTheme.iconSize)
    }
  }

  var placeThroughAppleTheme: Place<RemoteEnvironmentValues> {
    switch self {
    case .stackSpacing: .length(\.appleTheme.base.stackSpacing)
    case .defaultPadding: .length(\.appleTheme.base.defaultPadding)
    case .labelIconSpacing: .length(\.appleTheme.base.labelIconSpacing)
    case .labelIconScale: .factor(\.appleTheme.base.labelIconScale)
    case .iconSize: .length(\.appleTheme.base.iconSize)
    }
  }

  /// `nil` for a length that is not a number.
  func amount(in theme: RemoteBaseTheme) -> Double? {
    let length: RemoteFloat? =
      switch self {
      case .stackSpacing: theme.stackSpacing
      case .defaultPadding: theme.defaultPadding
      case .labelIconSpacing: theme.labelIconSpacing
      case .iconSize: theme.iconSize
      case .labelIconScale: nil
      }
    return self == .labelIconScale ? theme.labelIconScale : length?.constant.map { Double($0) }
  }

  func set(_ amount: Double, in theme: inout RemoteBaseTheme) {
    switch self {
    case .stackSpacing: theme.stackSpacing = RemoteFloat(amount)
    case .defaultPadding: theme.defaultPadding = RemoteFloat(amount)
    case .labelIconSpacing: theme.labelIconSpacing = RemoteFloat(amount)
    case .labelIconScale: theme.labelIconScale = amount
    case .iconSize: theme.iconSize = RemoteFloat(amount)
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
    case .field(let field, let length): view.environment(field.place, setTo: length)
    case .fieldThroughAppleTheme(let field, let length):
      view.environment(field.placeThroughAppleTheme, setTo: length)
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
      field.set(spacing[field], in: &theme)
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

extension RemoteEnvironmentValues {
  subscript(place: SpacingField.Place<RemoteEnvironmentValues>) -> RemoteFloat {
    switch place {
    case .length(let path): self[keyPath: path]
    case .factor(let path): RemoteFloat(self[keyPath: path])
    }
  }
}

extension RemoteView {
  func environment(
    _ place: SpacingField.Place<RemoteEnvironmentValues>, setTo amount: Double
  ) -> AnyRemoteView {
    switch place {
    case .length(let path): AnyRemoteView(environment(path, RemoteFloat(amount)))
    case .factor(let path): AnyRemoteView(environment(path, amount))
    }
  }

  /// This view inside `layers`, the outermost first.
  func inside(_ layers: [SpacingLayer]) -> AnyRemoteView {
    layers.reversed().reduce(AnyRemoteView(self)) { view, layer in layer.applied(to: view) }
  }
}
