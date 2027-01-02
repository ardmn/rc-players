import RcCreation

/// A ``RemoteSymbol`` drawn at a size, in one colour, as SwiftUI's `Image(systemName:)`.
///
/// ```swift
/// RemoteIcon(.heartFill).foregroundStyle(.systemPink)
/// ```
///
/// An icon is decorative to assistive technologies unless given an `accessibilityLabel`.
public struct RemoteIcon: RemoteView {
  let symbol: RemoteSymbol
  /// The side of the square it is drawn in, or NaN for the theme's `iconSize`: an optional would
  /// make each icon 8 bytes larger.
  private var sizeOrNaN: Double
  /// The icon's own colour, or `nil` for the environment's foreground style.
  var color: RemoteColor?

  /// - Parameters:
  ///   - symbol: What to draw.
  ///   - size: The side of the square it is drawn in, in points, or the theme's `iconSize` unless
  ///     given.
  public init(_ symbol: RemoteSymbol, size: Double? = nil) {
    self.symbol = symbol
    sizeOrNaN = size.map(Self.refusingNaN) ?? .nan
    color = nil
  }

  public func foregroundStyle(_ color: RemoteColor) -> RemoteIcon {
    var copy = self
    copy.color = color
    return copy
  }

  /// The side of the square the icon is drawn in, in points.
  public func iconSize(_ size: Double) -> RemoteIcon {
    var copy = self
    copy.sizeOrNaN = Self.refusingNaN(size)
    return copy
  }

  /// A size that is not a number is an error of the document, as an infinite one is, and not the
  /// theme's size.
  private static func refusingNaN(_ size: Double) -> Double { size.isNaN ? .infinity : size }

  public var body: some RemoteView {
    let icon = self
    return RemoteEnvironmentReader { environment in
      icon.canvas(
        color: icon.color ?? environment.foregroundStyle,
        size: icon.sizeOrNaN.isNaN ? environment.themesIconSize : icon.sizeOrNaN)
    }
  }

  private func canvas(color: RemoteColor, size: Double) -> some RemoteView {
    let scale = size / symbol.gridSize
    let parts = symbol.parts
    return RemoteCanvas { context, _ in
      for part in parts {
        let path = part.path.applying(scale: scale)
        switch part.style {
        case .fill:
          context.fill(.path(path), with: color)
        case .stroke(let lineWidth):
          context.stroke(
            .path(path), with: color, lineWidth: lineWidth * scale, lineCap: .round,
            lineJoin: .round)
        }
      }
    }
    .frame(width: RemoteFloat(size), height: RemoteFloat(size))
  }
}

/// A hairline between content, as SwiftUI's `Divider`: across a vertical stack, or down a
/// horizontal one with ``RemoteDivider/Axis/vertical``.
public struct RemoteDivider: RemoteView {
  /// The direction the line runs.
  public enum Axis: Hashable, Sendable {
    case horizontal, vertical
  }

  // In this order they take the least room: each row that may show a divider reserves it.
  let thickness: RemoteFloat?
  let color: RemoteColor?
  let axis: Axis

  /// - Parameters:
  ///   - axis: The direction the line runs.
  ///   - color: The line's colour, or the theme's `dividerColor` unless given.
  ///   - thickness: The line's width in points, or the theme's `dividerThickness` unless given.
  public init(
    _ axis: Axis = .horizontal, color: RemoteColor? = nil, thickness: RemoteFloat? = nil
  ) {
    self.axis = axis
    self.color = color
    self.thickness = thickness
  }

  public var body: some RemoteView {
    let divider = self
    return RemoteEnvironmentReader { environment in
      let theme = environment.baseTheme
      let color = divider.color ?? theme.dividerColor
      let thickness = divider.thickness ?? theme.dividerThickness
      switch divider.axis {
      case .horizontal: color.frame(maxWidth: .infinity, height: thickness)
      case .vertical: color.frame(width: thickness, maxHeight: .infinity)
      }
    }
  }
}

/// Written without the search for states that a view of an application needs: a divider has none.
extension RemoteDivider: RemotePrimitive {
  package func write(to writer: RemoteWriter) throws(RemoteEncodingError) {
    try writer.write(body)
  }
}

/// A symbol beside a title, as SwiftUI's `Label`. Its font and colour come from the environment,
/// as a text's do.
///
/// ```swift
/// RemoteLabel("Favourites", symbol: .starFill).foregroundStyle(.systemYellow)
/// RemoteLabel("Alerts", symbol: .bellFill).iconStyle(.systemRed).font(.headline)
/// ```
public struct RemoteLabel: RemoteView {
  let title: RemoteString
  let symbol: RemoteSymbol

  public init(_ title: RemoteString, symbol: RemoteSymbol) {
    self.title = title
    self.symbol = symbol
  }

  @_disfavoredOverload
  public init(_ title: some StringProtocol, symbol: RemoteSymbol) {
    self.init(RemoteString(String(title)), symbol: symbol)
  }

  public var body: some RemoteView {
    let label = self
    return RemoteEnvironmentReader { environment in
      let theme = environment.baseTheme
      let icon = RemoteIcon(label.symbol, size: environment.font.pointSize * theme.labelIconScale)
        .foregroundStyle(environment.iconStyle ?? environment.foregroundStyle)
      let gap = theme.labelIconSpacing
      RemoteHStack(alignment: .center, spacing: Double(gap.constant ?? 0)) {
        icon
        LabelTitle(title: label.title, gap: gap)
      }
    }
  }
}

/// The title of a label, behind the gap where that is a variable: a row's own gap is a number.
private struct LabelTitle: RemoteView, RemotePrimitive {
  typealias Body = Never

  let title: RemoteString
  let gap: RemoteFloat

  func write(to writer: RemoteWriter) throws(RemoteEncodingError) {
    if gap.constant == nil { try RemoteSpacer(length: gap).write(to: writer) }
    try RemoteText(title).write(to: writer)
  }
}

extension RemoteEnvironmentValues {
  /// Not finite, which `encode()` refuses, for a variable.
  fileprivate var themesIconSize: Double {
    nearestMetricsOwner.metrics.iconSize.constant.map(Double.init) ?? .infinity
  }
}

private struct IconStyleKey: RemoteEnvironmentKey {
  static var defaultValue: RemoteColor? { nil }
}

extension RemoteEnvironmentValues {
  /// The colour of the labels' symbols inside this view, where it differs from their titles';
  /// `nil` draws them in the foreground style.
  public var iconStyle: RemoteColor? {
    get { self[IconStyleKey.self] }
    set { self[IconStyleKey.self] = newValue }
  }
}

extension RemoteView {
  /// Colours the symbols of the labels inside this view, as a tinted list icon is; their titles
  /// keep the foreground style.
  public func iconStyle(_ color: RemoteColor) -> RemoteEnvironmentContent<Self> {
    environment(\.iconStyle, color)
  }
}

extension RemoteButton where Label == RemoteLabel {
  /// A button labelled with a symbol and `title`, as SwiftUI's `Button(_:systemImage:action:)`.
  public init(
    _ title: RemoteString, symbol: RemoteSymbol, role: RemoteButtonRole? = nil,
    action: RemoteAction...
  ) {
    self.init(role: role, actions: action) { RemoteLabel(title, symbol: symbol) }
  }

  @_disfavoredOverload
  public init(
    _ title: some StringProtocol, symbol: RemoteSymbol, role: RemoteButtonRole? = nil,
    action: RemoteAction...
  ) {
    self.init(role: role, actions: action) { RemoteLabel(title, symbol: symbol) }
  }
}
