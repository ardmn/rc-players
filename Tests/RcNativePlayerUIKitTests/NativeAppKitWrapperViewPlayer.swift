#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerCore
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerUIKit

  /// One player in the shared window.
  @MainActor final class WrapperPlayer {
    private final class Log { var events: [String] = [] }

    /// Points between presses: half the side of the smallest button.
    static let fineGridStep = 10

    let view: NSView
    var window: NSWindow? { view.window }
    let document: WrapperDocument
    private let log = Log()
    /// Points between the presses of `observe`.
    let gridStep: Int

    var events: [String] { log.events }

    /// Lays out first at `openedAt`, by default the document's own side.
    init(
      _ document: WrapperDocument, gridStep: Int = WrapperPlayer.fineGridStep,
      openedAt size: CGSize? = nil
    ) throws {
      self.document = document
      self.gridStep = gridStep
      let log = log
      view = try autoreleasepool {
        try NativeAppKitWindowController.makeView(
          data: document.wireData, inputs: NativeSwiftInputConfiguration(editable: true),
          onEvent: { log.events.append(String(describing: $0)) })
      }
      try #require(WrapperWindow.containerOfRunningCase).addSubview(view)
      if let size {
        view.frame = NSRect(origin: .zero, size: size)
        layout()
      } else {
        resize(WrapperDocument.side)
      }
    }

    func resize(_ side: Int) {
      view.frame = NSRect(x: 0, y: 0, width: side, height: side)
      layout()
    }

    /// Drains its own pool: nothing else does while main-actor tests wait their turn.
    func layout() {
      autoreleasepool {
        view.needsLayout = true
        view.layoutSubtreeIfNeeded()
      }
    }

    /// How many views in the player stand for the component `componentID`.
    func viewCount(of componentID: Int) -> Int {
      let identifier = nativeComponentAccessibilityIdentifier(componentID: componentID)
      func count(in parent: NSView) -> Int {
        parent.subviews.reduce(parent.accessibilityIdentifier() == identifier ? 1 : 0) {
          $0 + count(in: $1)
        }
      }
      return count(in: view)
    }

    /// The newest tree, above the one a `StateLayout` fades out.
    var newestTree: NSView { view.subviews.last ?? view }

    var isFading: Bool { view.subviews.count > 1 }

    /// Returns once the tree that fades out is gone.
    func settle() async throws {
      try await waitUntil("the old tree is removed") {
        layout()
        return !isFading
      }
    }

    /// The frame of the component's view in the player's coordinates, rounded to half points.
    func frame(of componentID: Int) -> CGRect? {
      guard let component = newestTree.componentView(withID: componentID),
        !component.isHiddenOrHasHiddenAncestor
      else { return nil }

      let frame = component.convert(component.bounds, to: view)
      let halves = { (coordinate: CGFloat) in (coordinate * 2).rounded() / 2 }
      return CGRect(
        x: halves(frame.minX), y: halves(frame.minY), width: halves(frame.width),
        height: halves(frame.height))
    }

    func bitmap() throws -> NSBitmapImageRep {
      let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
      view.cacheDisplay(in: view.bounds, to: bitmap)
      return bitmap
    }

    func picture() throws -> WrapperPicture {
      try autoreleasepool {
        try WrapperPicture(try #require(try bitmap().cgImage), pointsWide: view.bounds.width)
      }
    }

  }
#endif
