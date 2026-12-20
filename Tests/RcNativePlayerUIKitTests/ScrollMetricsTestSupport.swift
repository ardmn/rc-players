import CoreGraphics
import Foundation
import RcNativePlayerCore
import Testing

@testable import RcNativePlayerUIKit

#if canImport(UIKit)
  import RcNativePlayerTestDocuments
  import UIKit
#endif

/// What a scroll position reads, in points: its offset, how far it may travel, and its content's
/// length.
struct ScrollReadout: Decodable, Equatable {
  let offset: Float
  let maximumOffset: Float
  let contentLength: Float
}

/// The scroll-metrics fixtures (`renders/swift-creation/ScrollMetrics.swift.txt`) and the Kotlin
/// player's readouts of them at rest and after a paged release (`RcScrollMetricsReferenceTest`).
enum ScrollMetricsDocument: String, CaseIterable {
  /// Four 240-point pages in a 240-point horizontal pager.
  case paged = "scroll-metrics-paged"
  /// Twelve rows in a vertical list below its readouts.
  case list = "scroll-metrics-list"

  /// The paged fixture's pages: each as wide as its viewport, which is the document's width.
  static let pageCount = 4
  static var pageWidth: Float {
    get throws { Float(try paged.size.width) }
  }
  /// A page's width in pixels, as the document's variables hold it.
  static var pagePixels: Float {
    get throws { try pageWidth * pixelsPerPoint }
  }

  /// The fixtures are written at `displayScale: 2`, so a variable holds two pixels per point.
  static let pixelsPerPoint: Float = 2
  /// One MiB: a size limit far above every fixture's, for opening one directly in an engine.
  static let maximumDocumentBytes = 1_048_576

  /// The size the document declares, in points; its header holds pixels.
  var size: CGSize {
    get throws {
      let opened = try NativeSwiftDocumentSession.open(data: encodedBytes).snapshot()
      return CGSize(
        width: CGFloat(points(Float(opened.width))), height: CGFloat(points(Float(opened.height))))
    }
  }

  /// The fixture's encoded `.rc` bytes.
  var encodedBytes: Data {
    get throws { try NativeTestFixtures.data("\(rawValue).rc") }
  }

  /// The Kotlin player's readout of this document at rest.
  var kotlinReadout: ScrollReadout {
    get throws {
      let recorded = try Self.kotlinRecording()
      switch self {
      case .paged: return recorded.paged.rest
      case .list: return recorded.list.rest
      }
    }
  }

  /// The Kotlin player's readouts of the paged document once a drag released at rest has settled.
  static var kotlinPagedReleases: KotlinRecording.PagedStates {
    get throws { try kotlinRecording().paged }
  }

  /// The drag the Kotlin reference test replays on the paged document.
  static var kotlinPagedDrag: KotlinRecording.PagedDrag {
    get throws { try kotlinRecording().pagedDrag }
  }

  private static func kotlinRecording() throws -> KotlinRecording {
    try JSONDecoder().decode(
      KotlinRecording.self, from: NativeTestFixtures.data("scroll-metrics.expected.json"))
  }

  /// `scroll-metrics.expected.json`: each document's readouts by state.
  struct KotlinRecording: Decodable {
    struct States: Decodable { let rest: ScrollReadout }
    struct PagedStates: Decodable {
      let rest: ScrollReadout
      /// Released at rest 0.6 and 0.4 of a page along.
      let releasedPastHalfAPage: ScrollReadout
      let releasedShortOfHalfAPage: ScrollReadout
    }
    /// The drag's start in document pixels, and its release points as shares of a page.
    struct PagedDrag: Decodable {
      let startX: CGFloat
      let y: CGFloat
      let pastHalfAPage: CGFloat
      let shortOfHalfAPage: CGFloat
    }
    let pagedDrag: PagedDrag
    let paged: PagedStates
    let list: States
  }
}

/// `pixels` of a document's variable in points.
func points(_ pixels: Float) -> Float { pixels / ScrollMetricsDocument.pixelsPerPoint }
func points(_ pixels: CGFloat) -> Float { points(Float(pixels)) }

/// The first component in `node`'s subtree that scrolls, depth first.
func firstScroll(in node: NativeSwiftNodeSnapshot) -> NativeSwiftNodeSnapshot? {
  node.scrollDirection != nil ? node : node.children.lazy.compactMap(firstScroll).first
}

#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  /// Renders a document through the AppKit player offscreen and reads its scroll's variables.
  @MainActor enum AppKitScrollProbe {
    /// The readout after the document is laid out at the size it declares.
    static func readout(of document: ScrollMetricsDocument) throws -> ScrollReadout {
      try readout(of: document, steps: [], timeSeconds: 0, viewport: nil)
    }

    /// The readout after the document is laid out at the size it declares and then, in the same
    /// session, `pixels` wider (narrower when negative).
    static func readout(
      of document: ScrollMetricsDocument, relaidOutWiderBy pixels: CGFloat
    ) throws -> ScrollReadout {
      let opened = try NativeSwiftDocumentSession.open(data: document.encodedBytes).snapshot()
      let declared = CGSize(width: CGFloat(opened.width), height: CGFloat(opened.height))
      let changed = CGSize(width: declared.width + pixels, height: declared.height)
      // A tap below the scroll does nothing but carry the viewport it is dispatched in.
      let belowTheScroll = CGPoint(x: 100, y: 300)
      return try readout(
        of: document,
        steps: [
          viewportStep(at: belowTheScroll, seconds: 0, viewport: declared),
          viewportStep(at: belowTheScroll, seconds: 0.1, viewport: changed),
        ],
        timeSeconds: 0.1, viewport: changed)
    }

    /// Where a drag across the paged scroll starts, in document pixels: near its trailing edge, so
    /// a drag of most of a page stays inside it. The Kotlin test's `pagedDrag`, checked for drift.
    static let dragStart = CGPoint(x: 460, y: 100)
    /// When a replayed drag moves and lets go, in seconds: any two instants after the touch down.
    static let draggedAt: TimeInterval = 0.1
    static let releasedAt: TimeInterval = 0.2

    /// The paged document's readout `observedAfter` seconds after a drag `pixels` towards its end,
    /// released at rest, followed by `later` steps.
    static func readout(
      ofPagedAfterDragging pixels: CGFloat, observedAfter seconds: TimeInterval,
      later: [[String: Any]] = []
    ) throws -> ScrollReadout {
      let releaseX = dragStart.x - pixels
      let steps =
        [
          touchStep(.touchDown, x: dragStart.x, at: 0),
          touchStep(.touchDrag, x: releaseX, at: draggedAt),
          touchStep(.touchUp, x: releaseX, at: releasedAt),
        ] + later
      return try readout(
        of: .paged, steps: steps, timeSeconds: releasedAt + seconds, viewport: nil)
    }

    /// A replay step of `kind` at rest at (`x`, `y`), by default on the drag's line.
    static func touchStep(
      _ kind: NativeMacInputStep.Kind, x: CGFloat, y: CGFloat = dragStart.y,
      at seconds: TimeInterval
    ) -> [String: Any] {
      ["kind": kind.rawValue, "x": x, "y": y, "at": seconds]
    }

    private static func readout(
      of document: ScrollMetricsDocument, steps: [[String: Any]], timeSeconds: TimeInterval,
      viewport: CGSize?
    ) throws -> ScrollReadout {
      let scroll = try #require(
        firstScroll(
          in: try NativeSwiftDocumentSession.open(data: document.encodedBytes).snapshot().root))
      let positionID = try #require(scroll.scrollPositionID)
      let maxID = try #require(scroll.scrollMaxID)
      let notchMaxID = try #require(scroll.scrollNotchMaxID)
      let frame = try NativeAppKitWindowController.renderFrame(
        data: document.encodedBytes, timeSeconds: timeSeconds, viewport: viewport,
        executionLimits: .init(),
        values: NativeMacValueRequest(
          floats: [positionID, maxID, notchMaxID].map(String.init)),
        steps: try JSONDecoder().decode(
          [NativeMacInputStep].self, from: JSONSerialization.data(withJSONObject: steps)))
      let floats = try #require(frame.values?["floats"] as? [String: Any])
      // A variable nothing wrote reports a plain zero, as the corpus's probes expect.
      func pointsAt(_ id: Int) throws -> Float {
        points(try #require((floats[String(id)] as? NSNumber)?.floatValue))
      }
      return ScrollReadout(
        offset: try pointsAt(positionID), maximumOffset: try pointsAt(maxID),
        contentLength: try pointsAt(notchMaxID))
    }

    /// A replay step that lifts a finger at `point` in a window of `viewport`.
    private static func viewportStep(
      at point: CGPoint, seconds: TimeInterval, viewport: CGSize
    ) -> [String: Any] {
      [
        "kind": "touch_up", "x": point.x, "y": point.y, "at": seconds,
        "width": viewport.width, "height": viewport.height,
      ]
    }
  }
#endif

#if canImport(UIKit)
  /// A UIKit player view of a document that records every scroll layout it hands its live session.
  @MainActor final class UIKitScrollLayoutRecorder {
    /// How long a step may take: a cold simulator can take this long to open a document.
    private static let patience: TimeInterval = 60
    private(set) var handedLayouts: [[Int: NativeSwiftScrollMeasurement]] = []
    /// How many scroll layout inputs the session applied; consecutive layouts are one input.
    private(set) var appliedScrollLayoutInputs = 0
    /// How many frames the player judged for installing; each reports its diagnostics once.
    private(set) var reportedDiagnostics = 0
    /// How many frames the player has installed.
    var installedFrames: Int { view.installedFrameCount }
    private var errors: [RemoteComposeNativePlayerError] = []
    private let view: RemoteComposeNativePlayerView

    private let document: ScrollMetricsDocument

    init(_ document: ScrollMetricsDocument) throws {
      self.document = document
      view = RemoteComposeNativePlayerView(
        data: try document.encodedBytes, resourceResolver: nil, onError: { _ in })
      view.onError = { [weak self] in self?.errors.append($0) }
      view.onInputApplied = { [weak self] input in
        if case .scrollLayout(let handOff) = input {
          self?.handedLayouts.append(handOff.measurements)
          self?.appliedScrollLayoutInputs += 1
        }
      }
      view.onDiagnostics = { [weak self] _ in self?.reportedDiagnostics += 1 }
    }

    /// Whether the player is reopening the document from its bytes.
    var isReopening: Bool { view.isOpeningDocument }

    /// Opens the document and lays it out until its scroll layout is queued, without giving the
    /// player a turn; `wrappingContent` lays it out with wrap-content sizing.
    func openAndQueueTheScrollLayout(wrappingContent: Bool = false) async throws {
      if wrappingContent { view.contentSizing = .wrapContent }
      view.frame = CGRect(origin: .zero, size: try document.size)
      try await waitUntil("the document opens", within: Self.patience) { !view.isOpeningDocument }
      view.layoutIfNeeded()
      layOutTheDocumentAgain()
      try #require(view.hasOutstandingInput && handedLayouts.isEmpty)
    }

    /// Queues `inputs` in one main-actor turn, then lays out until the player settles.
    func queueAndSettle(_ inputs: [NativePlayerEngine.Input]) async throws {
      for input in inputs { try #require(view.enqueueForTesting(input)) }
      try await settle()
    }

    /// Renders `count` frames, each as soon as the player is free, laying none of them out, then
    /// lays out until settled: frames arriving faster than layout.
    func renderFramesWithoutLayout(_ count: Int, from timeSeconds: TimeInterval) async throws {
      for index in 0..<count {
        view.renderFrame(at: timeSeconds + TimeInterval(index))
        try await waitUntil("the frame is installed", within: Self.patience) { !view.isBusy }
      }
      try await settle()
    }

    /// How many inputs the player has queued and not yet applied.
    var queuedInputCount: Int { view.queuedInputCount }

    /// Resizes the view to `width` and lays it out again, without giving the player a turn.
    func layOutAgain(atWidth width: CGFloat) {
      view.frame.size.width = width
      view.layoutIfNeeded()
      layOutTheDocumentAgain()
    }

    /// SwiftPM runs without a window, so nothing services a pending layout: this lays the document
    /// view out again directly.
    private func layOutTheDocumentAgain() {
      for subview in view.subviews { subview.setNeedsLayout() }
      view.layoutIfNeeded()
    }

    /// SwiftPM runs without a window scene, so the scene notifications are delivered directly.
    func moveToBackgroundAndBack() {
      view.perform(NSSelectorFromString("sceneDidEnterBackground"))
      view.perform(NSSelectorFromString("sceneDidActivate"))
    }

    /// Lays the document out until the player has handed the scroll layout to its session.
    func waitForTheScrollLayout() async throws {
      try await waitUntil("the layout reaches the session", within: Self.patience) {
        view.layoutIfNeeded()
        return !handedLayouts.isEmpty
      }
    }

    /// Opens the document at its declared size, lays it out until its scroll layout reaches the
    /// session and the player settles, then lays out the resulting frame once more.
    func layOutTwice() async throws {
      view.frame = CGRect(origin: .zero, size: try document.size)
      try await waitUntil("the document opens", within: Self.patience) { !view.isOpeningDocument }
      try await layOutUntilSettled()
    }

    /// Opens the document, sizes the view as wrap-content sizing measures it at the declared width
    /// with no height limit, and lays it out until its scroll layout reaches the session.
    func layOutWrappingContent() async throws {
      view.contentSizing = .wrapContent
      view.frame = CGRect(origin: .zero, size: try document.size)
      try await waitUntil("the document opens", within: Self.patience) { !view.isOpeningDocument }
      let unboundedHeight = CGSize(width: try document.size.width, height: .greatestFiniteMagnitude)
      view.frame = CGRect(origin: .zero, size: view.sizeThatFits(unboundedHeight))
      try await layOutUntilSettled()
    }

    /// The resolves and session copies the open session has cost so far.
    var work: (resolves: Int, copies: Int) {
      get throws {
        let count = try #require(view.sessionWorkCount)
        return (count.resolves, count.copies)
      }
    }

    /// Resolves and installs one more frame of the open document, and lays it out until settled.
    func renderAFrame(at timeSeconds: TimeInterval) async throws {
      view.renderFrame(at: timeSeconds)
      try await settle()
    }

    /// Resizes the view to `width`, keeping its height, and lays it out until settled.
    func resize(toWidth width: CGFloat) async throws {
      view.frame.size.width = width
      try await settle()
    }

    /// Moves to the background and back, and lays out until the layout the document view offers
    /// again is applied and the player settles.
    func returnFromTheBackground() async throws {
      let handedBefore = handedLayouts.count
      moveToBackgroundAndBack()
      try await waitUntil("the layout reaches the session again", within: Self.patience) {
        view.layoutIfNeeded()
        return handedLayouts.count > handedBefore
      }
      try await settle()
    }

    /// Lays the view out until the player has no work left and a further pass queues none.
    private func settle() async throws {
      try await waitUntil("the player settles", within: Self.patience) {
        layOutTheDocumentAgain()
        return !view.isBusy
      }
      try #require(errors.isEmpty, "\(errors)")
    }

    private func layOutUntilSettled() async throws {
      view.layoutIfNeeded()
      try await waitUntil("the layout reaches the session", within: Self.patience) {
        !handedLayouts.isEmpty
      }
      try await waitUntil("the player settles", within: Self.patience) { !view.isBusy }
      view.layoutIfNeeded()
      try await waitUntil("the player settles again", within: Self.patience) { !view.isBusy }
      try #require(errors.isEmpty, "\(errors)")
    }
  }

  /// A wrap-content document view driven by its engine directly, frame by frame, so a test decides
  /// when the live session changes and when the view lays out.
  @MainActor final class EngineDrivenDocumentView {
    let engine: NativePlayerEngine
    let view: NativeDocumentView
    private let handOffLog: HandOffLog
    /// The view's registry; an update with another one rebuilds the view.
    private let customComponents: RemoteComposeNativeCustomComponentRegistry
    /// Every layout the view handed to the session, oldest first.
    var handOffs: [NativeScrollLayoutHandOff] { handOffLog.handOffs }

    /// Shared with the view's hand-off callback, which exists before `self` does.
    private final class HandOffLog {
      var handOffs: [NativeScrollLayoutHandOff] = []
    }

    /// Opens `document`, lays it out at its declared width, and shows the frame its first layout
    /// brings, so the shown frame is settled.
    init(settling document: ScrollMetricsDocument) async throws {
      let handOffLog = HandOffLog()
      let customComponents = RemoteComposeNativeCustomComponentRegistry()
      self.handOffLog = handOffLog
      self.customComponents = customComponents
      let opened: NativePlayerEngine.Frame
      (engine, opened) = try await NativePlayerEngine.open(
        data: document.encodedBytes,
        maximumDocumentBytes: ScrollMetricsDocument.maximumDocumentBytes)
      view = try documentView(
        of: opened, sizedAs: document, contentSizing: .wrapContent,
        customComponents: customComponents
      ) { [handOffLog] handOff in
        handOffLog.handOffs.append(handOff)
        return true
      }
      try await showTheFrameOfTheLatestLayout()
    }

    /// The texts the view shows, depth first.
    var shownTexts: [String] { Self.texts(in: view) }

    /// Widens the view by `points` and lays it out once, as a rotation does.
    func widen(by points: CGFloat) {
      view.frame.size.width += points
      view.layoutIfNeeded()
    }

    /// Hands the view's latest layout to the session and shows the frame it brings.
    func showTheFrameOfTheLatestLayout() async throws {
      view.layoutIfNeeded()
      let latest = try #require(handOffs.last)
      let frame = try #require(try await engine.apply(.scrollLayout(latest)).frame)
      let model = try NativeDocument(frame: frame, timeSeconds: 0, limits: .init())
      try #require(
        view.update(
          document: model, resources: try resourceStore(of: model),
          customComponents: customComponents))
      view.layoutIfNeeded()
    }

    private static func texts(in view: UIView) -> [String] {
      ((view as? UILabel)?.text.map { [$0] } ?? []) + view.subviews.flatMap(texts)
    }
  }

  /// A document view of `frame`'s document, sized to `document`, that hands its scroll layouts to
  /// `onScrollLayout` and reports element list changes to `onAccessibilityElementsChange`.
  @MainActor func documentView(
    of frame: NativePlayerEngine.Frame, sizedAs document: ScrollMetricsDocument,
    contentSizing: RemoteComposeNativePlayerContentSizing = .fitDocument,
    customComponents: RemoteComposeNativeCustomComponentRegistry = .init(),
    onAccessibilityElementsChange: @escaping () -> Void = {},
    onScrollLayout: @escaping (NativeScrollLayoutHandOff) -> Bool
  ) throws -> NativeDocumentView {
    let model = try NativeDocument(frame: frame, timeSeconds: 0, limits: .init())
    let view = NativeDocumentView(
      document: model, resources: try resourceStore(of: model), customComponents: customComponents,
      contentSizing: contentSizing, onGesture: { _, _, _ in }, onClickArea: { _, _ in },
      onClickAreaAction: { _, _ in },
      onCustomReturn: { _, _, _ in }, onScrollLayout: onScrollLayout,
      onAccessibilityElementsChange: onAccessibilityElementsChange)
    view.frame = CGRect(origin: .zero, size: try document.size)
    return view
  }

  /// A resource store holding `model`'s own images and fonts.
  @MainActor func resourceStore(of model: NativeDocument) throws -> NativeResourceStore {
    try NativeResourceStore(
      resources: model.images, fonts: model.fonts, limits: .default,
      cache: NativeImageCache(countLimit: 1, totalCostLimit: 1))
  }
#endif
