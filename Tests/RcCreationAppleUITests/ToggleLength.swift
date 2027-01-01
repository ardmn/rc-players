/// The lengths of a switch in a theme, named as their properties are, with SwiftUI's measured numbers
/// in points.
enum ToggleLength: String, CaseIterable, Sendable {
  case toggleWidth, toggleHeight, toggleThumbWidth, toggleThumbInset, toggleOverhang
  case toggleTitleSpacing

  static let names = Set(allCases.map(\.rawValue))

  var iOS18: Double {
    switch self {
    case .toggleWidth: 51
    case .toggleHeight: 31
    case .toggleThumbWidth: 27
    case .toggleThumbInset, .toggleOverhang: 2
    case .toggleTitleSpacing: 8
    }
  }

  var iOS27: Double {
    switch self {
    case .toggleWidth: 63
    case .toggleHeight: 28
    case .toggleThumbWidth: 37
    case .toggleThumbInset, .toggleOverhang, .toggleTitleSpacing: iOS18
    }
  }
}
