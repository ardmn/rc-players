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
      #expect(abs(shift - centringShift) <= sizeAnimationBoundsTolerance, "shift \(shift)")
      let clip = try #require(text.midAnimation.clip, "the text clips to its animated box")
      #expect(clip == CGRect(origin: .zero, size: text.midAnimation.textBox.size))
      #expect(text.settled.clip == nil, "settled text clips to its label only")
    }

    /// AndroidX keeps a right-aligned text's block at the right edge of a box growing around it
    /// and clips it to that box (TextLayout.java:339-361).
    @Test func aGrowingRightAlignedTextKeepsToTheRightEdgeOfItsAnimatedBox() async throws {
      let text = try await UIKitResizingText.frames(
        of: Documents.textWithAHostWidth(alignment: .right), resizedTo: Self.grownWidth)

      #expect(text.midAnimation.textBox.width < text.settled.textBox.width, "the box grows")
      let shift = text.midAnimation.label.maxX - text.settled.label.maxX
      let shownWidthShortfall = text.midAnimation.textBox.width - text.settled.textBox.width
      #expect(abs(shift - shownWidthShortfall) <= sizeAnimationBoundsTolerance, "shift \(shift)")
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

    /// Wider than `Documents.initialMeasuredBoxWidth`, and still inside the document.
    private static let grownWidth = Float(sizeAnimationDocumentSize.width)
  }

  /// `Documents.textID` and its label, as one frame shows them.
  private struct UIKitTextFrames {
    /// The text component view's frame.
    let textBox: CGRect
    let label: CGRect
    /// The label's mask in the text's coordinates, or nil when it is unmasked.
    let clip: CGRect?
  }

  /// A size-animating text read mid-animation and once settled, after one width write.
  private struct UIKitResizingText {
    typealias Documents = NativeSizeAnimationTestDocuments

    let midAnimation: UIKitTextFrames
    let settled: UIKitTextFrames

    /// Opens `document` without a window, writes `width` to the float named
    /// `measuredBoxWidthName`, renders `textWidthWriteFrame`, and reads the text on
    /// `textMidAnimationFrame` and once settled.
    @MainActor static func frames(of document: Data, resizedTo width: Float) async throws
      -> UIKitResizingText
    {
      let player = try await RemoteComposeNativePlayerView.openedWithoutAWindow(
        documentBytes: document)

      try await player.writeHostValue(width, named: Documents.measuredBoxWidthName)
      try await player.renderSixtyHertzFrame(Documents.textWidthWriteFrame)
      let midAnimation = try await player.textFrames(atFrame: Documents.textMidAnimationFrame)
      let settled = try await player.textFrames(atFrame: SizeAnimationFrameClock.settledFrame)
      return UIKitResizingText(midAnimation: midAnimation, settled: settled)
    }
  }

  extension RemoteComposeNativePlayerView {
    /// Renders 60 Hz frame `frame` and reads `Documents.textID` and its label there.
    fileprivate func textFrames(atFrame frame: Int) async throws -> UIKitTextFrames {
      try await renderSixtyHertzFrame(frame)
      let text = try #require(componentView(showing: NativeSizeAnimationTestDocuments.textID))
      let label = try #require(text.subviews.lazy.compactMap { $0 as? NativeTextLabel }.first)
      return UIKitTextFrames(
        textBox: text.frame, label: label.frame,
        clip: label.layer.mask.map { label.convert($0.frame, to: text) })
    }
  }
#endif
