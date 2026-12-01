#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Foundation
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  extension NativeAppKitSizeAnimationTests {
    /// Layout changes the AppKit host shows at once, without a size animation: captures, window
    /// resizes and visibility changes.
    @MainActor @Suite struct AtOnce {
      @Test func aCaptureAfterAClickAtAnotherSizeShowsTheCaptureSize() throws {
        let click = try NativeMacInputStep.click(
          at: Self.clickX, viewport: sizeAnimationDocumentSize)

        let frame = try NativeAppKitWindowController.renderFrame(
          data: NativeTestDocuments.fillingBox(), viewport: sizeAnimationResizedViewport,
          steps: [click], hostConditions: .activeAppWithMotion)

        #expect(
          try NativeSizeAnimationTree(frame.tree).bounds(of: NativeTestDocuments.boxID)
            == CGRect(origin: .zero, size: sizeAnimationResizedViewport))
      }

      @Test func aCaptureShowsTheSizeAClickSetWithoutAnimating() throws {
        let click = try NativeMacInputStep.click(
          at: Self.clickX, viewport: sizeAnimationDocumentSize)

        let frame = try NativeAppKitWindowController.renderFrame(
          data: Documents.boxAsWideAsTheTouch(), steps: [click],
          hostConditions: .activeAppWithMotion)

        #expect(
          try NativeSizeAnimationTree(frame.tree).bounds(of: NativeTestDocuments.boxID).width
            == Self.clickX)
      }

      /// A capture attaches no size animations, so the edge button's label row is laid out at its
      /// measured label's width, centred in the button (AndroidX RowLayout wraps its children and
      /// BoxLayout centres them).
      @Test func aCaptureLaysABoundSizeOutAtItsMeasuredWidth() throws {
        let edgeButton = try Data(
          contentsOf: Self.catalogCorpusDocument(Self.edgeButtonDocumentName))

        let frame = try NativeAppKitWindowController.renderFrame(
          data: edgeButton, timeSeconds: 0, hostConditions: .activeAppWithMotion)

        let tree = NativeSizeAnimationTree(frame.tree)
        let label = try tree.bounds(of: Self.edgeButtonLabelID)
        let labelRow = try tree.bounds(of: Self.edgeButtonLabelRowID)
        let button = try tree.bounds(of: Self.edgeButtonID)
        #expect(label.width > 0, "the label is measured")
        #expect(labelRow.width == label.width)
        #expect(labelRow.minX == (button.width - labelRow.width) / 2)
      }

      @Test func aWindowResizeLandsAtOnceOnTheAppKitViews() throws {
        let host = try AppKitSizeAnimationHost(document: NativeTestDocuments.fillingBox())
        defer { host.close() }
        // Laid out on a frame before the resize's: a first layout shows at once anyway.
        try host.showFrame(atSeconds: 0)

        host.view.frame = NSRect(origin: .zero, size: sizeAnimationResizedViewport)
        host.layOut()

        #expect(try host.boxBounds() == CGRect(origin: .zero, size: sizeAnimationResizedViewport))
        #expect(!host.requestsFrames)
      }

      /// A visibility change shows on the frame it happens on this player: a box shown again at
      /// another width shows that width at once, and a hidden box keeps the frame it had.
      @Test func aBoxShownAgainAtAnotherWidthShowsItAtOnce() throws {
        let host = try AppKitSizeAnimationHost(document: Documents.boxWithAHostWidthAndVisibility())
        defer { host.close() }
        let shownBounds = try host.boxBounds()
        let writtenWidth = AppKitSizeAnimationHost.writtenBoxWidth

        try host.showBoxVisibility(NativeSwiftVisibility.gone, atFrame: 1)
        let hiddenBounds = try host.boxBounds()
        host.writeBoxWidth(writtenWidth)
        try host.showBoxVisibility(NativeSwiftVisibility.visible, atFrame: 2)

        #expect(hiddenBounds == shownBounds)
        #expect(try host.boxBounds().width == CGFloat(writtenWidth))
        #expect(!host.requestsFrames)
      }

      typealias Documents = NativeSizeAnimationTestDocuments

      /// Where the click tests click, inside the oracle documents' 100 x 100: any point but 0.
      private static let clickX: CGFloat = 60

      /// A catalog-corpus edge button whose label row's width is measured (a bound size).
      private static let edgeButtonDocumentName = "edgebutton__ideal__default__compact.rc"
      /// The edge button's ids as that document's generator numbers them: its label text, the row
      /// wrapping it, and the button box the row is centred in.
      private static let edgeButtonLabelID = -9
      private static let edgeButtonLabelRowID = -7
      private static let edgeButtonID = -5

      /// `name` in the repository's catalog corpus (`scripts/rc-catalog-corpus/corpus`).
      private static func catalogCorpusDocument(_ name: String) -> URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
          .deletingLastPathComponent().appendingPathComponent("scripts/rc-catalog-corpus/corpus")
          .appendingPathComponent(name)
      }
    }
  }
#endif
