#if canImport(UIKit)
  import Foundation
  import RcNativePlayerTestDocuments
  import Testing
  import UIKit

  @_spi(RemoteComposeController) @testable import RcNativePlayerCore
  @_spi(RemoteComposeController) @testable import RcNativePlayerUIKit

  extension TextColorAlphaSpaceTests {
    /// Down to nothing and back by a third of the way; only the alpha changes.
    private static let alphasDuringPlay: [UInt8] = [0xFF, 0x80, 0x00, 0x4D, 0xFF]

    // MARK: During play

    @Test(arguments: TextPlayCell.all)
    func aTextFollowsItsColoursAlphaDuringPlayAndStaysInPlace(cell: TextPlayCell) throws {
      let player = try TextAlphaPlayer(
        TextAlphaDocument(
          operation: cell.operation, source: cell.source, color: .opaqueBlack,
          content: cell.content))
      let text = cell.content.text
      let opaque = try player.picture()
      let frame = try player.view.labelFrame(showing: text)

      for alpha in Self.alphasDuringPlay {
        let color = WireColor.opaqueBlack.withAlpha(alpha)
        try player.setColor(color, through: cell.source)

        try expect(try player.picture(), of: cell.content, isFadeOf: opaque, to: alpha)
        #expect(try player.view.labelFrame(showing: text) == frame, "alpha \(alpha) moved it")
      }
    }

    private func openedPlayer(
      _ operation: AlphaTextOperation, in state: ShownText
    ) throws -> TextAlphaPlayer {
      try TextAlphaPlayer(
        TextAlphaDocument(
          operation: operation, source: .hostNamedID, color: state.color, content: state.content))
    }

    /// A player that has drawn the old state of `cell`, so that a change it does not redraw shows.
    private func playerThatDrewTheOldState(of cell: TextChangeCell) throws -> TextAlphaPlayer {
      let player = try openedPlayer(cell.operation, in: cell.previous)
      _ = try player.picture()
      return player
    }

    /// Checks that `player` shows what a player opened in the new state of `cell` shows.
    private func expect(_ player: TextAlphaPlayer, showsTheNewStateOf cell: TextChangeCell) throws {
      let freshPlayer = try openedPlayer(cell.operation, in: cell.next)
      let text = cell.next.content.text

      #expect(try player.picture() == freshPlayer.picture())
      #expect(
        try player.view.labelFrame(showing: text) == freshPlayer.view.labelFrame(showing: text))
    }

    @Test(arguments: TextChangeCell.all)
    func aChangeOfTextColourAndAlphaTogetherShowsTheNewState(cell: TextChangeCell) throws {
      let player = try playerThatDrewTheOldState(of: cell)

      try player.show(cell.next)

      try expect(player, showsTheNewStateOf: cell)
    }

    @Test(arguments: AlphaTextOperation.allCases, WireColor.testedAlphas)
    func aTextTakesTheAlphaOfTheThemeThatIsOn(
      operation: AlphaTextOperation, darkAlpha: UInt8
    ) throws {
      let light = WireColor.opaqueSlateBlue
      let dark = WireColor.opaqueBlack.withAlpha(darkAlpha)
      let player = try TextAlphaPlayer(
        TextAlphaDocument(
          operation: operation, source: .lightThemeID, color: light, otherThemeColor: dark))
      expect(try player.picture(), isInkOf: light)

      try player.setTheme(NativeSwiftTheme.dark)
      expectInk(try player.picture(), isAlpha: darkAlpha)

      try player.setTheme(NativeSwiftTheme.light)
      expect(try player.picture(), isInkOf: light)
    }

    /// What UIKit animates in `view` and all inside it, apart from places and sizes.
    private func animatedLooks(in view: UIView) -> [String] {
      let animations = view.selfAndDescendants.map(\.layer).flatMap { layer in
        (layer.animationKeys() ?? []).compactMap { layer.animation(forKey: $0) }
      }
      let keyPaths = animations.map { ($0 as? CAPropertyAnimation)?.keyPath ?? "\($0)" }
      return keyPaths.filter { !$0.hasPrefix("position") && !$0.hasPrefix("bounds") }
    }

    /// An animated look would show strengths between the old state and the new, or the new text at
    /// the old alpha: strengths the document never gives.
    @Test(arguments: TextChangeCell.allInBlack)
    func aChangeInsideAnAnimationShowsTheNewStateAtOnce(cell: TextChangeCell) throws {
      let player = try playerThatDrewTheOldState(of: cell)
      let animatedView = UIView()

      var change = Result<Void, any Error>.success(())
      UIView.animate(withDuration: 1) {
        animatedView.alpha = 0
        change = Result { try player.show(cell.next) }
      }
      try change.get()

      try #require(!animatedLooks(in: animatedView).isEmpty, "the block animates nothing")
      #expect(animatedLooks(in: player.view) == [])
      try expect(player, showsTheNewStateOf: cell)
    }

    /// `document` in the player view an app shows, open and laid out.
    private func openedPlayerView(
      _ document: TextAlphaDocument
    ) async throws -> RemoteComposeNativePlayerView {
      let view = RemoteComposeNativePlayerView(
        data: document.encoded, resourceResolver: nil, onError: { Issue.record("\($0)") })
      view.frame = CGRect(origin: .zero, size: TextAlphaDocument.size)
      try await waitUntil("the document opens") { !view.isOpeningDocument && !view.isBusy }
      view.layoutIfNeeded()
      return view
    }

    /// The same change through the player view an app shows.
    @Test(arguments: AlphaTextOperation.allCases)
    func aHostThatWritesOnlyTheAlphaChangesTheTextOfThePlayerView(
      operation: AlphaTextOperation
    ) async throws {
      let document = TextAlphaDocument(
        operation: operation, source: .hostNamedID, color: .opaqueSlateBlue)
      let view = try await openedPlayerView(document)
      let text = document.content.text
      let frame = try view.labelFrame(showing: text)

      for alpha in Self.alphasDuringPlay {
        let color = WireColor.opaqueSlateBlue.withAlpha(alpha)
        let outcome = await view.submit(.color(color.argb), for: TextAlphaDocument.hostColorName)
        try #require(outcome == .accepted)
        try await waitUntil("the write is drawn") { !view.isBusy }
        view.layoutIfNeeded()

        let drawn = try DrawnPicture(of: view, in: TextAlphaDocument.textFrame)
        expect(drawn, isInkOf: color)
        #expect(try view.labelFrame(showing: text) == frame, "alpha \(alpha) moved it")
      }
    }

    // MARK: Accessibility

    /// The elements the player publishes to VoiceOver, from the view that lists them.
    private func publishedElements(of view: UIView) throws -> [Any] {
      try #require(
        view.selfAndDescendants.lazy.compactMap(\.accessibilityElements).first,
        "the player publishes no list of elements")
    }

    /// What VoiceOver speaks for `element`, or nil when it, or a view around it, is hidden or has an
    /// alpha of exactly 0. A `UILabel` with no label of its own speaks its text, which UIKit fills
    /// in only in an app.
    private func spokenLabel(of element: Any) -> String? {
      guard let view = element as? UIView, view.isAccessibilityElement else { return nil }
      let viewAndAncestors = sequence(first: view, next: \.superview)
      let isKept = viewAndAncestors.allSatisfy {
        !$0.isHidden && $0.alpha > 0 && !$0.accessibilityElementsHidden
      }
      return isKept ? view.accessibilityLabel ?? (view as? UILabel)?.text : nil
    }

    @Test(arguments: AccessibleTextCell.all)
    func aFadedTextStaysAPublishedAccessibilityElement(cell: AccessibleTextCell) async throws {
      var document = blackText(cell.operation, alpha: cell.alpha)
      document.content = cell.content
      let view = try await openedPlayerView(document)

      let spokenLabels = try publishedElements(of: view).map { spokenLabel(of: $0) }

      #expect(spokenLabels == [cell.content.text])
      if cell.alpha == 0 {
        let picture = try DrawnPicture(of: view, in: TextAlphaDocument.textFrame)
        #expect(picture.strength(over: DrawnPicture.white) == 0, "the text is drawn")
      }
    }
  }
#endif
