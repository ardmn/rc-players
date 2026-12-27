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

        try expectText(text, in: player.view, isShownIn: color)
        try expect(try player.picture(), isFadeOf: opaque, to: alpha)
        #expect(try player.view.labelFrame(showing: text) == frame, "alpha \(alpha) moved it")
      }
    }

    /// Every change between two states, of any of text, colour and alpha, shows what a player
    /// opened in the new state shows.
    @Test(arguments: AlphaTextOperation.allCases)
    func aChangeOfTextColourAndAlphaTogetherShowsTheNewState(
      operation: AlphaTextOperation
    ) throws {
      func openedPlayer(in state: ShownText) throws -> TextAlphaPlayer {
        try TextAlphaPlayer(
          TextAlphaDocument(
            operation: operation, source: .hostNamedID, color: state.color, content: state.content))
      }
      var freshPictures: [ShownText: DrawnPicture] = [:]
      for state in ShownText.all { freshPictures[state] = try openedPlayer(in: state).picture() }

      for (previous, next) in ShownText.changes {
        let player = try openedPlayer(in: previous)
        try player.show(next)

        try expectText(next.content.text, in: player.view, isShownIn: next.color)
        #expect(try player.picture() == freshPictures[next], "\(previous) to \(next)")
      }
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
      try expectText(in: player.view, isShownIn: light)

      try player.setTheme(NativeSwiftTheme.dark)
      try expectText(in: player.view, isShownIn: dark)
      expectInk(try player.picture(), isAlpha: darkAlpha)

      try player.setTheme(NativeSwiftTheme.light)
      try expectText(in: player.view, isShownIn: light)
    }

    /// The opacity `layer` shows when its animation starts, or now when it has none.
    private func startingOpacity(of layer: CALayer) throws -> CGFloat {
      let animations = (layer.animationKeys() ?? []).compactMap {
        layer.animation(forKey: $0) as? CABasicAnimation
      }
      let opacityKeyPath = #keyPath(CALayer.opacity)
      guard let animation = animations.first(where: { $0.keyPath == opacityKeyPath }) else {
        return CGFloat(layer.opacity)
      }
      let start = CGFloat(try #require(animation.fromValue as? NSNumber).doubleValue)
      return animation.isAdditive ? CGFloat(layer.opacity) + start : start
    }

    /// The new colour is on the glyphs at once, so an opacity that starts from 1 would flash them.
    @Test(arguments: AlphaTextOperation.allCases, [TextContent.letters, .lettersAndEmoji])
    func aTextThatAppearsInAnAnimationIsNeverStrongerThanItsNewAlpha(
      operation: AlphaTextOperation, content: TextContent
    ) throws {
      let transparent = WireColor.opaqueBlack.withAlpha(0)
      let halfTransparent = WireColor.opaqueBlack.withAlpha(WireColor.half)
      let player = try TextAlphaPlayer(
        TextAlphaDocument(
          operation: operation, source: .hostNamedID, color: transparent, content: content))
      let animatedView = UIView()
      animatedView.alpha = 0

      var change = Result<Void, any Error>.success(())
      UIView.animate(withDuration: 1) {
        animatedView.alpha = 1
        change = Result { try player.setColor(halfTransparent, through: .hostNamedID) }
      }
      try change.get()

      try #require(try startingOpacity(of: animatedView.layer) == 0, "the block animates nothing")
      try expectText(content.text, in: player.view, isShownIn: halfTransparent)
      let label = try player.view.label(showing: content.text)
      let start = try startingOpacity(of: label.layer)
      #expect(start <= Self.halfAColorStep, "the glyphs start at an opacity of \(start)")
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

        try expectText(in: view, isShownIn: color)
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
