#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// A text that was measured before a change is, after it, as in a player opened anew.
  @MainActor @Suite(RemovesWrapperPlayers()) struct NativeAppKitTextOnceChangeTests {
    private static let width: CGFloat = 180

    /// A change, and the one that takes it back.
    struct ThereAndBack: CustomTestStringConvertible, Sendable {
      let change: TextOnceChange
      let back: TextOnceChange
      var firstWords = TextOnceWords.latin.rawValue

      var testDescription: String { "\(change)" }

      static let all: [ThereAndBack] = {
        let start = TextOnceValues(words: TextOnceWords.latin.rawValue)
        let (composed, decomposed) = (
          UnicodeTestStrings.composedEAcute, UnicodeTestStrings.decomposedEAcute
        )
        let largeSize: Float = 27
        let boldWeight: Float = 700
        let narrowWidth: Float = 70
        return [
          ThereAndBack(
            change: .words(TextOnceWords.short.rawValue), back: .words(TextOnceWords.latin.rawValue)
          ),
          ThereAndBack(
            change: .words(TextOnceWords.arabic.rawValue),
            back: .words(TextOnceWords.latin.rawValue)),
          ThereAndBack(
            change: .words(TextOnceWords.empty.rawValue), back: .words(TextOnceWords.latin.rawValue)
          ),
          ThereAndBack(
            change: .words(String(repeating: decomposed, count: letterCount)),
            back: .words(String(repeating: composed, count: letterCount)),
            firstWords: String(repeating: composed, count: letterCount)),
          ThereAndBack(change: .size(largeSize), back: .size(start.size)),
          ThereAndBack(change: .weight(boldWeight), back: .weight(start.weight)),
          ThereAndBack(change: .family("monospace"), back: .family(start.family)),
          ThereAndBack(change: .fixedWidth(narrowWidth), back: .fixedWidth(start.fixedWidth)),
          ThereAndBack(change: .opacity(0.5), back: .opacity(start.opacity)),
          ThereAndBack(change: .counter(2), back: .counter(start.counter)),
        ]
      }()

      /// Enough letters for several lines.
      private static let letterCount = 40
    }

    @Test(arguments: ThereAndBack.all, TextOnceLine.Container.allCases)
    func aChangedTextIsAsInANewPlayer(
      step: ThereAndBack, container: TextOnceLine.Container
    ) throws {
      for room in TextOnceLine.Room.allCases {
        var document = TextOnceDocument.everyOverflowAndLimit(
          step.firstWords, container: container, room: room, neighbour: .counter)
        document.changes = [step.change, step.back]
        let player = try TextOncePlayer(document, width: Self.width)

        for press in [0, 1, 0] {
          try player.press(press)

          try player.expectAsOpenedAnew("\(room) width, press of \(document.changes[press])")
        }
      }
    }

    /// What only another document can change.
    enum Reload: CaseIterable {
      case limit, overflow, autosizeAdded, autosizeTakenAway

      var lines: (first: TextOnceLine, second: TextOnceLine) {
        let plain = TextOnceLine(limit: 1, overflow: NativeSwiftTextOverflow.ellipsis)
        var other = plain
        switch self {
        case .limit: other.limit = TextOnceLine.noLimit
        case .overflow: other.overflow = NativeSwiftTextOverflow.startEllipsis
        case .autosizeAdded, .autosizeTakenAway: other.writer = .autosize
        }
        return self == .autosizeTakenAway ? (other, plain) : (plain, other)
      }
    }

    @Test(arguments: Reload.allCases)
    func aHostThatLoadsAnotherDocumentShowsItsTextAsANewHost(reload: Reload) throws {
      let (first, second) = (
        TextOnceDocument(TextOnceWords.latin.rawValue, lines: [reload.lines.first]),
        TextOnceDocument(TextOnceWords.latin.rawValue, lines: [reload.lines.second])
      )
      let reloaded = NativeMacRepresentableHost()
      load(first, into: reloaded)
      _ = try TextOncePlayer(showing: reloaded, first, width: Self.width)
      let new = NativeMacRepresentableHost()

      load(second, into: reloaded)
      load(second, into: new)
      let seen = try TextOncePlayer(showing: reloaded, second, width: Self.width)
      let expected = try TextOncePlayer(showing: new, second, width: Self.width)

      #expect(try seen.places() == expected.places())
      #expect(try seen.pixels() == expected.pixels())
    }

    private func load(_ document: TextOnceDocument, into host: NativeMacRepresentableHost) {
      host.load(data: document.wireData, policy: .compatible, executionLimits: .init())
    }

    @Test func aTextInAWindowOfAnotherScaleIsAsInANewPlayer() throws {
      let window = ScaledWindow()
      let document = TextOnceDocument.everyOverflowAndLimit(TextOnceWords.latin.rawValue)
      let player = try TextOncePlayer(document, width: Self.width)
      window.contentView?.addSubview(player.view)
      defer { player.view.removeFromSuperview() }

      for scale: CGFloat in [1, 2, 1] {
        window.pixelsPerPoint = scale
        player.view.viewDidChangeBackingProperties()
        player.layOut()
        let new = try TextOncePlayer(document, width: Self.width)
        window.contentView?.addSubview(new.view)
        new.layOut()
        defer { new.view.removeFromSuperview() }

        #expect(try player.places() == new.places(), "scale \(scale)")
        #expect(try player.pixels() == new.pixels(), "scale \(scale)")
      }
    }
  }

  /// A window that moves between screens; deferred and never shown, so WindowServer has none.
  private final class ScaledWindow: NSWindow {
    var pixelsPerPoint: CGFloat = 1

    init() {
      super.init(
        contentRect: CGRect(origin: .zero, size: TextOncePlayer.pictureSize),
        styleMask: .borderless, backing: .buffered, defer: true)
      isReleasedWhenClosed = false
    }

    override var backingScaleFactor: CGFloat { pixelsPerPoint }
  }
#endif
