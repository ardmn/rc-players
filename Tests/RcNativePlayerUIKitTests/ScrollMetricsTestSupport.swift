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

/// The scroll-metrics fixtures (`renders/swift-creation/ScrollMetrics.swift.txt`) and the readouts
/// the Kotlin player shows for them at rest and after a paged release, recorded by
/// `RcScrollMetricsReferenceTest`.
enum ScrollMetricsDocument: String, CaseIterable {
  /// Four 240-point pages in a 240-point horizontal pager.
  case paged = "scroll-metrics-paged"
  /// Twelve rows in a vertical list below its readouts.
  case list = "scroll-metrics-list"

  /// The paged fixture's pages: each as wide as its viewport.
  static let pageCount = 4
  static let pageWidth: Float = 240

  /// The fixtures are written at `displayScale: 2`, so a variable holds two pixels per point.
  static let pixelsPerPoint: Float = 2
  /// One MiB: a size limit far above every fixture's, for opening one directly in an engine.
  static let maximumDocumentBytes = 1_048_576

  /// The size the document declares, in points.
  var size: CGSize {
    switch self {
    case .paged: CGSize(width: 240, height: 180)
    case .list: CGSize(width: 200, height: 240)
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

      private enum CodingKeys: String, CodingKey {
        case rest
        case releasedPastHalfAPage = "releaseAfter0.6Page"
        case releasedShortOfHalfAPage = "releaseAfter0.4Page"
      }
    }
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

    /// Where a drag across the paged scroll starts, in document pixels: where the Kotlin reference
    /// test's starts (`RcScrollMetricsReferenceTest`), inside the scroll near its trailing edge.
    static let dragStart = CGPoint(x: 460, y: 100)
    /// When a replayed drag moves and lets go, in seconds.
    static let draggedAt: TimeInterval = 0.1
    static let releasedAt: TimeInterval = 0.2

    /// The paged document's readout `observedAfter` seconds after a drag `pixels` towards its end,
    /// released with the finger at `fingerVelocity` pixels per second, followed by `later` steps.
    static func readout(
      ofPagedAfterDragging pixels: CGFloat, fingerVelocity: CGFloat = 0,
      observedAfter seconds: TimeInterval, later: [[String: Any]] = []
    ) throws -> ScrollReadout {
      let end = dragStart.x - pixels
      let steps =
        [
          touchStep(.touchDown, x: dragStart.x, at: 0),
          touchStep(.touchDrag, x: end, at: draggedAt),
          touchStep(.touchUp, x: end, velocityX: fingerVelocity, at: releasedAt),
        ] + later
      return try readout(
        of: .paged, steps: steps, timeSeconds: releasedAt + seconds, viewport: nil)
    }

    /// A replay step of `kind` at `x` along the drag's line.
    static func touchStep(
      _ kind: NativeMacInputStep.Kind, x: CGFloat, velocityX: CGFloat = 0, at seconds: TimeInterval
    ) -> [String: Any] {
      ["kind": kind.rawValue, "x": x, "y": dragStart.y, "dx": velocityX, "at": seconds]
    }

    private static func readout(
      of document: ScrollMetricsDocument, steps: [[String: Any]], timeSeconds: TimeInterval,
      viewport: CGSize?
    ) throws -> ScrollReadout {
      let scroll = try #require(
        firstScroll(
          in: try NativeSwiftDocumentSession.open(data: document.encodedBytes).snapshot().root))
      let positionID = try #require(scroll.scrollPositionID)
      let maximumID = try #require(scroll.scrollMaximumID)
      let contentLengthID = try #require(scroll.scrollContentLengthID)
      let frame = try NativeAppKitWindowController.renderFrame(
        data: document.encodedBytes, timeSeconds: timeSeconds, viewport: viewport,
        values: NativeMacValueRequest(
          floats: [positionID, maximumID, contentLengthID].map(String.init)),
        steps: try JSONDecoder().decode(
          [NativeMacInputStep].self, from: JSONSerialization.data(withJSONObject: steps)))
      let floats = try #require(frame.values?["floats"] as? [String: Any])
      // A variable nothing wrote reports a plain zero, as the corpus's probes expect.
      func pointsAt(_ id: Int) throws -> Float {
        points(try #require((floats[String(id)] as? NSNumber)?.floatValue))
      }
      return ScrollReadout(
        offset: try pointsAt(positionID), maximumOffset: try pointsAt(maximumID),
        contentLength: try pointsAt(contentLengthID))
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
    private var errors: [RemoteComposeNativePlayerError] = []
    private let view: RemoteComposeNativePlayerView

    private let document: ScrollMetricsDocument

    init(_ document: ScrollMetricsDocument) throws {
      self.document = document
      view = RemoteComposeNativePlayerView(
        data: try document.encodedBytes, resourceResolver: nil, onError: { _ in })
      view.onError = { [weak self] in self?.errors.append($0) }
      view.onInputApplied = { [weak self] input in
        if case .scrollLayout(let measured) = input { self?.handedLayouts.append(measured) }
      }
    }

    /// Whether the player is reopening the document from its bytes.
    var isReopening: Bool { view.isOpeningDocument }

    /// Opens the document at its declared size and lays it out until its scroll layout is queued,
    /// without giving the player a turn to apply it: a first pass refines the estimate, and the
    /// settled second pass hands the layout over.
    func openAndQueueTheScrollLayout() async throws {
      view.frame = CGRect(origin: .zero, size: document.size)
      try await waitUntil("the document opens", within: Self.patience) { !view.isOpeningDocument }
      view.layoutIfNeeded()
      layOutTheDocumentAgain()
      try #require(view.hasOutstandingInput && handedLayouts.isEmpty)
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
      view.frame = CGRect(origin: .zero, size: document.size)
      try await waitUntil("the document opens", within: Self.patience) { !view.isOpeningDocument }
      try await layOutUntilSettled()
    }

    /// Opens the document, sizes the view as wrap-content sizing measures it at the declared width
    /// with no height limit, and lays it out until its scroll layout reaches the session.
    func layOutWrappingContent() async throws {
      view.contentSizing = .wrapContent
      view.frame = CGRect(origin: .zero, size: document.size)
      try await waitUntil("the document opens", within: Self.patience) { !view.isOpeningDocument }
      let unboundedHeight = CGSize(width: document.size.width, height: .greatestFiniteMagnitude)
      view.frame = CGRect(origin: .zero, size: view.sizeThatFits(unboundedHeight))
      try await layOutUntilSettled()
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

  /// How many times a document view of `document` offers its scroll layout over `layoutPasses`
  /// passes when the player answers the first offers with `playerAnswers` and accepts the rest.
  @MainActor func scrollLayoutOffers(
    of document: ScrollMetricsDocument, layoutPasses: Int, playerAnswers: [Bool]
  ) async throws -> Int {
    let (_, frame) = try await NativePlayerEngine.open(
      data: document.encodedBytes, maximumDocumentBytes: ScrollMetricsDocument.maximumDocumentBytes)
    let model = try NativeDocument(frame: frame, timeSeconds: 0, limits: .default)
    let resources = try NativeResourceStore(
      resources: model.images, fonts: model.fonts, limits: .default,
      cache: NativeImageCache(countLimit: 1, totalCostLimit: 1))
    var answers = playerAnswers
    var offers = 0
    let view = NativeDocumentView(
      document: model, resources: resources, customComponents: .init(),
      onGesture: { _, _, _ in }, onClickArea: { _, _ in }, onCustomReturn: { _, _, _ in },
      onScrollLayout: { _ in
        offers += 1
        return answers.isEmpty ? true : answers.removeFirst()
      })
    view.frame = CGRect(origin: .zero, size: document.size)
    for _ in 0..<layoutPasses {
      view.setNeedsLayout()
      view.layoutIfNeeded()
    }
    return offers
  }
#endif
