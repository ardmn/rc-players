#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Testing

  /// What a user can see or do with a player.
  struct PlayerObservation: Equatable {
    let picture: Data
    let frames: [Int: CGRect]
    let presses: [String]
    let voiceOver: [String]
  }

  extension WrapperPlayer {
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

    /// The identifiers of the views whose click a press at `point` would reach, innermost first.
    private func receivers(at point: CGPoint) throws -> String {
      try recognizers(reachedAt: point, .tap).map { $0.view.accessibilityIdentifier() }
        .joined(separator: ",")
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

  /// Compares a document with the one whose every wrapper keeps its view. AndroidX plays both alike
  /// (see `WrapperItem`); a test that uses twins also checks what they show against AndroidX.
  @MainActor struct WrapperTwins {
    let player: WrapperPlayer
    let twin: WrapperPlayer

    init(_ document: WrapperDocument, gridStep: Int = WrapperPlayer.fineGridStep) throws {
      player = try WrapperPlayer(document, gridStep: gridStep)
      twin = try WrapperPlayer(document.withEveryWrapperKept, gridStep: gridStep)
      // A box that only aligns may have no view, so no frame to compare: the tree tells its place.
      let places = try [player, twin].map {
        try WrapperReplay($0.document, steps: [], timeSeconds: 0).components
      }
      #expect(places[0] == places[1])
    }

    func expectSame(_ moment: Comment, sourceLocation: SourceLocation = #_sourceLocation) throws {
      let seen = try player.observe()
      let expected = try twin.observe()
      #expect(seen.picture == expected.picture, moment, sourceLocation: sourceLocation)
      // A kept wrapper counts as one child, so the two need not leave out the same boxes.
      let leftOutBoxIDs = player.document.leftOutBoxIDs.union(twin.document.leftOutBoxIDs)
      let hasAView = { (component: (key: Int, value: CGRect)) in
        !leftOutBoxIDs.contains(component.key)
      }
      #expect(
        seen.frames.filter(hasAView) == expected.frames.filter(hasAView), moment,
        sourceLocation: sourceLocation)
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
