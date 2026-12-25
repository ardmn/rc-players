#if canImport(UIKit)
  import UIKit
#else
  import AppKit
#endif

/// The system font's weight for a document's CSS weight.
enum NativeSystemFontWeight {
  /// Apple's named weight at each hundred of the CSS scale, lightest first.
  private static let namedWeights: [(cssWeight: CGFloat, rawValue: CGFloat)] = {
    #if canImport(UIKit)
      typealias SystemWeight = UIFont.Weight
    #else
      typealias SystemWeight = NSFont.Weight
    #endif
    let named: [(CGFloat, SystemWeight)] = [
      (100, .ultraLight), (200, .thin), (300, .light), (400, .regular), (500, .medium),
      (600, .semibold), (700, .bold), (800, .heavy), (900, .black),
    ]
    return named.map { (cssWeight: $0.0, rawValue: $0.1.rawValue) }
  }()

  /// The raw value of the system font weight that draws a CSS weight.
  ///
  /// A weight between two named ones lies linearly between their raw values.
  ///
  /// - Parameter cssWeight: The document's weight, held within the named ones.
  /// - Returns: A font weight's raw value, or NaN for a NaN `cssWeight`.
  static func rawValue(cssWeight: CGFloat) -> CGFloat {
    let lightest = namedWeights[0]
    let heaviest = namedWeights[namedWeights.count - 1]
    let held = min(max(cssWeight, lightest.cssWeight), heaviest.cssWeight)

    // Only a NaN, which the clamp lets through, has no named weight at or above it.
    guard
      let upperIndex = namedWeights.dropFirst().firstIndex(where: { held <= $0.cssWeight })
    else { return held }
    let lower = namedWeights[upperIndex - 1]
    let upper = namedWeights[upperIndex]
    let fraction = (held - lower.cssWeight) / (upper.cssWeight - lower.cssWeight)
    return lower.rawValue + (upper.rawValue - lower.rawValue) * fraction
  }
}
