#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// What a user can see or do with a player.
  struct PlayerObservation: Equatable {
    let picture: Data
    let frames: [Int: CGRect]
    let presses: [String]
    let voiceOver: [String]
  }

  /// A click that has happened at `point`: a window never shown recognizes none itself.
  private final class EndedClick: NSClickGestureRecognizer {
    var windowPoint = NSPoint.zero

    override var state: NSGestureRecognizer.State {
      get { .ended }
      set {}
    }

    override func location(in view: NSView?) -> NSPoint {
      view?.convert(windowPoint, from: nil) ?? windowPoint
    }
  }

  private final class FlippedContainer: NSView {
    override var isFlipped: Bool { true }
  }

  /// One player in a window that is never shown.
  @MainActor final class WrapperPlayer {
    private final class Log { var events: [String] = [] }

    /// Points between presses: half the side of the smallest button.
    static let fineGridStep = 10

    let view: NSView
    let window: NSWindow
    let document: WrapperDocument
    private let log = Log()
    private let gridStep: Int

    var events: [String] { log.events }

    init(_ document: WrapperDocument, gridStep: Int = WrapperPlayer.fineGridStep) throws {
      self.document = document
      self.gridStep = gridStep
      let log = log
      view = try NativeAppKitWindowController.makeView(
        data: document.wireData, onEvent: { log.events.append(String(describing: $0)) })
      let frame = NSRect(x: 0, y: 0, width: WrapperDocument.side, height: WrapperDocument.side)
      window = NSWindow(
        contentRect: frame, styleMask: .borderless, backing: .buffered, defer: true)
      window.isReleasedWhenClosed = false
      window.contentView = FlippedContainer(frame: frame)
      window.contentView?.addSubview(view)
      resize(WrapperDocument.side)
    }

    func resize(_ side: Int) {
      view.frame = NSRect(x: 0, y: 0, width: side, height: side)
      layout()
    }

    func layout() {
      view.needsLayout = true
      view.layoutSubtreeIfNeeded()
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
    private var newestTree: NSView { view.subviews.last ?? view }

    /// Returns once the tree that fades out is gone.
    func settle() async throws {
      try await waitUntil("the old tree is removed") {
        layout()
        return view.subviews.count == 1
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

    /// Asks each click recognizer a press at `point` reaches, as AppKit does, and runs the first.
    @discardableResult
    func press(at point: CGPoint) throws -> [String] {
      let event = try #require(
        NSEvent.mouseEvent(
          with: .leftMouseDown, location: view.convert(point, to: nil), modifierFlags: [],
          timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 1,
          clickCount: 1, pressure: 1))
      guard let hit = view.hitTest(view.convert(point, to: view.superview)) else { return [] }

      let before = log.events.count
      for responder in sequence(first: hit, next: \.superview) {
        let click = responder.gestureRecognizers.compactMap { $0 as? NSClickGestureRecognizer }
          .first {
            $0.delegate?.gestureRecognizer?($0, shouldAttemptToRecognizeWith: event) ?? true
          }
        if let click {
          try send(click, on: responder, at: view.convert(point, to: nil))
          break
        }
        if responder === view { break }
      }
      return Array(log.events.dropFirst(before))
    }

    /// Runs the click of the component `componentID`.
    func press(component componentID: Int) throws {
      let component = try #require(newestTree.componentView(withID: componentID))
      let click = try #require(
        component.gestureRecognizers.compactMap { $0 as? NSClickGestureRecognizer }.first)
      let middle = NSPoint(x: component.bounds.midX, y: component.bounds.midY)
      try send(click, on: component, at: component.convert(middle, to: nil))
      layout()
    }

    private func send(
      _ click: NSClickGestureRecognizer, on component: NSView, at windowPoint: NSPoint
    ) throws {
      let ended = EndedClick(target: click.target, action: click.action)
      component.addGestureRecognizer(ended)
      defer { component.removeGestureRecognizer(ended) }
      ended.windowPoint = windowPoint
      NSApplication.shared.sendAction(try #require(click.action), to: ended.target, from: ended)
    }

    func elements() -> [any NSAccessibilityProtocol] {
      func reachable(from parent: any NSAccessibilityProtocol) -> [any NSAccessibilityProtocol] {
        (parent.accessibilityChildren() ?? [])
          .compactMap { $0 as? any NSAccessibilityProtocol }
          .filter { ($0 as? NSView)?.isHiddenOrHasHiddenAncestor != true }
          .flatMap { [$0] + reachable(from: $0) }
      }
      return reachable(from: view)
    }

    /// What a press at each point of a grid would reach; nothing is sent.
    private func gridPresses() throws -> [String] {
      let points = stride(from: gridStep / 2, to: Int(view.bounds.width), by: gridStep)
      return try points.flatMap { y in
        try points.map { x in try receivers(at: CGPoint(x: x, y: y)) }
      }
    }

    /// The sizes of the views whose click a press at `point` would reach, innermost first.
    private func receivers(at point: CGPoint) throws -> String {
      let event = try #require(
        NSEvent.mouseEvent(
          with: .leftMouseDown, location: view.convert(point, to: nil), modifierFlags: [],
          timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 1,
          clickCount: 1, pressure: 1))
      guard let hit = view.hitTest(view.convert(point, to: view.superview)) else { return "" }

      return sequence(first: hit, next: \.superview).prefix { $0 !== view }.filter { responder in
        responder.gestureRecognizers.compactMap { $0 as? NSClickGestureRecognizer }.contains {
          $0.delegate?.gestureRecognizer?($0, shouldAttemptToRecognizeWith: event) ?? true
        }
      }.map { $0.accessibilityIdentifier() }.joined(separator: ",")
    }

    func observe() throws -> PlayerObservation {
      let picture = try #require(try bitmap().representation(using: .png, properties: [:]))
      let frames = document.componentIDs.compactMap { componentID in
        frame(of: componentID).map { (componentID, $0) }
      }
      let voiceOver = elements().map { element in
        "\(element.accessibilityLabel() ?? "") \(element.accessibilityRole()?.rawValue ?? "") "
          + "\(element.accessibilityFrame().offsetBy(dx: -window.frame.minX, dy: -window.frame.minY))"
      }
      return PlayerObservation(
        picture: picture, frames: Dictionary(frames, uniquingKeysWith: { first, _ in first }),
        presses: try gridPresses(), voiceOver: voiceOver)
    }
  }

  /// Compares a document with the one whose every wrapper keeps its view.
  @MainActor struct WrapperTwins {
    let player: WrapperPlayer
    let twin: WrapperPlayer

    init(_ document: WrapperDocument, gridStep: Int = WrapperPlayer.fineGridStep) throws {
      player = try WrapperPlayer(document, gridStep: gridStep)
      twin = try WrapperPlayer(document.withEveryWrapperKept, gridStep: gridStep)
    }

    func expectSame(_ moment: Comment, sourceLocation: SourceLocation = #_sourceLocation) throws {
      let seen = try player.observe()
      let expected = try twin.observe()
      #expect(seen.picture == expected.picture, moment, sourceLocation: sourceLocation)
      #expect(seen.frames == expected.frames, moment, sourceLocation: sourceLocation)
      #expect(seen.presses == expected.presses, moment, sourceLocation: sourceLocation)
      #expect(seen.voiceOver == expected.voiceOver, moment, sourceLocation: sourceLocation)
    }

    func settle() async throws {
      try await player.settle()
      try await twin.settle()
    }

    /// Runs the same step on both players.
    func both(_ step: (WrapperPlayer) throws -> Void) rethrows {
      try step(player)
      try step(twin)
    }
  }
#endif
