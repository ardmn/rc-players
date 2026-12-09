#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Foundation
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  extension NativeAppKitSizeAnimationTests {
    /// AndroidX lays a size-animating text's lines out in its target size and paints them aligned
    /// in and clipped to the box it animates through; the AppKit labels do the same.
    @MainActor @Suite struct AnimatingText {
      typealias Documents = NativeSizeAnimationTestDocuments
      typealias TextCases = NativeSizeAnimatingTextTests
      typealias BoxChange = NativeSizeAnimatingTextTests.BoxChange

      /// AndroidX lays a text's lines out in its target size (TextLayout.java:520-540) and animates
      /// only the box painted around them, so its lines do not reflow mid-animation.
      @Test func aSizeAnimatingTextBreaksItsLinesAtTheTargetWidth() throws {
        let text = try AppKitResizingText.frames(
          of: Documents.textWithAHostWidth(), resizedTo: AppKitSizeAnimationHost.writtenBoxWidth)

        #expect(text.midAnimation.textBox.width > text.settled.textBox.width, "the box animates")
        #expect(text.midAnimation.label.size == text.settled.label.size)
      }

      /// Once its animation ends, a clipped label gives up the layer its mask needed and draws into
      /// its parent's layer again, as a label that never animated does.
      @Test func aLabelWhoseClipEndedDrawsIntoItsParentsLayerAgain() throws {
        let text = try AppKitResizingText.frames(
          of: Documents.textWithAHostWidth(alignment: .center),
          resizedTo: AppKitSizeAnimationHost.writtenBoxWidth)

        #expect(text.midAnimation.labelOwnsLayer)
        #expect(!text.settled.labelOwnsLayer)
      }

      /// AndroidX aligns a size-animating text's lines in the box it is animating through and clips
      /// them to it (TextLayout.java:339-367, CoreText.java:533-567).
      @Test func aSizeAnimatingTextIsAlignedAndClippedInItsAnimatedBox() throws {
        let text = try AppKitResizingText.frames(
          of: Documents.textWithAHostWidth(alignment: .center),
          resizedTo: AppKitSizeAnimationHost.writtenBoxWidth)

        // TextLayout centres the block by half the content width it does not fill.
        let centringShift = (text.midAnimation.textBox.width - text.settled.textBox.width) / 2
        let shift = text.midAnimation.label.minX - text.settled.label.minX
        #expect(abs(shift - centringShift) <= TextCases.floatRoundingTolerance, "shift \(shift)")
        let clip = try #require(text.midAnimation.clip, "the text clips to its animated box")
        #expect(clip == CGRect(origin: .zero, size: text.midAnimation.textBox.size))
        #expect(text.settled.clip == nil, "settled text clips to its label only")
      }

      /// Wrapped lines keep to their aligned edge of the box they animate through, by the alignment
      /// value alone (TextLayout.java:339-353@ef999e6c39ee).
      @Test(arguments: TextCases.alignmentCases, BoxChange.allCases)
      func sizeAnimatingLinesKeepToTheirAlignedEdgeOfTheAnimatedBox(
        _ alignment: TextCases.AlignmentCase, change: BoxChange
      ) throws {
        let text = try AppKitResizingText.frames(
          of: Documents.textWithAHostWidth(alignment: alignment.alignment),
          resizedTo: change.writtenTextWidth)

        try expectLines(of: text, keepTo: alignment.edge)
      }

      /// AndroidX picks the edge by the alignment value alone, not the text's direction
      /// (TextLayout.java:339-353@ef999e6c39ee): right-to-left lines keep to the same edge.
      @Test(arguments: TextCases.alignmentCases, BoxChange.allCases)
      func rightToLeftSizeAnimatingLinesKeepToTheEdgeTheirAlignmentNames(
        _ alignment: TextCases.AlignmentCase, change: BoxChange
      ) throws {
        let text = try AppKitResizingText.frames(
          of: Documents.textWithAHostWidth(
            alignment: alignment.alignment, text: Documents.rightToLeftWrappingText),
          resizedTo: change.writtenTextWidth, showing: Documents.rightToLeftWrappingText)

        try expectLines(of: text, keepTo: alignment.edge)
      }

      /// Under a right-to-left app, left, centre and right still name the edge AndroidX aligns the
      /// lines to (TextLayout.java:339-353@ef999e6c39ee).
      @Test(arguments: TextCases.physicalAlignmentCases, BoxChange.allCases)
      func rightToLeftHostKeepsLinesToThePhysicalEdgeTheirAlignmentNames(
        _ alignment: TextCases.AlignmentCase, change: BoxChange
      ) throws {
        let text = try AppKitResizingText.frames(
          of: Documents.textWithAHostWidth(
            alignment: alignment.alignment, text: Documents.rightToLeftWrappingText),
          resizedTo: change.writtenTextWidth, showing: Documents.rightToLeftWrappingText,
          hostDirection: .rightToLeft)

        try expectLines(of: text, keepTo: alignment.edge)
      }

      /// A right-to-left host's start or end run keeps mid-animation to the physical edge its
      /// alignment names: matches AndroidX TextLayout paint (TextLayout.java:339-353@eea249910d72).
      @Test(arguments: TextCases.alignmentCases.filter { [.start, .end].contains($0.alignment) })
      func aRightToLeftOneRunKeepsToTheEdgeItsStartOrEndAlignmentNames(
        _ alignment: TextCases.AlignmentCase
      ) throws {
        let text = try AppKitResizingText.frames(
          of: Documents.textWithAHostWidth(
            alignment: alignment.alignment, maximumLines: 1, text: Documents.rightToLeftWord),
          resizedTo: Documents.widerTextBoxWidth, showing: Documents.rightToLeftWord,
          hostDirection: .rightToLeft)

        try #require(text.midAnimation.textBox.width != text.settled.textBox.width, "it animates")
        try alignment.edge.expect(ink: text.midAnimation.ink, keepsTo: text.midAnimation.content)
      }

      /// AndroidX keeps a text's laid-out lines while its box shrinks and only clips them to the
      /// height it shows (TextLayout.java:355-366@eea249910d72), so they stay visible mid-animation.
      @Test func linesShrinkingToNoHeightStayVisibleInTheirAnimatedBox() throws {
        let host = try AppKitSizeAnimationHost(document: Documents.textWithAHostHeight())
        defer { host.close() }
        #expect(host.session.setFloat(Documents.noHeight, for: Documents.boxHeightName))
        try host.showFrame(Documents.textWidthWriteFrame)

        let mid = try host.textFrames(atFrame: Documents.textMidAnimationFrame)

        try #require(mid.textBox.height > 0, "the box animates")
        #expect(mid.ink != nil, "label \(mid.label)")
        #expect(mid.clip == CGRect(origin: .zero, size: mid.textBox.size))
      }

      /// AndroidX lays lines out once for the box they settle in (TextLayout.java:520-540), so
      /// lines whose box grows taller keep the height they settle at while it animates.
      @Test func linesGrowingFromNoHeightKeepTheirSettledHeight() throws {
        let host = try AppKitSizeAnimationHost(document: Documents.textWithAHostHeight())
        defer { host.close() }
        #expect(host.session.setFloat(Documents.noHeight, for: Documents.boxHeightName))
        try host.showFrame(Documents.textWidthWriteFrame)
        let settledFrame = SizeAnimationFrameClock.settledFrame
        try host.showFrame(settledFrame)
        #expect(host.session.setFloat(Documents.textBoxHeight, for: Documents.boxHeightName))
        try host.showFrame(settledFrame + Documents.textWidthWriteFrame)

        let mid = try host.textFrames(atFrame: settledFrame + Documents.textMidAnimationFrame)
        let settled = try host.textFrames(atFrame: 2 * settledFrame)

        try #require(mid.textBox.height < settled.textBox.height, "the box animates")
        #expect(mid.label.size == settled.label.size)
      }

      /// Expects `text`'s box to animate and its lines' ink to keep to `edge` of the content box
      /// mid-animation and once settled.
      private func expectLines(
        of text: AppKitResizingText, keepTo edge: TextCases.AlignedEdge,
        sourceLocation: SourceLocation = #_sourceLocation
      ) throws {
        try #require(
          text.midAnimation.textBox.width != text.settled.textBox.width, "the box animates",
          sourceLocation: sourceLocation)
        for frame in [text.midAnimation, text.settled] {
          try edge.expect(ink: frame.ink, keepsTo: frame.content, sourceLocation: sourceLocation)
        }
      }

      /// AndroidX aligns a padded text inside its padding and clips it to its content box there
      /// (TextLayout.java:321-323, 339-361).
      @Test(arguments: BoxChange.allCases)
      func aPaddedSizeAnimatingTextIsAlignedAndClippedInItsContentBox(change: BoxChange) throws {
        let text = try AppKitResizingText.frames(
          of: Documents.textWithAHostWidth(alignment: .right, padding: Documents.textPadding),
          resizedTo: change.writtenTextWidth, padding: CGFloat(Documents.textPadding))
        let unpadded = try AppKitResizingText.frames(
          of: Documents.textWithAHostWidth(alignment: .right), resizedTo: change.writtenTextWidth)

        let padding = CGFloat(Documents.textPadding)
        #expect(text.settled.label.width == unpadded.settled.label.width - 2 * padding)
        for frame in [text.midAnimation, text.settled] {
          try TextCases.AlignedEdge.right.expect(ink: frame.ink, keepsTo: frame.content)
        }
        #expect(text.midAnimation.clip == text.midAnimation.content)
      }

      /// AndroidX keeps a right-aligned text's block at the right edge of a box growing around it
      /// and clips it to that box (TextLayout.java:339-361).
      @Test func aGrowingRightAlignedTextKeepsToTheRightEdgeOfItsAnimatedBox() throws {
        let text = try AppKitResizingText.frames(
          of: Documents.textWithAHostWidth(alignment: .right),
          resizedTo: Documents.widerTextBoxWidth)

        #expect(text.midAnimation.textBox.width < text.settled.textBox.width, "the box grows")
        let shift = text.midAnimation.label.maxX - text.settled.label.maxX
        let shownWidthShortfall = text.midAnimation.textBox.width - text.settled.textBox.width
        #expect(
          abs(shift - shownWidthShortfall) <= TextCases.floatRoundingTolerance, "shift \(shift)")
        let clip = try #require(text.midAnimation.clip, "the text clips to its animated box")
        #expect(clip == CGRect(origin: .zero, size: text.midAnimation.textBox.size))
      }

      /// AndroidX clips a text it paints as one run wider than its animated box even when its
      /// overflow is visible (TextLayout.java:368-378, CoreText.java:563-573).
      @Test func aSizeAnimatingVisibleOverflowTextClipsItsOneRunToItsAnimatedBox() throws {
        let text = try AppKitResizingText.frames(
          of: Documents.textWithAHostWidth(
            overflow: NativeSwiftTextOverflow.visible, maximumLines: 1),
          resizedTo: AppKitSizeAnimationHost.writtenBoxWidth)

        let clip = try #require(text.midAnimation.clip, "the run clips to the animated box")
        #expect(clip == CGRect(origin: .zero, size: text.midAnimation.textBox.size))
        #expect(text.settled.clip == nil, "a settled label clips to its own frame only")
      }

      /// AndroidX leaves a visible-overflow text it lays out as wrapping lines unclipped while its
      /// box animates (TextLayout.java:355-366, CoreText.java:549-560).
      @Test func aSizeAnimatingVisibleOverflowTextKeepsItsWrappedLinesUnclipped() throws {
        let text = try AppKitResizingText.frames(
          of: Documents.textWithAHostWidth(overflow: NativeSwiftTextOverflow.visible),
          resizedTo: AppKitSizeAnimationHost.writtenBoxWidth)

        #expect(text.midAnimation.textBox.width > text.settled.textBox.width, "the box animates")
        #expect(text.midAnimation.clip == nil)
      }

      /// AndroidX paints a one-line text as one run clipped to the box it animates through
      /// (TextLayout.java:368-378), so a shrinking box shows the run across all of its width.
      @Test func aShrinkingOneLineTextFillsItsAnimatedBox() throws {
        let text = try AppKitResizingText.frames(
          of: Documents.textWithAHostWidth(maximumLines: 1),
          resizedTo: AppKitSizeAnimationHost.writtenBoxWidth)

        #expect(text.midAnimation.textBox.width > text.settled.textBox.width, "the box shrinks")
        #expect(text.midAnimation.label.width >= text.midAnimation.textBox.width)
      }

      /// AndroidX lays a text out at no width as one run (TextLayout.java:532), so a box shrinking
      /// to no width clips it progressively instead of hiding it at once.
      @Test func aTextShrinkingToNoWidthStaysVisibleWhileItsBoxAnimates() throws {
        let text = try AppKitResizingText.frames(
          of: Documents.textWithAHostWidth(), resizedTo: Documents.noWidth)

        #expect(text.midAnimation.textBox.width > 0, "the box animates")
        #expect(text.midAnimation.label.height > 0)
        #expect(text.midAnimation.label.width >= text.midAnimation.textBox.width)
      }

      @Test(arguments: Documents.IntrinsicTextParent.allCases)
      func aRunThatFitsTheTextProposalClipsWhileItsIntrinsicBoxGrows(
        parent: Documents.IntrinsicTextParent
      ) throws {
        let host = try AppKitSizeAnimationHost(document: Documents.intrinsicWidthText(in: parent))
        defer { host.close() }

        #expect(
          host.session.setString(Documents.longerIntrinsicText, for: Documents.measuredTextName))
        try host.showFrame(Documents.textWidthWriteFrame)
        let mid = try host.textFrames(
          atFrame: Documents.textMidAnimationFrame, showing: Documents.longerIntrinsicText)
        let settled = try host.textFrames(
          atFrame: SizeAnimationFrameClock.settledFrame, showing: Documents.longerIntrinsicText)

        #expect(mid.textBox.width < settled.textBox.width, "the intrinsic box is still growing")
        #expect(mid.clip == CGRect(origin: .zero, size: mid.textBox.size))
      }

      @Test func aReusedAnimatingLabelMeasuresTheNewTextFontAndTargetWidth() throws {
        let host = try AppKitSizeAnimationHost(document: Documents.textWithAHostWidth())
        defer { host.close() }
        try host.showBoxWidth(Documents.noWidth, atFrame: Documents.textWidthWriteFrame)
        let original = try host.textFrames(atFrame: Documents.textMidAnimationFrame)
        let label = try #require(host.textLabel(showing: Documents.wrappingText))

        let textWithBreak = "Some\nwords"
        #expect(host.session.setString(textWithBreak, for: Documents.measuredTextName))
        let wrapped = try host.textFrames(
          atFrame: Documents.textMidAnimationFrame, showing: textWithBreak)
        #expect(host.textLabel(showing: textWithBreak) === label)
        #expect(wrapped.label.width < wrapped.textBox.width)

        #expect(host.session.setString(Documents.wrappingText, for: Documents.measuredTextName))
        let restored = try host.textFrames(atFrame: Documents.textMidAnimationFrame)
        #expect(restored.label.size == original.label.size)

        let largeFont: Float = 32
        #expect(host.session.setFloat(largeFont, for: Documents.measuredTextSizeName))
        let larger = try host.textFrames(atFrame: Documents.textMidAnimationFrame)
        #expect(larger.label.width > restored.label.width)
        #expect(larger.label.height > restored.label.height)

        let nextWidth = AppKitSizeAnimationHost.writtenBoxWidth
        try host.showBoxWidth(nextWidth, atFrame: Documents.textMidAnimationFrame)
        let next = try host.textFrames(atFrame: Documents.textMidAnimationFrame + 1)
        #expect(next.label.width < larger.label.width)
        #expect(next.textBox.width != CGFloat(nextWidth), "the box is still animating")
      }
    }
  }

  /// `Documents.textID` and the label showing `Documents.wrappingText`, as one frame shows them.
  private struct AppKitTextFrames {
    /// The text component's bounds in the conformance tree probe.
    let textBox: CGRect
    /// The text's content box in its own coordinates: its bounds inside its padding.
    let content: CGRect
    let label: CGRect
    /// The columns the label inks, in the text's coordinates; nil when it inks none.
    let ink: CGRect?
    /// The label's mask in the text's coordinates, or nil when it is unmasked.
    let clip: CGRect?
    /// Whether the label asked for a layer of its own rather than drawing into its parent's.
    let labelOwnsLayer: Bool
  }

  /// A size-animating text read mid-animation and once settled, after one width write.
  private struct AppKitResizingText {
    typealias Documents = NativeSizeAnimationTestDocuments

    let midAnimation: AppKitTextFrames
    let settled: AppKitTextFrames

    /// Opens `document` (its text `padding` inside its box) with its label in `hostDirection`,
    /// writes `width` on `textWidthWriteFrame`, and reads it mid-animation and once settled.
    @MainActor static func frames(
      of document: Data, resizedTo width: Float, padding: CGFloat = 0,
      showing shownText: String = Documents.wrappingText,
      hostDirection: NSUserInterfaceLayoutDirection = .leftToRight
    ) throws -> AppKitResizingText {
      let host = try AppKitSizeAnimationHost(document: document)
      defer { host.close() }
      // A view takes the app's direction when it is made; this one is made before the test runs.
      try #require(host.textLabel(showing: shownText)).userInterfaceLayoutDirection = hostDirection

      try host.showBoxWidth(width, atFrame: Documents.textWidthWriteFrame)
      let midAnimation = try host.textFrames(
        atFrame: Documents.textMidAnimationFrame, showing: shownText, padding: padding)
      let settled = try host.textFrames(
        atFrame: SizeAnimationFrameClock.settledFrame, showing: shownText, padding: padding)
      return AppKitResizingText(midAnimation: midAnimation, settled: settled)
    }
  }

  extension AppKitSizeAnimationHost {
    /// Shows 60 Hz frame `frame` and reads the text, `padding` inside its box, and its label there.
    fileprivate func textFrames(
      atFrame frame: Int, showing value: String = Documents.wrappingText, padding: CGFloat = 0
    ) throws -> AppKitTextFrames {
      try showFrame(frame)
      let label = try #require(textLabel(showing: value))
      let textBox = try bounds(of: Documents.textID)
      return AppKitTextFrames(
        textBox: textBox,
        content: CGRect(origin: .zero, size: textBox.size).insetBy(dx: padding, dy: padding),
        label: label.frame, ink: try Self.ink(of: label),
        clip: label.layer?.mask.map { label.convert($0.frame, to: label.superview) },
        labelOwnsLayer: label.wantsLayer)
    }

    /// The columns `label` inks, in its superview's coordinates; nil when it inks none.
    private static func ink(of label: NSTextField) throws -> CGRect? {
      guard let bitmap = label.bitmapImageRepForCachingDisplay(in: label.bounds) else { return nil }

      label.cacheDisplay(in: label.bounds, to: bitmap)
      let image = try #require(bitmap.cgImage)
      let ink = try DrawnInk.columns(size: label.bounds.size) { context in
        context.draw(image, in: CGRect(origin: .zero, size: label.bounds.size))
      }
      return ink?.offsetBy(dx: label.frame.minX, dy: label.frame.minY)
    }

    fileprivate func textLabel(showing value: String) -> NSTextField? {
      var pending: [NSView] = [view]
      while let next = pending.popLast() {
        if let label = next as? NSTextField, label.stringValue == value {
          return label
        }
        pending.append(contentsOf: next.subviews)
      }
      return nil
    }
  }
#endif
