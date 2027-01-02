#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerCore
  import Testing

  @testable import RcNativePlayerUIKit

  /// Where a line of a document is, in the player's coordinates.
  struct TextOncePlace: Equatable {
    let container: CGRect
    let text: CGRect
    /// The view that draws the words; nil without words.
    let label: CGRect?
    let neighbour: CGRect
  }

  /// A player that shows a `TextOnceDocument`. Its suite needs `RemovesWrapperPlayers`.
  /// Its calls drain their own pool: nothing else does while main-actor tests wait their turn.
  @MainActor final class TextOncePlayer {
    /// Tall enough that no line of any document lacks room.
    static let tallHeight = 30_000
    /// Wider than every document, and as tall as a picture needs.
    static let pictureSize = CGSize(width: 400, height: 600)

    let view: NSView
    private(set) var document: TextOnceDocument
    private let lineCount: Int

    convenience init(
      _ document: TextOnceDocument, width: CGFloat, height: Int = TextOncePlayer.tallHeight
    ) throws {
      let view = try NativeAppKitWindowController.makeView(data: document.wireData)
      try self.init(showing: view, document, width: width, height: height)
    }

    /// Shows a view that plays `document` already.
    init(
      showing view: NSView, _ document: TextOnceDocument, width: CGFloat,
      height: Int = TextOncePlayer.tallHeight
    ) throws {
      self.view = view
      self.document = document
      lineCount = document.lines.count
      try #require(WrapperWindow.containerOfRunningCase).addSubview(view)
      resize(width: width, height: height)
    }

    /// What `read` finds in a player opened anew, which is then removed.
    static func opened<Found>(
      _ document: TextOnceDocument, width: CGFloat, height: Int = TextOncePlayer.tallHeight,
      _ read: (TextOncePlayer) throws -> Found
    ) throws -> Found {
      try autoreleasepool {
        let player = try TextOncePlayer(document, width: width, height: height)
        defer { player.view.removeFromSuperview() }
        return try read(player)
      }
    }

    func resize(width: CGFloat, height: Int = TextOncePlayer.tallHeight) {
      view.frame = CGRect(x: 0, y: 0, width: width, height: CGFloat(height))
      layOut()
    }

    func layOut() {
      autoreleasepool {
        view.needsLayout = true
        view.layoutSubtreeIfNeeded()
      }
    }

    /// Presses the button of the document's change number `index`.
    func press(_ index: Int) throws {
      let label = TextOnceDocument.buttonLabel(index)
      let button = try #require(
        (view.accessibilityChildren() ?? []).lazy
          .compactMap { $0 as? any NSAccessibilityProtocol }
          .first { $0.accessibilityLabel() == label })
      try #require(button.accessibilityPerformPress())
      document = document.applying(document.changes[index])
      layOut()
    }

    func places() throws -> [TextOncePlace] {
      try autoreleasepool { try readPlaces() }
    }

    private func readPlaces() throws -> [TextOncePlace] {
      var components: [String: NSView] = [:]
      func collect(_ parent: NSView) {
        components[parent.accessibilityIdentifier()] = parent
        for child in parent.subviews { collect(child) }
      }
      collect(view)
      func component(_ id: Int) throws -> NSView {
        let identifier = nativeComponentAccessibilityIdentifier(componentID: id)
        return try #require(components[identifier], "component \(id)")
      }
      return try (0..<lineCount).map { line in
        let text = try component(TextOnceIDs.text(line))
        return TextOncePlace(
          container: frame(of: try component(TextOnceIDs.container(line))), text: frame(of: text),
          label: text.subviews.lazy.compactMap { $0 as? NSTextField }.first.map(frame(of:)),
          neighbour: frame(of: try component(TextOnceIDs.neighbour(line))))
      }
    }

    private func frame(of part: NSView) -> CGRect { part.convert(part.bounds, to: view) }

    /// The lines that are not in their `expected` places, and where they are.
    func misplacedLines(_ expected: [TextOncePlace]) throws -> [String] {
      try zip(document.lines, zip(places(), expected))
        .filter { _, place in place.0 != place.1 }
        .map { line, place in "\(line) at \(place.0), expected at \(place.1)" }
    }

    /// The pixels at one pixel a point, whatever the screen has.
    func pixels() throws -> Data {
      try autoreleasepool { try drawnPixels() }
    }

    private func drawnPixels() throws -> Data {
      let shown = CGRect(
        origin: .zero,
        size: CGSize(
          width: view.bounds.width, height: min(view.bounds.height, Self.pictureSize.height)))
      let bitmap = try #require(
        NSBitmapImageRep(
          bitmapDataPlanes: nil, pixelsWide: max(Int(shown.width.rounded(.up)), 1),
          pixelsHigh: max(Int(shown.height), 1), bitsPerSample: 8, samplesPerPixel: 4,
          hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
          bitsPerPixel: 0))
      bitmap.size = shown.size
      view.cacheDisplay(in: shown, to: bitmap)
      let bytes = try #require(bitmap.bitmapData)
      return Data(bytes: bytes, count: bitmap.bytesPerRow * bitmap.pixelsHigh)
    }

    /// Expects the places and the pixels of a player opened anew with the document as it is now.
    func expectAsOpenedAnew(
      _ moment: Comment? = nil, sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
      let size = (width: view.bounds.width, height: Int(view.bounds.height))
      let expected = try Self.opened(document, width: size.width, height: size.height) {
        (places: try $0.places(), pixels: try $0.pixels())
      }

      let misplaced = try misplacedLines(expected.places)
      #expect(misplaced == [], moment, sourceLocation: sourceLocation)
      #expect(try pixels() == expected.pixels, moment, sourceLocation: sourceLocation)
    }
  }
#endif
