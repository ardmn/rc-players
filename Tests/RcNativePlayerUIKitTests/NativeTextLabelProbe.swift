import CoreGraphics
import Foundation
import RcNativePlayerCore

@testable import RcNativePlayerUIKit

#if canImport(UIKit)
  import UIKit
#elseif canImport(AppKit)
  import AppKit
#endif

/// Drives this platform's text label (UIKit `NativeTextLabel`, AppKit `NativeMacTextLabel`) the
/// way its component does, in a box of a given size, and reads what it drew.
@MainActor enum NativeTextLabelProbe {
  /// `text` measured, then drawn, by a label in a `box`, as its component does, cutting a text
  /// past `longTextLength` UTF-16 units; each of `earlierBoxes` is laid out first, as a resized
  /// component's label is.
  static func draw(
    _ text: NativeSwiftTextSnapshot, in box: CGSize, longTextLength: Int,
    earlierBoxes: [CGSize] = []
  ) -> NativeDrawnText {
    let component = PlatformView(frame: CGRect(origin: .zero, size: box))
    let label = makeLabel(text, longTextLength: longTextLength)
    component.addSubview(label)
    for size in earlierBoxes + [box] {
      _ = measuredSize(of: label, text, in: size)
      place(label, text, in: CGRect(origin: .zero, size: size))
    }
    return NativeDrawnText(
      pixels: pixels(of: component), shownUnits: shownUnits(of: label),
      accessibilityText: accessibilityText(of: label))
  }

  /// The size the label measures `text` at within a `box`.
  static func measuredSize(
    _ text: NativeSwiftTextSnapshot, in box: CGSize, longTextLength: Int
  ) -> CGSize {
    measuredSize(of: makeLabel(text, longTextLength: longTextLength), text, in: box)
  }

  /// The tops of the lines the label's attributed `text` breaks into at `width`, laid out whole
  /// by TextKit with no line cap.
  static func lineTops(of text: NativeSwiftTextSnapshot, width: CGFloat) -> [CGFloat] {
    let label = makeLabel(text, longTextLength: .max)
    #if canImport(UIKit)
      label.apply(documentScale: 1, layoutDensityScale: 1)
      let attributed = label.attributedText ?? NSAttributedString()
    #else
      let attributed = label.attributedStringValue
    #endif
    let storage = NSTextStorage(attributedString: attributed)
    let manager = NSLayoutManager()
    let container = NSTextContainer(size: CGSize(width: width, height: .greatestFiniteMagnitude))
    container.lineFragmentPadding = 0
    manager.addTextContainer(container)
    storage.addLayoutManager(manager)
    var tops: [CGFloat] = []
    manager.enumerateLineFragments(forGlyphRange: manager.glyphRange(for: container)) {
      rect, _, _, _, _ in tops.append(rect.minY)
    }
    return tops
  }

  /// The head of `text` the reference draws: the whole text, or on AppKit at most its first
  /// ``appKitKernedUnits``, the longest `NSStringDrawing` still kerns. AppKit draws a longer string
  /// unkerned (20,000 x "word " draws exactly as its first 8,192 units at `.kern: 0`), so the
  /// whole text would be an oracle for that, not for the lines a box shows.
  static func exactlyDrawnHead(of text: String) -> String {
    #if canImport(UIKit)
      return text
    #else
      let units = text.utf16
      guard units.count > appKitKernedUnits else { return text }
      let head = (text as NSString).rangeOfComposedCharacterSequence(at: appKitKernedUnits - 1)
      return (text as NSString).substring(to: NSMaxRange(head))
    #endif
  }

  /// A power of two under the 10,240 UTF-16 units past which AppKit drew a text unkerned, and
  /// far past what any corpus box shows.
  static let appKitKernedUnits = 8_192

  #if canImport(UIKit)
    typealias PlatformView = UIView

    private static func makeLabel(_ text: NativeSwiftTextSnapshot, longTextLength: Int)
      -> NativeTextLabel
    {
      let label = NativeTextLabel(
        componentID: 1, commandIndex: 0, command: NativeDrawCommand(text: text), fontNames: [:])
      label.longTextLength = longTextLength
      label.apply(documentScale: 1, layoutDensityScale: 1)
      return label
    }

    private static func measuredSize(
      of label: NativeTextLabel, _ text: NativeSwiftTextSnapshot, in box: CGSize
    ) -> CGSize {
      label.preferredSize(maximumWidth: box.width, maximumHeight: box.height)
    }

    private static func place(
      _ label: NativeTextLabel, _ text: NativeSwiftTextSnapshot, in bounds: CGRect
    ) {
      label.layoutInComponent(
        bounds: bounds, documentScale: 1, layoutDensityScale: 1, layoutDirection: .leftToRight)
    }

    private static func pixels(of view: UIView) -> Data {
      let format = UIGraphicsImageRendererFormat()
      format.scale = 1
      let image = UIGraphicsImageRenderer(bounds: view.bounds, format: format).image {
        view.layer.render(in: $0.cgContext)
      }
      return image.cgImage?.dataProvider?.data as Data? ?? Data()
    }

    private static func shownUnits(of label: NativeTextLabel) -> Int {
      label.attributedText?.length ?? 0
    }

    private static func accessibilityText(of label: NativeTextLabel) -> String? {
      label.accessibilityLabel
    }
  #else
    typealias PlatformView = NSView

    private static func makeLabel(_ text: NativeSwiftTextSnapshot, longTextLength: Int)
      -> NativeMacTextLabel
    {
      let label = NativeMacTextLabel.make(
        text, fontNames: [:], conformanceFontName: nil, textColor: .black)
      label.longTextLength = longTextLength
      return label
    }

    private static func measuredSize(
      of label: NativeMacTextLabel, _ text: NativeSwiftTextSnapshot, in box: CGSize
    ) -> CGSize {
      label.measured(text, maxWidth: box.width, maxHeight: box.height)
    }

    private static func place(
      _ label: NativeMacTextLabel, _ text: NativeSwiftTextSnapshot, in bounds: CGRect
    ) {
      label.place(text, in: bounds)
    }

    private static func pixels(of view: NSView) -> Data {
      guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
        return Data()
      }
      view.cacheDisplay(in: view.bounds, to: bitmap)
      return bitmap.tiffRepresentation ?? Data()
    }

    private static func shownUnits(of label: NativeMacTextLabel) -> Int {
      label.stringValue.utf16.count
    }

    private static func accessibilityText(of label: NativeMacTextLabel) -> String? {
      label.accessibilityValue()
    }
  #endif
}
