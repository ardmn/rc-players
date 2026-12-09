#if canImport(UIKit)
  import Foundation
  import RcNativePlayerCore
  import RcNativePlayerTestDocuments
  import Testing
  import UIKit

  @testable import RcNativePlayerUIKit

  /// AndroidX lays a size-animating text's lines out in its target size and paints them aligned in
  /// and clipped to the box it animates through; the UIKit labels do the same, as on AppKit.
  @MainActor @Suite struct NativeUIKitSizeAnimatingTextTests {
    typealias Documents = NativeSizeAnimationTestDocuments
    typealias TextCases = NativeSizeAnimatingTextTests
    typealias BoxChange = NativeSizeAnimatingTextTests.BoxChange

    /// An autosized `CoreText` is measured as lines (CoreText.java:718-756), so the UIKit style
    /// treats autosize as a property that forces lines, as AppKit's does.
    @Test func anAutosizedTextStyleForcesLineLayout() {
      // Any font-size range; a normal weight and no font family, as the document's defaults.
      let autosize = NativeSwiftTextAutosize(minimumFontSize: 8, maximumFontSize: 18)
      let normalWeight: Float = 400
      let noFontFamily = -1
      let autosized = NativeSwiftTextSnapshot(
        value: "", colorARGB: 0, size: autosize.maximumFontSize, style: NativeSwiftFontStyle.normal,
        weight: normalWeight, familyID: noFontFamily,
        alignment: .left, overflow: NativeSwiftTextOverflow.clip, maximumLines: Int.max,
        autosize: autosize)

      #expect(NativeTextStyle(swiftSnapshot: autosized).hasLineLayoutProperty)
      #expect(!NativeTextStyle.default.hasLineLayoutProperty)
    }

    /// AndroidX lays a text's lines out in its target size (TextLayout.java:520-540) and animates
    /// only the box painted around them, so its lines do not reflow mid-animation.
    @Test func aSizeAnimatingTextBreaksItsLinesAtTheTargetWidth() async throws {
      let text = try await UIKitResizingText.frames(
        of: Documents.textWithAHostWidth(), resizedTo: UIKitSizeAnimation.otherWrittenWidth)

      #expect(text.midAnimation.textBox.width > text.settled.textBox.width, "the box animates")
      #expect(text.midAnimation.label.size == text.settled.label.size)
    }

    /// AndroidX aligns a size-animating text's lines in the box it is animating through and clips
    /// them to it (TextLayout.java:339-367, CoreText.java:533-567).
    @Test func aSizeAnimatingTextIsAlignedAndClippedInItsAnimatedBox() async throws {
      let text = try await UIKitResizingText.frames(
        of: Documents.textWithAHostWidth(alignment: .center),
        resizedTo: UIKitSizeAnimation.otherWrittenWidth)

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
    ) async throws {
      let text = try await UIKitResizingText.frames(
        of: Documents.textWithAHostWidth(alignment: alignment.alignment),
        resizedTo: change.writtenTextWidth)

      try expectLines(of: text, keepTo: alignment.edge)
    }

    /// AndroidX picks the edge by the alignment value alone, not the text's direction
    /// (TextLayout.java:339-353@ef999e6c39ee): right-to-left lines keep to the same edge.
    @Test(arguments: TextCases.alignmentCases, BoxChange.allCases)
    func rightToLeftSizeAnimatingLinesKeepToTheEdgeTheirAlignmentNames(
      _ alignment: TextCases.AlignmentCase, change: BoxChange
    ) async throws {
      let text = try await UIKitResizingText.frames(
        of: Documents.textWithAHostWidth(
          alignment: alignment.alignment, text: Documents.rightToLeftWrappingText),
        resizedTo: change.writtenTextWidth)

      try expectLines(of: text, keepTo: alignment.edge)
    }

    /// Under a right-to-left host, left, centre and right still name the edge AndroidX aligns the
    /// lines to (TextLayout.java:339-353@ef999e6c39ee).
    @Test(arguments: TextCases.physicalAlignmentCases, BoxChange.allCases)
    func rightToLeftHostKeepsLinesToThePhysicalEdgeTheirAlignmentNames(
      _ alignment: TextCases.AlignmentCase, change: BoxChange
    ) async throws {
      let text = try await UIKitResizingText.frames(
        of: Documents.textWithAHostWidth(
          alignment: alignment.alignment, text: Documents.rightToLeftWrappingText),
        resizedTo: change.writtenTextWidth, hostDirection: .forceRightToLeft)

      try expectLines(of: text, keepTo: alignment.edge)
    }

    /// AndroidX draws a one run at `px` 0 for start and `contentW - mTextW` for end whatever the
    /// direction (TextLayout.java:339-353@ef999e6c39ee), so under a right-to-left host too.
    @Test(arguments: TextCases.alignmentCases.filter { [.start, .end].contains($0.alignment) })
    func aRightToLeftOneRunKeepsToTheEdgeItsStartOrEndAlignmentNames(
      _ alignment: TextCases.AlignmentCase
    ) async throws {
      let text = try await UIKitResizingText.frames(
        of: Documents.textWithAHostWidth(
          alignment: alignment.alignment, maximumLines: 1, text: Documents.rightToLeftWord),
        resizedTo: Documents.widerTextBoxWidth, hostDirection: .forceRightToLeft)

      try #require(text.midAnimation.textBox.width != text.settled.textBox.width, "it animates")
      try alignment.edge.expect(ink: text.midAnimation.ink, keepsTo: text.midAnimation.content)
    }

    /// AndroidX keeps a text's laid-out lines while its box shrinks and only clips them to the
    /// height it shows (TextLayout.java:355-366@eea249910d72), so they stay visible mid-animation.
    @Test func linesShrinkingToNoHeightStayVisibleInTheirAnimatedBox() async throws {
      let player = try await RemoteComposeNativePlayerView.openedWithoutAWindow(
        documentBytes: Documents.textWithAHostHeight())
      try await player.writeHostValue(Documents.noHeight, named: Documents.boxHeightName)
      try await player.renderSixtyHertzFrame(Documents.textWidthWriteFrame)

      let mid = try await player.textFrames(atFrame: Documents.textMidAnimationFrame)

      try #require(mid.textBox.height > 0, "the box animates")
      #expect(mid.ink != nil, "label \(mid.label)")
      #expect(mid.clip == CGRect(origin: .zero, size: mid.textBox.size))
    }

    /// AndroidX lays lines out once for the box they settle in (TextLayout.java:520-540), so
    /// lines whose box grows taller keep the height they settle at while it animates.
    @Test func linesGrowingFromNoHeightKeepTheirSettledHeight() async throws {
      let player = try await RemoteComposeNativePlayerView.openedWithoutAWindow(
        documentBytes: Documents.textWithAHostHeight())
      try await player.writeHostValue(Documents.noHeight, named: Documents.boxHeightName)
      try await player.renderSixtyHertzFrame(Documents.textWidthWriteFrame)
      let settledFrame = SizeAnimationFrameClock.settledFrame
      try await player.renderSixtyHertzFrame(settledFrame)
      try await player.writeHostValue(Documents.textBoxHeight, named: Documents.boxHeightName)
      try await player.renderSixtyHertzFrame(settledFrame + Documents.textWidthWriteFrame)

      let mid = try await player.textFrames(atFrame: settledFrame + Documents.textMidAnimationFrame)
      let settled = try await player.textFrames(atFrame: 2 * settledFrame)

      try #require(mid.textBox.height < settled.textBox.height, "the box animates")
      #expect(mid.label.size == settled.label.size)
    }

    /// Expects `text`'s box to animate and its lines' ink to keep to `edge` of the content box
    /// mid-animation and once settled.
    private func expectLines(
      of text: UIKitResizingText, keepTo edge: TextCases.AlignedEdge,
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
    func aPaddedSizeAnimatingTextIsAlignedAndClippedInItsContentBox(change: BoxChange)
      async throws
    {
      let padding = CGFloat(Documents.textPadding)
      let text = try await UIKitResizingText.frames(
        of: Documents.textWithAHostWidth(alignment: .right, padding: Documents.textPadding),
        resizedTo: change.writtenTextWidth, padding: padding)
      let unpadded = try await UIKitResizingText.frames(
        of: Documents.textWithAHostWidth(alignment: .right), resizedTo: change.writtenTextWidth)

      withKnownIssue("UIKit lays a text out across its padding: tracked separately") {
        #expect(text.settled.label.width == unpadded.settled.label.width - 2 * padding)
        for frame in [text.midAnimation, text.settled] {
          try TextCases.AlignedEdge.right.expect(ink: frame.ink, keepsTo: frame.content)
        }
        #expect(text.midAnimation.clip == text.midAnimation.content)
      }
    }

    /// AndroidX keeps a right-aligned text's block at the right edge of a box growing around it
    /// and clips it to that box (TextLayout.java:339-361).
    @Test func aGrowingRightAlignedTextKeepsToTheRightEdgeOfItsAnimatedBox() async throws {
      let text = try await UIKitResizingText.frames(
        of: Documents.textWithAHostWidth(alignment: .right), resizedTo: Documents.widerTextBoxWidth)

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
    @Test func aSizeAnimatingVisibleOverflowTextClipsItsOneRunToItsAnimatedBox() async throws {
      let text = try await UIKitResizingText.frames(
        of: Documents.textWithAHostWidth(
          overflow: NativeSwiftTextOverflow.visible, maximumLines: 1),
        resizedTo: UIKitSizeAnimation.otherWrittenWidth)

      let clip = try #require(text.midAnimation.clip, "the run clips to the animated box")
      #expect(clip == CGRect(origin: .zero, size: text.midAnimation.textBox.size))
      #expect(text.settled.clip == nil, "a settled label clips to its own frame only")
    }

    /// AndroidX leaves a visible-overflow text it lays out as wrapping lines unclipped while its
    /// box animates (TextLayout.java:355-366, CoreText.java:549-560).
    @Test func aSizeAnimatingVisibleOverflowTextKeepsItsWrappedLinesUnclipped() async throws {
      let text = try await UIKitResizingText.frames(
        of: Documents.textWithAHostWidth(overflow: NativeSwiftTextOverflow.visible),
        resizedTo: UIKitSizeAnimation.otherWrittenWidth)

      #expect(text.midAnimation.textBox.width > text.settled.textBox.width, "the box animates")
      #expect(text.midAnimation.clip == nil)
    }

    /// AndroidX paints a one-line text as one run clipped to the box it animates through
    /// (TextLayout.java:368-378), so a shrinking box shows the run across all of its width.
    @Test func aShrinkingOneLineTextFillsItsAnimatedBox() async throws {
      let text = try await UIKitResizingText.frames(
        of: Documents.textWithAHostWidth(maximumLines: 1),
        resizedTo: UIKitSizeAnimation.otherWrittenWidth)

      #expect(text.midAnimation.textBox.width > text.settled.textBox.width, "the box shrinks")
      #expect(text.midAnimation.label.width >= text.midAnimation.textBox.width)
    }

    /// AndroidX lays a text out at no width as one run (TextLayout.java:532), so a box shrinking
    /// to no width clips it progressively instead of hiding it at once.
    @Test func aTextShrinkingToNoWidthStaysVisibleWhileItsBoxAnimates() async throws {
      let text = try await UIKitResizingText.frames(
        of: Documents.textWithAHostWidth(), resizedTo: Documents.noWidth)

      #expect(text.midAnimation.textBox.width > 0, "the box animates")
      #expect(text.midAnimation.label.height > 0)
      #expect(text.midAnimation.label.width >= text.midAnimation.textBox.width)
    }

    @Test(arguments: Documents.IntrinsicTextParent.allCases)
    func aRunThatFitsTheTextProposalClipsWhileItsIntrinsicBoxGrows(
      parent: Documents.IntrinsicTextParent
    ) async throws {
      let player = try await RemoteComposeNativePlayerView.openedWithoutAWindow(
        documentBytes: Documents.intrinsicWidthText(in: parent))

      #expect(
        await player.setString(Documents.longerIntrinsicText, for: Documents.measuredTextName))
      try await player.renderSixtyHertzFrame(Documents.textWidthWriteFrame)
      let mid = try await player.textFrames(atFrame: Documents.textMidAnimationFrame)
      let settled = try await player.textFrames(atFrame: SizeAnimationFrameClock.settledFrame)

      #expect(mid.textBox.width < settled.textBox.width, "the intrinsic box is still growing")
      #expect(mid.clip == CGRect(origin: .zero, size: mid.textBox.size))
    }
  }

  /// `Documents.textID` and its label, as one frame shows them.
  private struct UIKitTextFrames {
    /// The text component view's frame.
    let textBox: CGRect
    /// The text's content box in its own coordinates: its bounds inside its padding.
    let content: CGRect
    let label: CGRect
    /// The columns the label inks, in the text's coordinates; nil when it inks none.
    let ink: CGRect?
    /// The label's mask in the text's coordinates, or nil when it is unmasked.
    let clip: CGRect?
  }

  /// A size-animating text read mid-animation and once settled, after one width write.
  private struct UIKitResizingText {
    typealias Documents = NativeSizeAnimationTestDocuments

    let midAnimation: UIKitTextFrames
    let settled: UIKitTextFrames

    /// Opens `document` (its text `padding` inside its box) without a window in `hostDirection`,
    /// writes `width` on `textWidthWriteFrame`, and reads it mid-animation and once settled.
    @MainActor static func frames(
      of document: Data, resizedTo width: Float, padding: CGFloat = 0,
      hostDirection: UISemanticContentAttribute = .unspecified
    ) async throws -> UIKitResizingText {
      let player = try await RemoteComposeNativePlayerView.openedWithoutAWindow(
        documentBytes: document)
      try player.shownDocumentView().semanticContentAttribute = hostDirection
      player.layoutIfNeeded()

      try await player.writeHostValue(width, named: Documents.measuredBoxWidthName)
      try await player.renderSixtyHertzFrame(Documents.textWidthWriteFrame)
      let midAnimation = try await player.textFrames(
        atFrame: Documents.textMidAnimationFrame, padding: padding)
      let settled = try await player.textFrames(
        atFrame: SizeAnimationFrameClock.settledFrame, padding: padding)
      return UIKitResizingText(midAnimation: midAnimation, settled: settled)
    }
  }

  extension RemoteComposeNativePlayerView {
    /// Renders 60 Hz frame `frame` and reads `Documents.textID`, `padding` inside its box, and its
    /// label there.
    fileprivate func textFrames(atFrame frame: Int, padding: CGFloat = 0) async throws
      -> UIKitTextFrames
    {
      try await renderSixtyHertzFrame(frame)
      let text = try #require(componentView(showing: NativeSizeAnimationTestDocuments.textID))
      let label = try #require(text.subviews.lazy.compactMap { $0 as? NativeTextLabel }.first)
      return UIKitTextFrames(
        textBox: text.frame,
        content: CGRect(origin: .zero, size: text.frame.size).insetBy(dx: padding, dy: padding),
        label: label.frame, ink: try Self.ink(of: label),
        clip: label.layer.mask.map { label.convert($0.frame, to: text) })
    }

    /// The columns `label` inks, in its superview's coordinates; nil when it inks none.
    private static func ink(of label: NativeTextLabel) throws -> CGRect? {
      let ink = try DrawnInk.columns(size: label.bounds.size) { context in
        UIGraphicsPushContext(context)
        label.drawText(in: label.bounds)
        UIGraphicsPopContext()
      }
      return ink?.offsetBy(dx: label.frame.minX, dy: label.frame.minY)
    }
  }
#endif
