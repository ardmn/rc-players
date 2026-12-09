#if canImport(UIKit)
  import Foundation
  import RcNativePlayerCore
  import Testing
  import UIKit

  @testable import RcNativePlayerUIKit

  /// `NativeTextLabel` measures and draws without a window: configuring is
  /// `apply(documentScale:layoutDensityScale:)`, and measuring only reads what that built.
  @MainActor @Suite struct NativeTextMeasurementTests {
    private static let words =
      "The quick brown fox jumps over the lazy dog and keeps running past the fence"

    /// A box narrower than `words`, so the text takes several lines in it.
    private static let narrowBoxWidth: CGFloat = 120
    /// The test bitmaps are 8-bit RGBA, alpha last.
    private static let bytesPerPixel = 4
    private static let bitsPerComponent = 8
    private static let alphaOffsetInPixel = 3

    private func makeLabel(
      overflow: Int = NativeSwiftTextOverflow.ellipsis, maximumLines: Int = 2,
      alignment: NativeSwiftTextAlignment = .center, sizeIsDensityTyped: Bool = false,
      text: String = Self.words, fontStyle: Int = NativeSwiftFontStyle.normal
    ) -> NativeTextLabel {
      let snapshot = NativeSwiftTextSnapshot(
        value: text, colorARGB: 0xff00_0000, size: 16, style: fontStyle, weight: 400,
        familyID: -1, alignment: alignment, overflow: overflow, maximumLines: maximumLines,
        sizeIsDensityTyped: sizeIsDensityTyped)
      return NativeTextLabel(
        componentID: 1, commandIndex: 0, command: NativeDrawCommand(text: snapshot),
        fontNames: [:])
    }

    @Test func shrinkingCoreTextKeepsItsLineUntilTheShownBoxClipsIt() throws {
      let label = makeLabel(overflow: NativeSwiftTextOverflow.clip, maximumLines: 1)
      let owner = UIView()
      owner.addSubview(label)
      let shown = CGRect(x: 0, y: 0, width: Self.narrowBoxWidth, height: 12)
      let target = CGRect(origin: .zero, size: CGSize(width: shown.width, height: 0))

      label.layoutInComponent(
        NativeSizeAnimatingText(laidOutContent: target, shownContent: shown),
        isCoreText: true, documentScale: 1, layoutDensityScale: 1, layoutDirection: .leftToRight)

      #expect(label.bounds.height > 0)
      let mask = try #require(label.layer.mask)
      #expect(mask.frame.height == shown.height)
    }

    /// A right-to-left start or end run keeps while it resizes to the half of the box it keeps to
    /// once settled.
    @Test(arguments: [NativeSwiftTextAlignment.start, .end], [false, true])
    func rtlOneRunKeepsToItsSettledHalfWhileResizing(
      alignment: NativeSwiftTextAlignment, grows: Bool
    ) throws {
      let samples = [
        ("שלום", NativeSwiftFontStyle.normal),
        ("שלום 👩🏽‍💻", NativeSwiftFontStyle.normal),
        ("שלום Swift", NativeSwiftFontStyle.italic),
      ]
      for (text, fontStyle) in samples {
        try checkRTLText(text, fontStyle: fontStyle, alignment: alignment, grows: grows)
      }
    }

    private func checkRTLText(
      _ text: String, fontStyle: Int, alignment: NativeSwiftTextAlignment, grows: Bool
    ) throws {
      func newLabel() -> NativeTextLabel {
        makeLabel(
          overflow: NativeSwiftTextOverflow.clip, maximumLines: 1, alignment: alignment,
          text: text, fontStyle: fontStyle)
      }
      let label = newLabel()
      let stationaryLabel = newLabel()
      // Both halves can fit the mixed runs as well as the short Hebrew run.
      let narrow = Self.narrowBoxWidth * 2
      let wide = narrow * 2
      let boxHeight: CGFloat = 40
      let shown = CGRect(x: 0, y: 0, width: grows ? wide : narrow, height: boxHeight)
      let target = CGRect(x: 0, y: 0, width: grows ? narrow : wide, height: boxHeight)
      func layout(shown: CGRect) {
        label.layoutInComponent(
          NativeSizeAnimatingText(laidOutContent: target, shownContent: shown),
          isCoreText: false, documentScale: 1, layoutDensityScale: 1, layoutDirection: .rightToLeft)
      }

      layout(shown: shown)
      let moving = try drawnBitmap(of: label, drawnSize: shown.size)
      // Right to left, start resolves to the right edge and end to the left one.
      let anchorsLeft = alignment == .end
      #expect(hasInk(moving, inLeftHalf: anchorsLeft, width: shown.width), "\(text)")
      #expect(!hasInk(moving, inLeftHalf: !anchorsLeft, width: shown.width), "\(text)")

      layout(shown: target)
      stationaryLabel.layoutInComponent(
        bounds: target, documentScale: 1, layoutDensityScale: 1, layoutDirection: .rightToLeft)
      let settled = try drawnBitmap(of: label, drawnSize: target.size)
      let stationary = try drawnBitmap(of: stationaryLabel, drawnSize: target.size)
      #expect(settled == stationary, "\(text)")
      #expect(hasInk(settled, inLeftHalf: anchorsLeft, width: target.width), "\(text)")
      #expect(!hasInk(settled, inLeftHalf: !anchorsLeft, width: target.width), "\(text)")
      #expect(inkPixelCount(moving) == inkPixelCount(stationary), "\(text)")
    }

    /// The RGBA bytes, row by row with no padding, that `label` draws on a transparent
    /// `drawnSize`, measured and then laid out in `layoutBounds` in the order its owner does both.
    private func drawnBitmap(
      of label: NativeTextLabel, layoutBounds: CGRect, drawnSize: CGSize
    ) throws -> [UInt8] {
      label.apply(documentScale: 1, layoutDensityScale: 1)
      _ = label.preferredSize(maximumWidth: layoutBounds.width)
      label.layoutInComponent(
        bounds: layoutBounds, documentScale: 1, layoutDensityScale: 1,
        layoutDirection: .leftToRight)
      return try drawnBitmap(of: label, drawnSize: drawnSize)
    }

    private func drawnBitmap(of label: NativeTextLabel, drawnSize: CGSize) throws -> [UInt8] {
      let width = Int(drawnSize.width.rounded(.up))
      let height = Int(drawnSize.height.rounded(.up))
      var bitmap = [UInt8](repeating: 0, count: width * height * Self.bytesPerPixel)
      try bitmap.withUnsafeMutableBytes { bytes in
        let context = try #require(
          CGContext(
            data: bytes.baseAddress, width: width, height: height,
            bitsPerComponent: Self.bitsPerComponent,
            bytesPerRow: width * Self.bytesPerPixel, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        context.translateBy(x: label.frame.minX, y: label.frame.minY)
        if let clip = label.layer.mask?.frame { context.clip(to: clip) }
        UIGraphicsPushContext(context)
        label.drawText(in: label.bounds)
        UIGraphicsPopContext()
      }
      return bitmap
    }

    /// Whether `bitmap` has a pixel that is not fully transparent.
    private func hasInk(_ bitmap: [UInt8]) -> Bool {
      stride(from: Self.alphaOffsetInPixel, to: bitmap.count, by: Self.bytesPerPixel).contains {
        bitmap[$0] != 0
      }
    }

    private func hasInk(_ bitmap: [UInt8], inLeftHalf left: Bool, width: CGFloat) -> Bool {
      stride(from: Self.alphaOffsetInPixel, to: bitmap.count, by: Self.bytesPerPixel).contains {
        let x = ($0 / Self.bytesPerPixel) % Int(width)
        return bitmap[$0] != 0 && (x < Int(width) / 2) == left
      }
    }

    private func inkPixelCount(_ bitmap: [UInt8]) -> Int {
      stride(from: Self.alphaOffsetInPixel, to: bitmap.count, by: Self.bytesPerPixel).count {
        bitmap[$0] != 0
      }
    }

    /// AndroidX (androidx-main eea24991) lays out Clip and Visible by the same word-wrapping
    /// `StaticLayout` (`remote-player-core/.../platform/AndroidPaintContext.java:715-735`) and only
    /// clips Clip to its box (`remote-core/.../layout/managers/TextLayout.java:357-363`).
    @Test func aMultiLineClipDrawsTheLinesTheWrappedTextDraws() throws {
      let twoLines = makeLabel(overflow: NativeSwiftTextOverflow.ellipsis, maximumLines: 2)
      twoLines.apply(documentScale: 1, layoutDensityScale: 1)
      let twoLineHeight = twoLines.preferredSize(maximumWidth: Self.narrowBoxWidth).height
      let box = CGRect(x: 0, y: 0, width: Self.narrowBoxWidth, height: twoLineHeight)
      let clipped = makeLabel(overflow: NativeSwiftTextOverflow.clip, maximumLines: 2)
      let wrapped = makeLabel(overflow: NativeSwiftTextOverflow.visible, maximumLines: 2)

      let clippedBitmap = try drawnBitmap(of: clipped, layoutBounds: box, drawnSize: box.size)
      let wrappedBitmap = try drawnBitmap(of: wrapped, layoutBounds: box, drawnSize: box.size)

      #expect(hasInk(clippedBitmap))
      #expect(hasInk(wrappedBitmap))
      #expect(clippedBitmap == wrappedBitmap)
    }

    /// AndroidX (androidx-main eea24991) draws a one-line text with no newline or tab as one run and
    /// clips it to its box (`remote-core/.../layout/managers/TextLayout.java:368-376`).
    @Test func aOneLineClipDrawsTheWholeRunCutAtTheBoxEdge() throws {
      let unboundedWidth: CGFloat = 10_000
      let clipped = makeLabel(
        overflow: NativeSwiftTextOverflow.clip, maximumLines: 1, alignment: .left)
      let whole = makeLabel(
        overflow: NativeSwiftTextOverflow.visible, maximumLines: 1, alignment: .left)
      clipped.apply(documentScale: 1, layoutDensityScale: 1)
      let lineHeight = clipped.preferredSize(maximumWidth: Self.narrowBoxWidth).height
      let box = CGRect(x: 0, y: 0, width: Self.narrowBoxWidth, height: lineHeight)

      let clippedBitmap = try drawnBitmap(of: clipped, layoutBounds: box, drawnSize: box.size)
      let wholeBitmap = try drawnBitmap(
        of: whole, layoutBounds: CGRect(x: 0, y: 0, width: unboundedWidth, height: lineHeight),
        drawnSize: box.size)

      #expect(hasInk(clippedBitmap))
      #expect(hasInk(wholeBitmap))
      #expect(clippedBitmap == wholeBitmap)
    }

    @Test func measuringTwiceGivesTheSameSizeAndLeavesTheLabelAlone() {
      let label = makeLabel()
      label.apply(documentScale: 2, layoutDensityScale: 1)
      let font = label.font
      let text = label.attributedText
      let lines = label.numberOfLines
      let lineBreak = label.lineBreakMode
      let frame = label.frame

      let first = label.preferredSize(maximumWidth: 120)
      let second = label.preferredSize(maximumWidth: 120)

      #expect(first == second)
      #expect(first.width > 0 && first.width <= 120)
      #expect(first.height > 0)
      #expect(label.font == font)
      #expect(label.attributedText == text)
      #expect(label.numberOfLines == lines)
      #expect(label.lineBreakMode == lineBreak)
      #expect(label.frame == frame)
    }

    /// `CoreText`'s font settings reach the label's font: `tnum` and `pnum` set a run of ones to
    /// different widths, which they cannot do unless the features are shaped.
    @Test func fontFeaturesReachTheFont() {
      func width(_ settings: [NativeSwiftFontSetting]) -> CGFloat {
        let snapshot = NativeSwiftTextSnapshot(
          value: "1111111111", colorARGB: 0xff00_0000, size: 16, style: 0, weight: 400,
          familyID: -1, alignment: .left, overflow: NativeSwiftTextOverflow.clip,
          maximumLines: 1, fontSettings: settings)
        let label = NativeTextLabel(
          componentID: 1, commandIndex: 0, command: NativeDrawCommand(text: snapshot),
          fontNames: [:])
        label.apply(documentScale: 1, layoutDensityScale: 1)
        return label.preferredSize(maximumWidth: 1_000).width
      }
      let tabular = width([NativeSwiftFontSetting(tag: "tnum", value: 1)])
      let proportional = width([NativeSwiftFontSetting(tag: "pnum", value: 1)])
      #expect(
        tabular != proportional,
        Comment(rawValue: "tnum measured \(tabular) and pnum \(proportional)"))
    }

    @Test func measuringDoesNotConfigureTheLabel() {
      let label = makeLabel()
      let font = label.font
      let text = label.attributedText
      _ = label.preferredSize(maximumWidth: 120)
      #expect(label.font == font)
      #expect(label.attributedText == text)
    }

    /// The label keeps one TextKit stack across widths; laying it out at another width in between
    /// must not change what an earlier width measures, and must match a stack built for that width.
    @Test func aReusedStackMeasuresAsAFreshOne() {
      for overflow in [
        NativeSwiftTextOverflow.clip, NativeSwiftTextOverflow.ellipsis,
        NativeSwiftTextOverflow.startEllipsis, NativeSwiftTextOverflow.middleEllipsis,
      ] {
        for maximumLines in [1, 2, Int.max] {
          let reused = makeLabel(overflow: overflow, maximumLines: maximumLines)
          reused.apply(documentScale: 1, layoutDensityScale: 1)
          let widths: [CGFloat] = [1000, 80, 37, 240, 80]
          let sizes = widths.map { reused.preferredSize(maximumWidth: $0) }
          for (width, size) in zip(widths, sizes) {
            let fresh = makeLabel(overflow: overflow, maximumLines: maximumLines)
            fresh.apply(documentScale: 1, layoutDensityScale: 1)
            #expect(fresh.preferredSize(maximumWidth: width) == size)
          }
        }
      }
    }

    @Test func applyingAnotherScaleRemeasures() {
      let label = makeLabel(maximumLines: Int.max)
      label.apply(documentScale: 1, layoutDensityScale: 1)
      let small = label.preferredSize(maximumWidth: 200)
      label.apply(documentScale: 2, layoutDensityScale: 1)
      let large = label.preferredSize(maximumWidth: 200)
      #expect(large.height > small.height)
      label.apply(documentScale: 1, layoutDensityScale: 1)
      #expect(label.preferredSize(maximumWidth: 200) == small)
    }

    /// A DP document's literal font size is dp-typed (remote-core alpha22), so it resolves with the
    /// dp-typed geometry scale, as padding does; any other size keeps the document scale.
    @Test func aDensityTypedFontSizeResolvesWithTheLayoutDensityScale() {
      func pointSize(typed: Bool, documentScale: CGFloat, layoutDensityScale: CGFloat) -> CGFloat {
        let label = makeLabel(sizeIsDensityTyped: typed)
        label.apply(documentScale: documentScale, layoutDensityScale: layoutDensityScale)
        return label.font.pointSize
      }
      let doubled = pointSize(typed: false, documentScale: 2, layoutDensityScale: 1)
      let plain = pointSize(typed: false, documentScale: 1, layoutDensityScale: 1)
      #expect(doubled > plain)
      #expect(pointSize(typed: true, documentScale: 1, layoutDensityScale: 2) == doubled)
      #expect(pointSize(typed: true, documentScale: 1, layoutDensityScale: 1) == plain)
      #expect(pointSize(typed: false, documentScale: 1, layoutDensityScale: 2) == plain)

      // A change of the density scale alone rebuilds the font of a dp-typed label.
      let label = makeLabel(sizeIsDensityTyped: true)
      label.apply(documentScale: 1, layoutDensityScale: 1)
      label.apply(documentScale: 1, layoutDensityScale: 2)
      #expect(label.font.pointSize == doubled)
    }

    @Test func emptyWidthMeasuresNothing() {
      let label = makeLabel()
      label.apply(documentScale: 1, layoutDensityScale: 1)
      #expect(label.preferredSize(maximumWidth: 0) == .zero)
    }
  }
#endif
