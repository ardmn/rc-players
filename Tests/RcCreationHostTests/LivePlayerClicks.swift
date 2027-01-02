#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcCreation
  import Testing

  extension LivePlayer {
    /// The click recognizers that attempt a press at `point`, as `NativeNestedClickTests` asks
    /// them: a window that is not on screen recognizes no gestures.
    func clickRecognizers(
      at point: CGPoint
    ) throws -> [(view: NSView, recognizer: NSClickGestureRecognizer)] {
      let inPlayer = CGPoint(
        x: point.x * FrameCanvas.pixelsPerPoint, y: point.y * FrameCanvas.pixelsPerPoint)
      let press = try #require(
        NSEvent.mouseEvent(
          with: .leftMouseDown, location: view.convert(inPlayer, to: nil), modifierFlags: [],
          timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 1,
          clickCount: 1, pressure: 1))
      let hit = try #require(view.hitTest(view.convert(inPlayer, to: view.superview)))
      return sequence(first: hit, next: \.superview).prefix { $0 !== view }.flatMap { reached in
        reached.gestureRecognizers.compactMap { $0 as? NSClickGestureRecognizer }
          .filter {
            $0.delegate?.gestureRecognizer?($0, shouldAttemptToRecognizeWith: press) ?? true
          }
          .map { (reached, $0) }
      }
    }

    /// Clicks at `point`: every recognizer that attempts the press gets its ended click.
    func click(at point: CGPoint) throws {
      let reached = try clickRecognizers(at: point)
      let inPlayer = CGPoint(
        x: point.x * FrameCanvas.pixelsPerPoint, y: point.y * FrameCanvas.pixelsPerPoint)
      for (component, recognizer) in reached {
        let ended = EndedClickInWindow(target: recognizer.target, action: recognizer.action)
        ended.windowPoint = view.convert(inPlayer, to: nil)
        component.addGestureRecognizer(ended)
        defer { component.removeGestureRecognizer(ended) }
        NSApplication.shared.sendAction(
          try #require(recognizer.action), to: ended.target, from: ended)
      }
      view.layoutSubtreeIfNeeded()
    }
  }

  /// How many click recognizers attempt a press at `point`.
  @MainActor func tapReceivers(
    at point: CGPoint, @RemoteViewBuilder _ content: () -> some RemoteView
  ) throws -> Int {
    let live = try LivePlayer(content)
    defer { live.close() }
    return try live.clickRecognizers(at: point).count
  }

  /// A click recognizer after its click, which a window that is not on screen never reaches.
  private final class EndedClickInWindow: NSClickGestureRecognizer {
    var windowPoint = NSPoint.zero

    override var state: NSGestureRecognizer.State {
      get { .ended }
      set {}
    }

    override func location(in view: NSView?) -> NSPoint {
      view?.convert(windowPoint, from: nil) ?? windowPoint
    }
  }
#endif
