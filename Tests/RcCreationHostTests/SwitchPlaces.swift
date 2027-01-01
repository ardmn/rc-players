#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import CoreGraphics
  import RcCreation
  @_spi(RemoteComposeController) import RcNativePlayerCore
  import Testing

  @testable import RcNativePlayerUIKit

  /// The size every title has in a layout: wider than any row, so that it fills its room.
  struct MeasuredTitle {
    static let widerThanTheRow = 1000.0
    /// Lower than every switch, so that the switch makes the row's height.
    static let heightOfALine = 20.0

    var width = widerThanTheRow
    var height = heightOfALine
  }

  /// A switch as the player lays it out: its frames are in points from its row's top left corner.
  struct ShownSwitch {
    let title: PartFrame
    let track: PartFrame
    let thumb: PartFrame
    /// In the document.
    let row: PartFrame
    let trackARGB: UInt32
    /// What VoiceOver says after the title.
    let spokenState: String?

    /// Whether the thumb stands nearer to the track's end.
    var hasThumbAtTheEnd: Bool { thumb.x - track.x > track.maxX - thumb.maxX }

    /// Empty at the left and at the right of the thumb, inside the track.
    var thumbInsets: [Double] { [thumb.x - track.x, track.maxX - thumb.maxX] }
  }

  extension NativeSwiftNodeSnapshot {
    /// This node and its descendants, without those under a gone node.
    var shownNodesOfSwitches: [NativeSwiftNodeSnapshot] {
      visibility == NativeSwiftVisibility.gone
        ? [] : [self] + children.flatMap(\.shownNodesOfSwitches)
    }

    /// The track and the thumb: the painted boxes below this node that hold no text.
    fileprivate var switchBoxes: [NativeSwiftNodeSnapshot] {
      shownNodesOfSwitches.filter {
        $0.text == nil && ($0.backgroundARGB ?? 0) >> 24 != 0  // lint-ok: the alpha byte
      }
    }

    /// The innermost nodes that hold a title, a track and a thumb.
    fileprivate var switchRows: [NativeSwiftNodeSnapshot] {
      if visibility == NativeSwiftVisibility.gone { return [] }
      let inner = children.flatMap(\.switchRows)
      if !inner.isEmpty { return inner }
      let hasTitle = shownNodesOfSwitches.contains { $0.text != nil }
      return hasTitle && switchBoxes.count == 2 ? [self] : []
    }
  }

  /// One node of a played document for the layout engine, with a title of a given size.
  private final class SnapshotLayoutItem: NativeLayoutItem {
    var layoutNode: NativeLayoutNode
    let layoutChildren: [SnapshotLayoutItem]
    let layoutCache = NativeLayoutSizeCache()
    private let title: MeasuredTitle?

    init(_ snapshot: NativeSwiftNodeSnapshot, title: MeasuredTitle) {
      layoutNode = NativeLayoutNode(snapshot: snapshot)
      layoutChildren = snapshot.children.map { SnapshotLayoutItem($0, title: title) }
      self.title = snapshot.text == nil ? nil : title
    }

    func layoutContentSize(fitting available: CGSize) -> CGSize {
      guard let title else { return .zero }

      return CGSize(width: min(title.width, available.width), height: title.height)
    }
  }

  /// A document with switches, played by the native session and laid out by the players' engine.
  struct SwitchPlayer {
    let session: NativeSwiftDocumentSession
    private let size: CGSize

    static let rowWidth = 300.0
    /// Wider than the row by more than a switch is drawn over its end.
    static let documentWidth = 340.0
    static let documentHeight = 400.0

    /// `content` in a row of 300 points.
    init(@RemoteViewBuilder row content: () -> some RemoteView) throws {
      let row = content()
      try self.init(documentWidth: Self.documentWidth) {
        row.frame(width: RemoteFloat(Self.rowWidth))
      }
    }

    init(
      documentWidth: Double, measureVersion: Int? = nil,
      @RemoteViewBuilder content: () -> some RemoteView
    ) throws {
      let document = RemoteDocument(
        width: documentWidth, height: Self.documentHeight, content: content)
      size = CGSize(width: documentWidth, height: Self.documentHeight)
      session = try NativeSwiftDocumentSession.open(data: document.encodedData())
      if let measureVersion { session.setDefaultMeasureVersion(measureVersion) }
    }

    /// The shown switches in the document's order.
    func switches(
      _ direction: NativeLayoutDirection = .leftToRight, title: MeasuredTitle = MeasuredTitle()
    ) throws -> [ShownSwitch] {
      let root = try session.snapshot().root
      let frames = frames(under: root, direction, title: title)

      return try root.switchRows.map { row in
        let text = try #require(row.shownNodesOfSwitches.first { $0.text != nil })
        let boxes = row.switchBoxes
        let rowFrame = try #require(frames[row.componentID])
        func inRow(_ node: NativeSwiftNodeSnapshot) throws -> PartFrame {
          try #require(frames[node.componentID]).moved(byX: -rowFrame.x, y: -rowFrame.y)
        }
        return ShownSwitch(
          title: try inRow(text), track: try inRow(boxes[0]), thumb: try inRow(boxes[1]),
          row: rowFrame, trackARGB: try #require(boxes[0].backgroundARGB),
          spokenState: root.spokenState(around: row.componentID))
      }
    }

    /// The frame in the document of each node under `root`, by its component.
    private func frames(
      under root: NativeSwiftNodeSnapshot, _ direction: NativeLayoutDirection,
      title: MeasuredTitle
    ) -> [Int: PartFrame] {
      let engine = NativeLayoutEngine(
        context: NativeLayoutContext(layoutDirection: direction, honoursMeasureVersion: true))
      let tree = engine.frameTree(root: SnapshotLayoutItem(root, title: title), size: size)
      // The engine gives a frame in its parent's, so the parents' corners are added up.
      var frames: [Int: PartFrame] = [:]
      func place(_ node: NativeSwiftNodeSnapshot, in parent: PartFrame) {
        guard let laidOut = tree.frame(ofComponent: node.componentID) else { return }
        let frame = PartFrame(laidOut.frame).moved(byX: parent.x, y: parent.y)
        frames[node.componentID] = frame
        for child in node.children { place(child, in: frame) }
      }
      place(root, in: PartFrame(.zero))
      return frames
    }

    /// The frame in the document of the first shown node that `matches`.
    func frame(
      where matches: (NativeSwiftNodeSnapshot) -> Bool
    ) throws -> PartFrame {
      let root = try session.snapshot().root
      let component = try node(where: matches).componentID
      return try #require(
        frames(under: root, .leftToRight, title: MeasuredTitle())[component])
    }

    /// The first shown node that `matches`.
    func node(
      where matches: (NativeSwiftNodeSnapshot) -> Bool
    ) throws -> NativeSwiftNodeSnapshot {
      let found = try session.snapshot().root.shownNodesOfSwitches.first(where: matches)
      return try #require(found)
    }

    /// Clicks the clickable node that no other clickable node is under, as a tap on it reaches it.
    func tapInnermost() throws {
      let clickable = try session.snapshot().root.shownNodesOfSwitches.filter(\.isClickable)
      let innermost = try #require(
        clickable.first { $0.shownNodesOfSwitches.filter(\.isClickable).count == 1 })
      _ = try session.click(componentID: innermost.componentID, timeSeconds: 0)
    }

    /// The only switch of the document.
    func onlySwitch(
      _ direction: NativeLayoutDirection = .leftToRight, title: MeasuredTitle = MeasuredTitle()
    ) throws -> ShownSwitch {
      let shown = try switches(direction, title: title)
      try #require(shown.count == 1)
      return shown[0]
    }

    /// The shown texts, top to bottom.
    func texts() throws -> [String] {
      try session.snapshot().root.shownNodesOfSwitches.compactMap(\.text?.value)
    }

    /// Taps the shown row at `index` among those that take taps.
    func tapRow(_ index: Int = 0) throws {
      let rows = try session.snapshot().root.shownNodesOfSwitches.filter(\.isClickable)
      try #require(rows.indices.contains(index))
      _ = try session.click(componentID: rows[index].componentID, timeSeconds: 0)
    }
  }

  extension NativeSwiftNodeSnapshot {
    /// The state spoken for the node `componentID`: its own, or that of the nearest node around it.
    fileprivate func spokenState(around componentID: Int) -> String? {
      guard shownNodesOfSwitches.contains(where: { $0.componentID == componentID }) else {
        return nil
      }
      return children.lazy.compactMap { $0.spokenState(around: componentID) }.first
        ?? accessibility?.stateDescription
    }
  }
#endif
