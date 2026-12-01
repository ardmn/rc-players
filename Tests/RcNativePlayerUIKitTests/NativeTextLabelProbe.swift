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
  /// A label's runs past its first screen in the background, whatever the host's speed, so a test
  /// can follow its height from the estimate to the exact one.
  static let followedThroughTheBackground = NativeTextRunsLayoutBudget.firstScreen

  /// `text` measured, then drawn, by a label in a `box`, as its component does, cutting a text
  /// past `longTextLength` UTF-16 units; each of `earlierBoxes` is laid out first, as a resized
  /// component's label is.
  static func draw(
    _ text: NativeSwiftTextSnapshot, in box: CGSize, longTextLength: Int,
    earlierBoxes: [CGSize] = []
  ) -> NativeDrawnText {
    draw(
      text, by: makeLabel(text, longTextLength: longTextLength), in: box,
      earlierBoxes: earlierBoxes)
  }

  /// `text` measured, then drawn, by `label` in a `box`, after each of `earlierBoxes`.
  static func draw(
    _ text: NativeSwiftTextSnapshot, by label: Label, in box: CGSize, earlierBoxes: [CGSize] = []
  ) -> NativeDrawnText {
    let component = laidOut(text, by: label, in: box, earlierBoxes: earlierBoxes)
    return NativeDrawnText(
      pixels: pixels(of: component), shownUnits: shownUnits(of: label),
      accessibilityText: accessibilityText(of: label))
  }

  /// The UTF-16 units of `text` a label cutting past `longTextLength` lays out in a `box`, as
  /// ``draw(_:in:longTextLength:earlierBoxes:)`` does, without drawing.
  static func laidOutUnits(
    _ text: NativeSwiftTextSnapshot, in box: CGSize, longTextLength: Int
  ) -> Int {
    let label = makeLabel(text, longTextLength: longTextLength)
    _ = laidOut(text, by: label, in: box)
    return shownUnits(of: label)
  }

  /// A component of `box`'s size holding `label`, measured and placed in each of `earlierBoxes`,
  /// then in `box`.
  private static func laidOut(
    _ text: NativeSwiftTextSnapshot, by label: Label, in box: CGSize, earlierBoxes: [CGSize] = []
  ) -> PlatformView {
    let component = PlatformView(frame: CGRect(origin: .zero, size: box))
    component.addSubview(label)
    for size in earlierBoxes + [box] {
      _ = measuredSize(of: label, text, in: size)
      place(label, text, in: CGRect(origin: .zero, size: size))
    }
    return component
  }

  /// The size the label measures `text` at within a `box`.
  static func measuredSize(
    _ text: NativeSwiftTextSnapshot, in box: CGSize, longTextLength: Int
  ) -> CGSize {
    measuredSize(of: makeLabel(text, longTextLength: longTextLength), text, in: box)
  }

  /// The attributed string the label draws `text` with.
  static func attributedText(of text: NativeSwiftTextSnapshot) -> NSAttributedString {
    let label = makeLabel(text, longTextLength: .max)
    #if canImport(UIKit)
      return label.wholeText ?? NSAttributedString()
    #else
      return label.runsText
    #endif
  }

  /// The tops of the lines the label's attributed `text` breaks into at `width`, laid out whole
  /// by TextKit with no line cap.
  static func lineTops(of text: NativeSwiftTextSnapshot, width: CGFloat) -> [CGFloat] {
    lineFragments(of: attributedText(of: text), width: width).map(\.rect.minY)
  }

  /// The line fragments `attributed` breaks into at `width`, laid out whole by TextKit with no
  /// line cap: each one's rectangle and the part its glyphs use.
  static func lineFragments(of attributed: NSAttributedString, width: CGFloat) -> [(
    rect: CGRect, usedRect: CGRect
  )] {
    let storage = NSTextStorage(attributedString: attributed)
    let manager = NSLayoutManager()
    let container = NSTextContainer(size: CGSize(width: width, height: .greatestFiniteMagnitude))
    container.lineFragmentPadding = 0
    manager.addTextContainer(container)
    storage.addLayoutManager(manager)
    var fragments: [(rect: CGRect, usedRect: CGRect)] = []
    manager.enumerateLineFragments(forGlyphRange: manager.glyphRange(for: container)) {
      rect, usedRect, _, _, _ in fragments.append((rect: rect, usedRect: usedRect))
    }
    return fragments
  }

  /// The pixels TextKit draws of `reference` in `viewport`, at one pixel per point, top down as
  /// ``pixels(of:in:)`` reads a layer.
  static func pixels(of reference: NativeWholeTextReference, in viewport: CGRect) -> Data {
    let bytesPerPixel = 4
    guard
      let context = CGContext(
        data: nil, width: Int(viewport.width), height: Int(viewport.height), bitsPerComponent: 8,
        bytesPerRow: Int(viewport.width) * bytesPerPixel, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return Data() }
    context.translateBy(x: 0, y: viewport.height)
    context.scaleBy(x: 1, y: -1)
    context.translateBy(x: -viewport.minX, y: -viewport.minY)
    context.clip(to: viewport)
    #if canImport(UIKit)
      UIGraphicsPushContext(context)
      reference.draw()
      UIGraphicsPopContext()
    #else
      NSGraphicsContext.saveGraphicsState()
      NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
      reference.draw()
      NSGraphicsContext.restoreGraphicsState()
    #endif
    guard let bitmapBytes = context.data else { return Data() }
    return Data(bytes: bitmapBytes, count: Int(viewport.height) * context.bytesPerRow)
  }

  /// The pixels a ``NativeTextRunsLayer`` as tall as `textHeight` draws of `runs` in `viewport`,
  /// at one pixel per point, given the context Core Animation gives a tile on this platform.
  static func pixels(
    of runs: [NativeTextRun], width: CGFloat, textHeight: CGFloat, in viewport: CGRect
  ) -> Data {
    let layer = NativeTextRunsLayer()
    layer.frame = CGRect(x: 0, y: 0, width: width, height: textHeight)
    layer.show(runs, width: width)
    return pixels(of: layer, in: viewport)
  }

  /// The pixels `layer` draws in `viewport` of its bounds, at one pixel per point.
  static func pixels(of layer: NativeTextRunsLayer, in viewport: CGRect) -> Data {
    let textHeight = layer.bounds.height
    let bytesPerPixel = 4
    guard
      let context = CGContext(
        data: nil, width: Int(viewport.width), height: Int(viewport.height), bitsPerComponent: 8,
        bytesPerRow: Int(viewport.width) * bytesPerPixel, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return Data() }
    #if canImport(UIKit)
      let drawsTopDown = true
    #else
      let drawsTopDown = layer.contentsAreFlipped()
    #endif
    if drawsTopDown {
      context.translateBy(x: 0, y: viewport.height)
      context.scaleBy(x: 1, y: -1)
      context.translateBy(x: -viewport.minX, y: -viewport.minY)
      context.clip(to: viewport)
    } else {
      // An AppKit layer outside a flipped view draws bottom up: the viewport's bottom is at the
      // layer's height less its maxY.
      let bottomUp = CGRect(
        x: viewport.minX, y: textHeight - viewport.maxY, width: viewport.width,
        height: viewport.height)
      context.translateBy(x: -bottomUp.minX, y: -bottomUp.minY)
      context.clip(to: bottomUp)
    }
    layer.draw(in: context)
    guard let bitmapBytes = context.data else { return Data() }
    return Data(bytes: bitmapBytes, count: Int(viewport.height) * context.bytesPerRow)
  }

  #if canImport(UIKit)
    typealias PlatformView = UIView
    typealias Label = NativeTextLabel

    static func makeLabel(_ text: NativeSwiftTextSnapshot, longTextLength: Int)
      -> NativeTextLabel
    {
      let label = NativeTextLabel(
        componentID: 1, commandIndex: 0, command: NativeDrawCommand(text: text), fontNames: [:])
      label.longTextLength = longTextLength
      label.textRuns.layoutBudget = followedThroughTheBackground
      label.apply(documentScale: 1, layoutDensityScale: 1)
      return label
    }

    static func measuredSize(
      of label: NativeTextLabel, _ text: NativeSwiftTextSnapshot, in box: CGSize
    ) -> CGSize {
      label.preferredSize(maximumWidth: box.width, maximumHeight: box.height)
    }

    static func place(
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

    static func shownUnits(of label: NativeTextLabel) -> Int {
      label.attributedText?.length ?? 0
    }

    static func accessibilityText(of label: NativeTextLabel) -> String? {
      label.accessibilityLabel
    }
  #else
    typealias PlatformView = NSView
    typealias Label = NativeMacTextLabel

    static func makeLabel(_ text: NativeSwiftTextSnapshot, longTextLength: Int)
      -> NativeMacTextLabel
    {
      let label = NativeMacTextLabel.make(
        text, fontNames: [:], conformanceFontName: nil, textColor: .black)
      label.longTextLength = longTextLength
      label.textRuns.layoutBudget = followedThroughTheBackground
      return label
    }

    static func measuredSize(
      of label: NativeMacTextLabel, _ text: NativeSwiftTextSnapshot, in box: CGSize
    ) -> CGSize {
      label.measured(text, maxWidth: box.width, maxHeight: box.height)
    }

    static func place(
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

    static func shownUnits(of label: NativeMacTextLabel) -> Int {
      label.stringValue.utf16.count
    }

    static func accessibilityText(of label: NativeMacTextLabel) -> String? {
      label.accessibilityValue()
    }
  #endif
}

/// All of a text laid out by one TextKit stack at a width, words wrapping as a text whose every
/// line shows wraps them: the reference for its runs, made without the runs' own code.
@MainActor struct NativeWholeTextReference {
  private let manager = NSLayoutManager()
  private let storage: NSTextStorage
  private let container: NSTextContainer
  /// The laid-out text's height, in points.
  let height: CGFloat

  init(_ text: NSAttributedString, width: CGFloat) {
    let wrapped = NSMutableAttributedString(attributedString: text)
    let whole = NSRange(location: 0, length: wrapped.length)
    wrapped.enumerateAttribute(.paragraphStyle, in: whole) { style, range, _ in
      let wrapping = NSMutableParagraphStyle()
      if let style = style as? NSParagraphStyle { wrapping.setParagraphStyle(style) }
      wrapping.lineBreakMode = .byWordWrapping
      wrapped.addAttribute(.paragraphStyle, value: wrapping, range: range)
    }
    storage = NSTextStorage(attributedString: wrapped)
    container = NSTextContainer(size: CGSize(width: width, height: .greatestFiniteMagnitude))
    container.lineFragmentPadding = 0
    manager.addTextContainer(container)
    storage.addLayoutManager(manager)
    manager.ensureLayout(for: container)
    height = manager.usedRect(for: container).maxY
  }

  /// Draws every glyph into the current graphics context, the text's top at its origin.
  func draw() {
    manager.drawGlyphs(forGlyphRange: manager.glyphRange(for: container), at: .zero)
  }
}
