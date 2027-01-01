import RcCreation
import RcCreationAppleUI

/// Every colour and number a theme holds, found by reflection, so that none can be forgotten.
enum ThemeWalk {
  struct Leaf {
    let name: String
    let content: Any

    var color: RemoteColor? { content as? RemoteColor }
  }

  static func values(of theme: RemoteAppleTheme) -> [Leaf] {
    var theme = theme
    theme.base.holdMetrics()
    theme.holdLengths()
    return leaves(of: theme)
  }

  static func values(of theme: RemoteBaseTheme) -> [Leaf] {
    var theme = theme
    theme.holdMetrics()
    return leaves(of: theme)
  }

  private static func leaves(of theme: Any) -> [Leaf] {
    Mirror(reflecting: theme).children.flatMap { child in
      child.value is RemoteColor || child.value is RemoteFloat || child.value is Double
        ? [Leaf(name: child.label ?? "", content: child.value)] : leaves(of: child.value)
    }
  }
}

extension RemoteBaseTheme {
  /// A theme holds its values that are no colours only once one of them is set.
  fileprivate mutating func holdMetrics() { dividerThickness = dividerThickness }
}

extension RemoteAppleTheme {
  /// A theme holds its lengths only once one of them is set.
  fileprivate mutating func holdLengths() { separatorThickness = separatorThickness }
}
