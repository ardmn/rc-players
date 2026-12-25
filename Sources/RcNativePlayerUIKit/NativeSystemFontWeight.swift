#if canImport(UIKit)
  import UIKit
  typealias SystemFontWeight = UIFont.Weight
#else
  import AppKit
  typealias SystemFontWeight = NSFont.Weight
#endif

/// The system font's weight for a document's CSS weight.
enum NativeSystemFontWeight {
  /// The named weight nearest a CSS weight, with halves rounded up.
  ///
  /// A weight between two names would cost UIKit its italic or its serif, rounded or monospaced
  /// design.
  ///
  /// - Parameter cssWeight: The document's weight, from 100 (ultra light) to 900 (black).
  /// - Returns: The nearest named weight, or regular for a NaN.
  static func nearest(cssWeight: CGFloat) -> SystemFontWeight {
    switch (cssWeight / 100).rounded() {
    case ...1: .ultraLight
    case 2: .thin
    case 3: .light
    case 5: .medium
    case 6: .semibold
    case 7: .bold
    case 8: .heavy
    case 9...: .black
    default: .regular
    }
  }
}
