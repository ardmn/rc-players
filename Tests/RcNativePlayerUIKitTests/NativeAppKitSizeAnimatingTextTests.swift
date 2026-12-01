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
      /// overflow is visible (TextLayout.java:368-378, CoreText.java:562-572).
      @Test func aSizeAnimatingVisibleOverflowTextClipsItsOneRunToItsAnimatedBox() throws {
        let text = try AppKitResizingText.frames(
          of: Documents.textWithAHostWidth(
            overflow: NativeSwiftTextOverflow.visible, maximumLines: 1),
          resizedTo: AppKitSizeAnimationHost.writtenBoxWidth)

        let clip = try #require(text.midAnimation.clip, "the run clips to the animated box")
        #expect(clip == CGRect(origin: .zero, size: text.midAnimation.textBox.size))
        #expect(text.settled.clip == nil, "a settled visible overflow stays unclipped")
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

      /// Wider than `Documents.initialMeasuredBoxWidth`, and still inside the document.
      private static let grownWidth = Float(sizeAnimationDocumentSize.width)
    }
  }

  /// `Documents.textID` and the label showing `Documents.wrappingText`, as one frame shows them.
  private struct AppKitTextFrames {
    /// The text component's bounds in the conformance tree probe.
    let textBox: CGRect
    let label: CGRect
    /// The label's mask in the text's coordinates, or nil when it is unmasked.
    let clip: CGRect?
    /// Whether the label asked for a layer of its own rather than drawing into its parent's.
    let labelOwnsLayer: Bool
  }

  /// A size-animating text read mid-animation and once settled, after one width write.
  private struct AppKitResizingText {
    let midAnimation: AppKitTextFrames
    let settled: AppKitTextFrames

    /// The frame the width is written on.
    private static let writeFrame = 1
    /// Two 60 Hz frames after `writeFrame`: inside the default 300 ms motion.
    private static let midAnimationFrame = 3

    /// Opens `document`, writes `width` to the float named `measuredBoxWidthName` on `writeFrame`,
    /// and reads the text on `midAnimationFrame` and on a settled frame.
    @MainActor static func frames(of document: Data, resizedTo width: Float) throws
      -> AppKitResizingText
    {
      let host = try AppKitSizeAnimationHost(document: document)
      defer { host.close() }

      try host.showBoxWidth(width, atFrame: writeFrame)
      let midAnimation = try host.textFrames(atFrame: midAnimationFrame)
      let settled = try host.textFrames(atFrame: AppKitFrameClock.settledFrame)
      return AppKitResizingText(midAnimation: midAnimation, settled: settled)
    }
  }

  extension AppKitSizeAnimationHost {
    /// Shows 60 Hz frame `frame` and reads the text and its label there.
    fileprivate func textFrames(atFrame frame: Int) throws -> AppKitTextFrames {
      try showFrame(frame)
      let label = try #require(wrappingTextLabel())
      return AppKitTextFrames(
        textBox: try bounds(of: Documents.textID), label: label.frame,
        clip: label.layer?.mask.map { label.convert($0.frame, to: label.superview) },
        labelOwnsLayer: label.wantsLayer)
    }

    /// The label showing `Documents.wrappingText`.
    private func wrappingTextLabel() -> NSTextField? {
      var pending: [NSView] = [view]
      while let next = pending.popLast() {
        if let label = next as? NSTextField, label.stringValue == Documents.wrappingText {
          return label
        }
        pending.append(contentsOf: next.subviews)
      }
      return nil
    }
  }
#endif
