import RcCreation

/// Every colour and number a theme holds, found by reflection, so that none can be forgotten.
enum ThemeWalk {
  struct Leaf {
    let name: String
    let content: Any

    var color: RemoteColor? { content as? RemoteColor }
  }

  static func values(of theme: Any) -> [Leaf] {
    Mirror(reflecting: theme).children.flatMap { child in
      child.value is RemoteColor || child.value is RemoteFloat || child.value is Double
        ? [Leaf(name: child.label ?? "", content: child.value)] : values(of: child.value)
    }
  }
}
