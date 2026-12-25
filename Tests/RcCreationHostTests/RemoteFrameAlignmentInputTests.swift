#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcCreation
  @_spi(RemoteComposeController) import RcNativePlayerCore
  import RcNativePlayerUIKit
  import Testing

  /// The matrix's cells about input and assistive technologies.
  extension RemoteFrameAlignmentRenderTests {
    /// A point of the matrix's frame that C does not cover, in points.
    private static let emptyPartOfTheFrame = CGPoint(x: 10, y: 30)

    @Test func f3ATapAfterTheFrameRunsOnItsEmptyPart() throws {
      let receivers = try tapReceivers(at: Self.emptyPartOfTheFrame) {
        child.frame(width: 100, height: 60, alignment: .trailing)
          .background(Paint.blue.remote)
          .onTapGesture(.host(id: 1))
      }

      #expect(receivers > 0)
    }

    @Test func f7ALabelAfterTheFrameIsOnOneElement() throws {
      let document = remoteDocument {
        child.frame(width: 100, height: 60, alignment: .trailing).accessibilityLabel("Framed")
      }
      let session = try NativeSwiftDocumentSession.open(data: document.encodedData())
      func labels(_ node: NativeSwiftNodeSnapshot) -> [String] {
        (node.accessibility?.contentDescription.map { [$0] } ?? [])
          + node.children.flatMap(labels)
      }

      let found = labels(try session.snapshot().root)

      #expect(found == ["Framed"])
    }

    /// The player's elements for `view` in the matrix's frame, with `alignment:` and without,
    /// with `modifiers` applied outside the frame.
    private func elements<Content: RemoteView, Modified: RemoteView>(
      of view: Content,
      _ modifiers: (RemoteModifiedContent<Content>) -> Modified
    ) throws -> (aligned: [LivePlayer.Element], unaligned: [LivePlayer.Element]) {
      func pressed(_ framed: RemoteModifiedContent<Content>) throws -> [LivePlayer.Element] {
        let player = try LivePlayer { modifiers(framed) }
        defer { player.close() }
        return player.pressedElements()
      }
      return (
        try pressed(view.frame(width: 100, alignment: .trailing)),
        try pressed(view.frame(width: 100))
      )
    }

    private var deleteButton: RemoteButton<RemoteText> {
      RemoteButton("Delete", action: .host(id: 1))
    }

    private func actingButton(_ label: String) -> LivePlayer.Element {
      LivePlayer.Element(role: NSAccessibility.Role.button.rawValue, label: label, acts: true)
    }

    // The player reads a merged button's text after its label, with or without a frame.
    @Test func f7ALabelAfterAFramedButtonNamesTheButton() throws {
      let found = try elements(of: deleteButton) { $0.accessibilityLabel("Remove") }

      #expect(found.unaligned == [actingButton("Remove, Delete")])
      #expect(found.aligned == found.unaligned)
    }

    @Test func f7AValueAndARoleAfterAFramedButtonAreTheButtons() throws {
      let found = try elements(of: deleteButton) {
        $0.accessibilityValue("off").accessibilityRole(.toggle)
      }

      #expect(found.unaligned.map(\.acts) == [true])
      #expect(found.aligned == found.unaligned)
    }

    @Test func f7AFramedButtonWithIgnoredChildrenStillActs() throws {
      let found = try elements(of: deleteButton) { $0.accessibilityElement(children: .ignore) }

      #expect(found.unaligned.map(\.acts) == [true])
      #expect(found.aligned == found.unaligned)
    }

    // The box acts and hides the text, so its label is read alone, as SwiftUI reads it.
    @Test func f7ATapAndALabelAfterAFrameAreOneElementThatActs() throws {
      let found = try elements(of: RemoteText("Delete")) {
        $0.onTapGesture(.host(id: 1)).accessibilityLabel("Remove")
      }

      #expect(found.unaligned.map(\.acts) == [true])
      #expect(found.aligned == [actingButton("Remove")])
    }

    @Test func f8ATapBeforeTheFrameDoesNotRunOnItsEmptyPart() throws {
      func content() -> some RemoteView {
        child.onTapGesture(.host(id: 1)).frame(width: 100, height: 60, alignment: .trailing)
          .background(Paint.blue.remote)
      }
      let pointOnTheChild = CGPoint(x: 80, y: 30)
      #expect(try tapReceivers(at: pointOnTheChild, content) > 0)

      let receivers = try tapReceivers(at: Self.emptyPartOfTheFrame, content)

      #expect(receivers == 0)
    }

    /// The click recognizers that attempt a press at `point`, as `NativeNestedClickTests` asks
    /// them: a window that is not on screen recognizes no gestures.
    private func tapReceivers(
      at point: CGPoint, @RemoteViewBuilder _ content: () -> some RemoteView
    ) throws -> Int {
      let live = try LivePlayer(content)
      defer { live.close() }
      let player = live.view
      let window = live.window
      let inPlayer = CGPoint(
        x: point.x * FrameCanvas.pixelsPerPoint, y: point.y * FrameCanvas.pixelsPerPoint)
      let press = try #require(
        NSEvent.mouseEvent(
          with: .leftMouseDown, location: player.convert(inPlayer, to: nil), modifierFlags: [],
          timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 1,
          clickCount: 1, pressure: 1))
      let hit = try #require(player.hitTest(player.convert(inPlayer, to: player.superview)))
      return sequence(first: hit, next: \.superview).prefix { $0 !== player }
        .flatMap { view in
          view.gestureRecognizers.filter { recognizer in
            recognizer is NSClickGestureRecognizer
              && recognizer.delegate?.gestureRecognizer?(
                recognizer, shouldAttemptToRecognizeWith: press) ?? true
          }
        }
        .count
    }
  }
#endif
