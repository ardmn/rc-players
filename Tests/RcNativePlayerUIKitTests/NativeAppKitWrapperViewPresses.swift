#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Testing

  /// A click that has happened at `windowPoint`: a window never shown recognizes none itself.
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

  /// A long press that has just been recognized at `windowPoint`.
  private final class BegunLongPress: NSPressGestureRecognizer {
    var windowPoint = NSPoint.zero

    override var state: NSGestureRecognizer.State {
      get { .began }
      set {}
    }

    override func location(in view: NSView?) -> NSPoint {
      view?.convert(windowPoint, from: nil) ?? windowPoint
    }
  }

  extension PressKind {
    @MainActor fileprivate func isRecognized(by recognizer: NSGestureRecognizer) -> Bool {
      switch self {
      case .tap: (recognizer as? NSClickGestureRecognizer)?.numberOfClicksRequired == 1
      case .longPress: recognizer is NSPressGestureRecognizer
      case .doubleTap: (recognizer as? NSClickGestureRecognizer)?.numberOfClicksRequired == 2
      }
    }
  }

  extension WrapperPlayer {
    /// The recognizers of `kind` that a press at `point` reaches, innermost first, as AppKit asks
    /// them; nothing is sent.
    func recognizers(
      reachedAt point: CGPoint, _ kind: PressKind
    ) throws -> [(view: NSView, recognizer: NSGestureRecognizer)] {
      let event = try #require(
        NSEvent.mouseEvent(
          with: .leftMouseDown, location: view.convert(point, to: nil), modifierFlags: [],
          timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 1,
          clickCount: 1, pressure: 1))
      guard let hit = view.hitTest(view.convert(point, to: view.superview)) else { return [] }

      let reachedViews = sequence(first: hit) { $0 === self.view ? nil : $0.superview }
      return reachedViews.compactMap { reached in
        reached.gestureRecognizers.first {
          kind.isRecognized(by: $0)
            && ($0.delegate?.gestureRecognizer?($0, shouldAttemptToRecognizeWith: event) ?? true)
        }.map { (reached, $0) }
      }
    }

    /// Presses at `point` and returns the events of the click that answers.
    @discardableResult
    func press(at point: CGPoint, _ kind: PressKind = .tap) throws -> [String] {
      let before = events.count
      recordPress(kind, at: point)
      if let answering = try recognizers(reachedAt: point, kind).first {
        try send(
          answering.recognizer, on: answering.view, at: view.convert(point, to: nil), kind)
      }
      return Array(events.dropFirst(before))
    }

    /// Runs the click of the component `componentID`.
    func press(component componentID: Int) throws {
      let component = try #require(newestTree.componentView(withID: componentID))
      let click = try #require(
        component.gestureRecognizers.first { PressKind.tap.isRecognized(by: $0) })
      let middle = NSPoint(x: component.bounds.midX, y: component.bounds.midY)
      recordPress(.tap, at: component.convert(middle, to: view))
      try send(click, on: component, at: component.convert(middle, to: nil), .tap)
      layout()
    }

    /// Keeps the press, made at the player's size, for `tree()`.
    private func recordPress(_ kind: PressKind, at point: CGPoint) {
      let seconds = TimeInterval(replaySteps.count + 1)
      var step = WrapperReplay.pressStep(kind, at: point, seconds: seconds)
      step["width"] = view.bounds.width
      step["height"] = view.bounds.height
      replaySteps.append(step)
    }

    private func send(
      _ recognizer: NSGestureRecognizer, on component: NSView, at windowPoint: NSPoint,
      _ kind: PressKind
    ) throws {
      let recognized: NSGestureRecognizer
      switch kind {
      case .tap, .doubleTap:
        let click = EndedClick(target: recognizer.target, action: recognizer.action)
        click.windowPoint = windowPoint
        recognized = click
      case .longPress:
        let longPress = BegunLongPress(target: recognizer.target, action: recognizer.action)
        longPress.windowPoint = windowPoint
        recognized = longPress
      }
      component.addGestureRecognizer(recognized)
      defer { component.removeGestureRecognizer(recognized) }
      NSApplication.shared.sendAction(
        try #require(recognizer.action), to: recognized.target, from: recognized)
    }
  }
#endif
