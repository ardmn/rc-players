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
        #expect(abs(shift - centringShift) <= sizeAnimationBoundsTolerance, "shift \(shift)")
        let clip = try #require(text.midAnimation.clip, "the text clips to its animated box")
        #expect(clip == CGRect(origin: .zero, size: text.midAnimation.textBox.size))
        #expect(text.settled.clip == nil, "settled text clips to its label only")
      }

      /// Wrapped lines keep to their aligned edge of the box they animate through, by the alignment
      /// value alone (TextLayout.java:339-353@4cd983e99fe1).
      @Test(arguments: NativeSizeAnimatingTextTests.alignmentCases, BoxChange.allCases)
      func sizeAnimatingLinesKeepToTheirAlignedEdgeOfTheAnimatedBox(
        _ alignment: NativeSizeAnimatingTextTests.AlignmentCase, change: BoxChange
      ) throws {
        let text = try AppKitResizingText.frames(
          of: Documents.textWithAHostWidth(alignment: alignment.alignment),
          resizedTo: change.writtenWidth)

        try expectLines(of: text, keepTo: alignment.edge)
      }

      /// AndroidX picks the edge by the alignment value alone, not the text's direction
      /// (TextLayout.java:339-353@4cd983e99fe1): right-to-left lines keep to the same edge.
      @Test(arguments: NativeSizeAnimatingTextTests.alignmentCases)
      func rightToLeftSizeAnimatingLinesKeepToTheEdgeTheirAlignmentNames(
        _ alignment: NativeSizeAnimatingTextTests.AlignmentCase
      ) throws {
        let text = try AppKitResizingText.frames(
          of: Documents.textWithAHostWidth(
            alignment: alignment.alignment, text: Self.rightToLeftText),
          resizedTo: AppKitSizeAnimationHost.writtenBoxWidth, showing: Self.rightToLeftText)

        try expectLines(of: text, keepTo: alignment.edge)
      }

      /// Four Hebrew words, as `Documents.wrappingText` four Latin ones.
      private static let rightToLeftText = "שלום שלום שלום שלום"

      /// Expects `text`'s box to animate and its label to keep the same offset from `edge` of the
      /// content box mid-animation as once settled.
      private func expectLines(
        of text: AppKitResizingText, keepTo edge: NativeSizeAnimatingTextTests.AlignedEdge,
        sourceLocation: SourceLocation = #_sourceLocation
      ) throws {
        try #require(
          text.midAnimation.textBox.width != text.settled.textBox.width, "the box animates",
          sourceLocation: sourceLocation)
        let midAnimationOffset = edge.offset(
          of: text.midAnimation.label, from: text.midAnimation.content)
        let settledOffset = edge.offset(of: text.settled.label, from: text.settled.content)
        #expect(
          abs(midAnimationOffset - settledOffset) <= sizeAnimationBoundsTolerance,
          sourceLocation: sourceLocation)
      }

      /// AndroidX aligns a padded text inside its padding and clips it to its content box there
      /// (TextLayout.java:321-323, 339-361).
      @Test(arguments: BoxChange.allCases)
      func aPaddedSizeAnimatingTextIsAlignedAndClippedInItsContentBox(change: BoxChange) throws {
        let text = try AppKitResizingText.frames(
          of: Documents.textWithAHostWidth(alignment: .right, padding: Self.padding),
          resizedTo: change.writtenWidth, padding: CGFloat(Self.padding))
        let unpadded = try AppKitResizingText.frames(
          of: Documents.textWithAHostWidth(alignment: .right), resizedTo: change.writtenWidth)

        let midAnimation = text.midAnimation
        let padding = CGFloat(Self.padding)
        #expect(text.settled.label.width == unpadded.settled.label.width - 2 * padding)
        let rightEdgeOffset = midAnimation.label.maxX - midAnimation.content.maxX
        let settledRightEdgeOffset = text.settled.label.maxX - text.settled.content.maxX
        #expect(abs(rightEdgeOffset - settledRightEdgeOffset) <= sizeAnimationBoundsTolerance)
        #expect(midAnimation.clip == midAnimation.content)
      }

      /// The padding on every side of the padded text.
      private static let padding: Float = 7

      /// Whether the written width shrinks or grows the text's box.
      enum BoxChange: CaseIterable, Sendable {
        case shrinks
        case grows

        /// The width written to shrink or grow `Documents.initialMeasuredBoxWidth`.
        @MainActor var writtenWidth: Float {
          switch self {
          case .shrinks: AppKitSizeAnimationHost.writtenBoxWidth
          case .grows: Float(sizeAnimationDocumentSize.width)
          }
        }
      }

      /// AndroidX keeps a right-aligned text's block at the right edge of a box growing around it
      /// and clips it to that box (TextLayout.java:339-361).
      @Test func aGrowingRightAlignedTextKeepsToTheRightEdgeOfItsAnimatedBox() throws {
        let text = try AppKitResizingText.frames(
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

      /// Wider than `Documents.initialMeasuredBoxWidth`, and still inside the document.
      private static let grownWidth = Float(sizeAnimationDocumentSize.width)
    }
  }

  /// `Documents.textID` and the label showing `Documents.wrappingText`, as one frame shows them.
  private struct AppKitTextFrames {
    /// The text component's bounds in the conformance tree probe.
    let textBox: CGRect
    /// The text's content box in its own coordinates: its bounds inside its padding.
    let content: CGRect
    let label: CGRect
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

    /// Opens `document`, whose text has `padding` on every side, writes `width` to the float named
    /// `measuredBoxWidthName` on `textWidthWriteFrame`, and reads the label showing `shownText` on
    /// `textMidAnimationFrame` and once settled.
    @MainActor static func frames(
      of document: Data, resizedTo width: Float, padding: CGFloat = 0,
      showing shownText: String = Documents.wrappingText
    ) throws -> AppKitResizingText {
      let host = try AppKitSizeAnimationHost(document: document)
      defer { host.close() }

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
        label: label.frame,
        clip: label.layer?.mask.map { label.convert($0.frame, to: label.superview) },
        labelOwnsLayer: label.wantsLayer)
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
