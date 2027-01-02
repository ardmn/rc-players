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

    /// Where each part begins and ends from top to bottom.
    var rows: [ClosedRange<CGFloat>] {
      [container, text, label ?? .zero, neighbour].map { $0.minY...$0.maxY }
    }
  }

  /// A line that is not where it is in a player opened anew.
  struct TextOnceMisplacedLine: Equatable, CustomStringConvertible {
    let line: TextOnceLine
    let place: TextOncePlace
    let expected: TextOncePlace

    var description: String { "\(line) at \(place), expected at \(expected)" }

    enum Part { case container, text, label, neighbour }
    enum Side { case left, right, top, bottom }

    struct Edge: Hashable {
      let part: Part
      let side: Side
    }

    /// How far each edge that is not in its place is from it; infinite for a missing label.
    var misplacedEdges: [Edge: CGFloat] {
      let missingLabel = CGRect.infinite
      let parts: [(Part, CGRect, CGRect)] = [
        (.container, place.container, expected.container), (.text, place.text, expected.text),
        (.label, place.label ?? missingLabel, expected.label ?? missingLabel),
        (.neighbour, place.neighbour, expected.neighbour),
      ]
      var edges: [Edge: CGFloat] = [:]
      for (part, shown, wanted) in parts where shown != wanted {
        edges[Edge(part: part, side: .left)] = abs(shown.minX - wanted.minX)
        edges[Edge(part: part, side: .right)] = abs(shown.maxX - wanted.maxX)
        edges[Edge(part: part, side: .top)] = abs(shown.minY - wanted.minY)
        edges[Edge(part: part, side: .bottom)] = abs(shown.maxY - wanted.maxY)
      }
      return edges.filter { $0.value != 0 }
    }

    var distance: CGFloat { misplacedEdges.values.max() ?? 0 }

    /// Whether every part begins and ends at its height, and its words are shown.
    func isOnlyWiderOrNarrower(by knownDistance: CGFloat) -> Bool {
      place.rows == expected.rows && distance <= knownDistance
    }

    /// With or without kept sizes a resized player places an Arabic text with these dots, and
    /// nothing else, up to three points from a new player's place.
    var hasKnownArabicDots: Bool {
      let knownDistance: CGFloat = 3
      let knownLimit =
        switch line.overflow {
        case NativeSwiftTextOverflow.middleEllipsis: 3
        case NativeSwiftTextOverflow.ellipsis: 1
        default: TextOnceLine.noLimit
        }
      return line.hasDots && line.limit == knownLimit && isOnlyWiderOrNarrower(by: knownDistance)
    }
  }

  /// A player that shows a `TextOnceDocument`. Its suite needs `RemovesWrapperPlayers`.
  /// Its calls drain their own pool: nothing else does while main-actor tests wait their turn.
  @MainActor final class TextOncePlayer {
    /// Tall enough that no line of any document lacks room.
    static let tallHeight = 30_000
    /// Wider than every document.
    static let widestWidth: CGFloat = 400

    let view: NSView
    private(set) var document: TextOnceDocument
    private let lineCount: Int

    convenience init(
      _ document: TextOnceDocument, width: CGFloat, height: Int = TextOncePlayer.tallHeight
    ) throws {
      let view = try NativeAppKitWindowController.makeView(data: document.wireData)
      try self.init(showing: view, document, width: width, height: height)
    }

    /// Opens `document` with `sizes` in the place of what the text of `line` keeps.
    convenience init(
      _ document: TextOnceDocument, width: CGFloat, keeping sizes: NativeMacTextSizes,
      ofLine line: Int = 0
    ) throws {
      let view = try NativeAppKitWindowController.makeView(data: document.wireData)
      let text = try Self.componentsByID(in: view)(TextOnceIDs.text(line))
      try #require(text as? any NativeMacTextView).textSizes = sizes
      try self.init(showing: view, document, width: width)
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

    /// Shows the document as it is at `seconds`.
    func showFrame(at seconds: TimeInterval) throws {
      let player = try #require(view as? NativeMacDocumentView)
      try player.refresh(timeSeconds: seconds, wallClock: .capture)
    }

    func places() throws -> [TextOncePlace] {
      try autoreleasepool { try readPlaces() }
    }

    private func readPlaces() throws -> [TextOncePlace] {
      let component = componentsByID()
      return try (0..<lineCount).map { line in
        let text = try component(TextOnceIDs.text(line))
        return TextOncePlace(
          container: frame(of: try component(TextOnceIDs.container(line))), text: frame(of: text),
          label: text.subviews.lazy.compactMap { $0 as? NSTextField }.first.map(frame(of:)),
          neighbour: frame(of: try component(TextOnceIDs.neighbour(line))))
      }
    }

    /// Looks a component up among the views the player has now.
    private func componentsByID() -> (Int) throws -> NSView { Self.componentsByID(in: view) }

    private static func componentsByID(in view: NSView) -> (Int) throws -> NSView {
      var components: [String: NSView] = [:]
      func collect(_ parent: NSView) {
        components[parent.accessibilityIdentifier()] = parent
        for child in parent.subviews { collect(child) }
      }
      collect(view)
      return { id in
        let identifier = nativeComponentAccessibilityIdentifier(componentID: id)
        return try #require(components[identifier], "component \(id)")
      }
    }

    /// The view of a line's text.
    func textView(_ line: Int = 0) throws -> any NativeMacTextView {
      try #require(componentsByID()(TextOnceIDs.text(line)) as? any NativeMacTextView)
    }

    /// The font of the first line's text.
    func textFont() throws -> NSFont {
      let text = try componentsByID()(TextOnceIDs.text(0))
      return try #require(text.subviews.lazy.compactMap { $0 as? NSTextField }.first?.font)
    }

    private func frame(of part: NSView) -> CGRect { part.convert(part.bounds, to: view) }

    /// The lines that are not in their `expected` places, and where they are.
    func misplacedLines(_ expected: [TextOncePlace]) throws -> [TextOnceMisplacedLine] {
      try zip(document.lines, zip(places(), expected))
        .filter { _, place in place.0 != place.1 }
        .map { line, place in
          TextOnceMisplacedLine(line: line, place: place.0, expected: place.1)
        }
    }

    /// The pixels of each line, over its whole height.
    func pixels() throws -> [Data] {
      let component = componentsByID()
      return try (0..<lineCount).map { try picture(of: component(TextOnceIDs.container($0))) }
    }

    /// The pixels of the component that holds the first line's text.
    func textPixels() throws -> Data {
      try picture(of: componentsByID()(TextOnceIDs.text(0)))
    }

    /// One pixel a point, whatever the screen has.
    private func picture(of part: NSView) throws -> Data {
      try autoreleasepool {
        let shown = part.bounds.size
        let bitmap = try #require(
          NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: max(Int(shown.width.rounded(.up)), 1),
            pixelsHigh: max(Int(shown.height.rounded(.up)), 1), bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0))
        bitmap.size = shown
        part.cacheDisplay(in: part.bounds, to: bitmap)
        let bytes = try #require(bitmap.bitmapData)
        return Data(bytes: bytes, count: bitmap.bytesPerRow * bitmap.pixelsHigh)
      }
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
