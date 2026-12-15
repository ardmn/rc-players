#if canImport(UIKit)
  import Foundation
  import RcNativePlayerCore
  import RcNativePlayerTestDocuments
  import Testing
  import UIKit

  @testable import RcNativePlayerUIKit

  // MARK: - Host clock

  /// A host clock the test sets by hand; the player reads it through `now()`.
  final class LayoutMotionTestClock: RemoteComposeNativePlayerClock, @unchecked Sendable {
    private let lock = NSLock()
    private var seconds: TimeInterval

    init(seconds: TimeInterval) { self.seconds = seconds }

    func now() -> TimeInterval {
      lock.lock()
      defer { lock.unlock() }
      return seconds
    }

    func set(_ newSeconds: TimeInterval) {
      lock.lock()
      seconds = newSeconds
      lock.unlock()
    }
  }

  // MARK: - Oracle tables

  /// One `Fixtures/size-animation/androidx-compositional-*.tsv` table (see its README).
  struct LayoutMotionOracleTable {
    struct Row {
      let frame: Int
      let clockMilliseconds: Double
      /// Each recorded component's bounds, relative to its parent component, keyed by its id.
      let boundsByComponentID: [Int: CGRect]
    }

    let name: String
    let isAnimationEnabled: Bool
    /// Host writes of `USER:v`, keyed by the frame they arrive before.
    let writesByFrame: [Int: Float]
    let rows: [Row]

    static let directory = "size-animation"

    static func load(_ name: String) throws -> Self {
      let text = try String(
        decoding: NativeTestFixtures.data("\(directory)/\(name).tsv"), as: UTF8.self)
      let lines = text.split(separator: "\n").map(String.init)
      try #require(lines.count > 2, "\(name): no rows")
      let header = lines[0]
      let componentIDs = try lines[1].split(separator: "\t").dropFirst(3).map { column in
        try #require(Int(column.dropFirst().prefix { $0.isNumber }), "\(name): column \(column)")
      }
      let rows = try lines.dropFirst(2).map { line in
        let cells = line.split(separator: "\t").map(String.init)
        try #require(cells.count == 3 + componentIDs.count, "\(name): row \(line)")
        let bounds = try cells.dropFirst(3).map { cell in
          let edges = try cell.split(separator: ",").map { try #require(Double($0)) }
          try #require(edges.count == 4, "\(name): bounds \(cell)")
          return CGRect(x: edges[0], y: edges[1], width: edges[2], height: edges[3])
        }
        return Row(
          frame: try #require(Int(cells[0])), clockMilliseconds: try #require(Double(cells[1])),
          boundsByComponentID: Dictionary(uniqueKeysWithValues: zip(componentIDs, bounds)))
      }
      return Self(
        name: name, isAnimationEnabled: !header.contains("animationEnabled=false"),
        writesByFrame: try frameValues(named: "writes", in: header), rows: rows)
    }

    /// The `<key>={frame=value, ...}` map of the header line; empty when the header has none.
    private static func frameValues(named key: String, in header: String) throws -> [Int: Float] {
      guard let start = header.range(of: "\(key)={") else { return [:] }
      let body = header[start.upperBound...].prefix { $0 != "}" }
      let entries = try body.split(separator: ",").map { entry in
        let parts = entry.split(separator: "=").map { $0.trimmingCharacters(in: .whitespaces) }
        try #require(parts.count == 2, "header entry \(entry)")
        return (try #require(Int(parts[0])), try #require(Float(parts[1])))
      }
      return Dictionary(uniqueKeysWithValues: entries)
    }

    /// Box 10's widths on `frames`: the table's own motion samples.
    func boxWidths(onFrames frames: ClosedRange<Int>) throws -> [CGFloat] {
      try frames.map { frame in
        let row = try #require(rows.first { $0.frame == frame }, "\(name): no frame \(frame)")
        return try #require(row.boundsByComponentID[LayoutMotionDocument.boxID]).width
      }
    }
  }

  /// Half of the tables' last printed decimal.
  let halfPrintedUnit: CGFloat = 0.005
  /// Float32 rounding left over in a shown bound under 1000 px.
  let floatRoundingError: CGFloat = 0.001
  let layoutMotionTolerance = halfPrintedUnit + floatRoundingError

  func shownBoundsMatch(_ shown: CGRect, _ expected: CGRect) -> Bool {
    [
      (shown.minX, expected.minX), (shown.minY, expected.minY),
      (shown.width, expected.width), (shown.height, expected.height),
    ].allSatisfy { abs($0 - $1) <= layoutMotionTolerance }
  }

  /// Motion samples of the default spec (300 ms, CUBIC_STANDARD), from `width-step100`.
  enum LayoutMotionSamples {
    /// The step between two table frames, in milliseconds.
    static let tableStepMilliseconds: Double = 100
    /// Box 10's width 0, 100, 200 and 300 ms into its 0 → 16 motion (16 lands at frame 3).
    static func zeroToSixteen() throws -> [CGFloat] {
      try LayoutMotionOracleTable.load("androidx-compositional-width-step100")
        .boxWidths(onFrames: 3...6)
    }
    /// Box 10's width 0, 100, 200 and 300 ms into its 16 → 100 motion (100 lands at frame 9).
    static func sixteenToHundred() throws -> [CGFloat] {
      try LayoutMotionOracleTable.load("androidx-compositional-width-step100")
        .boxWidths(onFrames: 9...12)
    }
  }

  // MARK: - Documents

  /// Documents written as the fixtures' `width.rc` is: a 100 × 100 compositional document whose
  /// root holds column 3 (filling it) holding box 10.
  struct LayoutMotionDocument {
    typealias Op = NativeSwiftWireOpcode

    static let side = 100
    static let columnID = 3
    static let boxID = 10
    /// The FILL child of box 10.
    static let childID = 12
    /// A component's content id: its id plus this.
    static let contentIDOffset = 100
    static let widthVariableID = 80
    static let offsetVariableID = 81
    static let visibilityVariableID = 82
    static let widthName = "v"
    static let offsetName = "dx"
    static let visibilityName = "shown"
    static let boxHeight: Float = 5
    /// Header.java:63 MAGIC_NUMBER; :91 DOC_WIDTH; :94 DOC_HEIGHT; :124 FEATURE_MEASURE_VERSION.
    static let headerMagic = 0x048C_0000
    static let documentWidthKey = 5
    static let documentHeightKey = 6
    static let measureVersionKey = 17
    /// LayoutManager.java:119 COMPOSITIONAL_MEASURE.
    static let compositionalMeasure = 5
    /// Bytes of one int header value.
    static let headerValueBytes = 4
    /// The header's minor version and its property count, as width.rc writes them.
    static let headerMinorVersion = 1
    static let headerPropertyCount = 3
    /// Column and box positioning words as width.rc writes them.
    static let horizontalPositioning = 1
    static let verticalPositioning = 4
    /// AnimationSpec.java:144: an id other than 0 animates.
    static let enabledSpecID = 1
    static let motionMilliseconds: Float = 300
    /// Easing.java:53, :65, :68.
    static let cubicStandard = 1
    static let cubicAnticipate = 5
    static let cubicOvershoot = 6
    /// AnimationSpec.java:254 ANIMATION ordinals.
    static let fadeIn = 0
    static let fadeOut = 1

    /// A float list in AndroidX's array id region (NanMap.java ID_REGION_ARRAY), for box 10's
    /// layout compute to read its bounds through.
    static let computeBoundsListID = 0x20_0000 + 42
    /// Floats of a layout compute's bounds list: x, y, width, height, parent width and height.
    static let computeBoundsCount: Float = 6

    var initialWidth: Float = 0
    var motionEasing = LayoutMotionDocument.cubicStandard
    /// Box 10 fills the column's width instead of reading `USER:v`.
    var boxFillsWidth = false
    var hasOffset = false
    var hasVisibility = false
    var hasFillChild = false
    /// Box 10 carries a measure `LayoutCompute` that leaves its size as it is, with this
    /// `animateChanges`; nil: no compute.
    var layoutComputeAnimates: Bool?
    /// Component 3 is a Box, a container that runs its children's layout computes, not a column.
    var parentIsBox = false
    /// Padding on box 10's content wrapper, which keeps the wrapper a view of its own.
    var contentPadding: Float = 0

    var documentBytes: Data {
      let wire = NativeTestWire()
      Self.compositionalHeader(wire)
      wire.u8(Op.dataFloat).int(Self.widthVariableID).float(initialWidth)
      wire.named(Self.widthVariableID, NativeTestWire.NamedType.float, "USER:\(Self.widthName)")
      wire.u8(Op.dataFloat).int(Self.offsetVariableID).float(0)
      wire.named(Self.offsetVariableID, NativeTestWire.NamedType.float, "USER:\(Self.offsetName)")
      wire.u8(Op.dataInt).int(Self.visibilityVariableID).int(NativeSwiftVisibility.visible)
      wire.named(
        Self.visibilityVariableID, NativeTestWire.NamedType.int, "USER:\(Self.visibilityName)")
      wire.beginRoot()
      if parentIsBox {
        Self.beginBox(wire, id: Self.columnID)
      } else {
        wire.u8(Op.layoutColumn).int(Self.columnID).int(NativeTestWire.noAnimationID)
          .int(Self.horizontalPositioning).int(Self.verticalPositioning).float(0)
      }
      Self.fill(wire)
      wire.u8(Op.layoutContent).int(Self.columnID + Self.contentIDOffset)
      box(wire)
      // Closes the column content, the column and the root.
      wire.end(3)
      return wire.data
    }

    private func box(_ wire: NativeTestWire) {
      Self.beginBox(wire, id: Self.boxID)
      // AnimationSpec: id, motion duration and easing, visibility duration (0: no fade) and
      // easing, enter, exit (AnimationSpec.java:437-455).
      wire.u8(Op.animationSpec).int(Self.enabledSpecID).float(Self.motionMilliseconds)
        .int(motionEasing).float(0).int(Self.cubicStandard).int(Self.fadeIn).int(Self.fadeOut)
      if hasVisibility { wire.u8(Op.modifierVisibility).int(Self.visibilityVariableID) }
      if boxFillsWidth {
        wire.u8(Op.modifierWidth).int(NativeSwiftDimensionType.fill).float(1)
      } else {
        wire.u8(Op.modifierWidth).int(NativeSwiftDimensionType.exact)
          .int(NativeTestWire.reference(Self.widthVariableID))
      }
      wire.u8(Op.modifierHeight).int(NativeSwiftDimensionType.exact).float(Self.boxHeight)
      if hasOffset {
        wire.u8(Op.modifierOffset).int(NativeTestWire.reference(Self.offsetVariableID)).float(0)
      }
      if let layoutComputeAnimates {
        // A body that only declares its bounds list: the measured size goes back unchanged.
        wire.u8(Op.layoutCompute).int(NativeSwiftLayoutComputeType.measure)
          .int(Self.computeBoundsListID).u8(layoutComputeAnimates ? 1 : 0)
        wire.u8(Op.dynamicFloatList).int(Self.computeBoundsListID).float(Self.computeBoundsCount)
        wire.end(1)
      }
      wire.u8(Op.layoutContent).int(Self.boxID + Self.contentIDOffset)
      if contentPadding > 0 {
        wire.u8(Op.modifierPadding).float(contentPadding).float(contentPadding)
          .float(contentPadding).float(contentPadding)
      }
      if hasFillChild {
        Self.beginBox(wire, id: Self.childID)
        Self.fill(wire)
        wire.u8(Op.layoutContent).int(Self.childID + Self.contentIDOffset)
        // Closes the child's content and the child.
        wire.end(2)
      }
      // Closes the box content and the box.
      wire.end(2)
    }

    private static func beginBox(_ wire: NativeTestWire, id: Int) {
      wire.u8(Op.layoutBox).int(id).int(NativeTestWire.noAnimationID).int(horizontalPositioning)
        .int(verticalPositioning)
    }

    private static func fill(_ wire: NativeTestWire) {
      for opcode in [Op.modifierWidth, Op.modifierHeight] {
        wire.u8(opcode).int(NativeSwiftDimensionType.fill).float(1)
      }
    }

    /// The header width.rc starts with: size and measure version 5.
    static func compositionalHeader(_ wire: NativeTestWire) {
      wire.u8(Op.header).int(headerMagic | 1).int(headerMinorVersion).int(0)
        .int(headerPropertyCount)
      for (key, value) in [
        (documentWidthKey, side), (documentHeightKey, side),
        (measureVersionKey, compositionalMeasure),
      ] {
        wire.u16(key).u16(headerValueBytes).int(value)
      }
    }
  }

  // MARK: - Player driver

  /// A native player on a test clock, stepped frame by frame as a display would.
  @MainActor final class LayoutMotionPlayer {
    /// Far from 0, so nothing depends on a clock that starts at zero.
    static let defaultClockOrigin: TimeInterval = 1_000
    static let millisecondsPerSecond: Double = 1_000

    let clock: LayoutMotionTestClock
    let player: RemoteComposeNativePlayerView
    let clockOrigin: TimeInterval

    /// Opens `data` at clock `clockOrigin` and shows its first frame.
    init(
      data: Data,
      contentSizing: RemoteComposeNativePlayerContentSizing = .fitDocument,
      size: CGSize = CGSize(width: LayoutMotionDocument.side, height: LayoutMotionDocument.side),
      clockOrigin: TimeInterval = defaultClockOrigin
    ) async throws {
      let clock = LayoutMotionTestClock(seconds: clockOrigin)
      player = RemoteComposeNativePlayerView(
        data: data, contentSizing: contentSizing, resourceResolver: nil, clock: clock,
        onError: { _ in })
      self.clock = clock
      self.clockOrigin = clockOrigin
      player.frame = CGRect(origin: .zero, size: size)
      try await showFrame(atMilliseconds: 0)
    }

    func seconds(atMilliseconds milliseconds: Double) -> TimeInterval {
      clockOrigin + milliseconds / Self.millisecondsPerSecond
    }

    /// Sets the host clock to `milliseconds` past the origin.
    func setClock(milliseconds: Double) {
      clock.set(seconds(atMilliseconds: milliseconds))
    }

    /// A frame: renders the document at the clock's time, lays it out until settled, then ticks
    /// the motions once, as a vsync does.
    func showFrame(atMilliseconds milliseconds: Double) async throws {
      setClock(milliseconds: milliseconds)
      player.renderFrame(at: seconds(atMilliseconds: milliseconds))
      try await settle()
      tick()
    }

    /// One motion tick with no new frame: what the display link does each vsync.
    func tick() {
      player.advanceLayoutMotions()
      player.layoutIfNeeded()
    }

    /// Lays the player out until it has opened the document and has no work left.
    func settle() async throws {
      try await waitUntil("the player settles", within: 60) {
        for subview in player.subviews { subview.setNeedsLayout() }
        player.layoutIfNeeded()
        return !player.isOpeningDocument && !player.isBusy
      }
    }

    func writeWidth(_ width: Float) async throws {
      try #require(await player.setFloat(width, for: LayoutMotionDocument.widthName))
    }

    func writeOffset(_ offset: Float) async throws {
      try #require(await player.setFloat(offset, for: LayoutMotionDocument.offsetName))
    }

    func writeVisibility(_ visibility: Int) async throws {
      try #require(await player.setInteger(visibility, for: LayoutMotionDocument.visibilityName))
    }

    func documentView() throws -> NativeDocumentView {
      try #require(
        player.subviews.lazy.compactMap { $0 as? NativeDocumentView }
          .first { $0.accessibilityIdentifier == "rc-native-document" },
        "the player shows no document view")
    }

    func componentView(_ componentID: Int) throws -> NativeComponentView {
      try NativeComponentViewIdentityTests.componentView(componentID, in: documentView())
    }

    /// The frame component `componentID` shows, in component `parentID`'s coordinates (a content
    /// wrapper may sit between the two).
    func shownBounds(of componentID: Int, in parentID: Int) throws -> CGRect {
      let component = try componentView(componentID)
      let superview = try #require(component.superview, "component \(componentID) is detached")
      return superview.convert(component.frame, to: try componentView(parentID))
    }

    // MARK: Replaying a table

    /// Replays `table` over `<document>.rc` and returns each frame's shown bounds by component id;
    /// an idle write is applied a frame late, as the README's "Idle writes land a frame late" says.
    static func replay(
      _ table: LayoutMotionOracleTable, document: String, parentID: Int
    ) async throws -> [[Int: CGRect]] {
      let documentBytes = try NativeTestFixtures.data(
        "\(LayoutMotionOracleTable.directory)/\(document).rc")
      let first = try #require(table.rows.first)
      try #require(first.clockMilliseconds == 0, "\(table.name) starts its clock at 0")
      let driver = try await LayoutMotionPlayer(data: documentBytes)
      try driver.applyAnimationSwitch(of: table)
      var shown = [try driver.shownBounds(table: first, parentID: parentID)]
      var deferredWrite: Float?
      for row in table.rows.dropFirst() {
        driver.setClock(milliseconds: row.clockMilliseconds)
        let arriving = table.writesByFrame[row.frame]
        let isMidMotion = driver.player.hasLayoutMotion
        for width in [deferredWrite, isMidMotion ? arriving : nil].compactMap({ $0 }) {
          try await driver.writeWidth(width)
        }
        deferredWrite = isMidMotion ? nil : arriving
        try await driver.showFrame(atMilliseconds: row.clockMilliseconds)
        shown.append(try driver.shownBounds(table: row, parentID: parentID))
      }
      return shown
    }

    /// The host's animation switch: off for the whole run in `-contextAnimOff` tables.
    private func applyAnimationSwitch(of table: LayoutMotionOracleTable) throws {
      if !table.isAnimationEnabled { try documentView().layoutAnimationsEnabled = false }
    }

    private func shownBounds(table row: LayoutMotionOracleTable.Row, parentID: Int) throws
      -> [Int: CGRect]
    {
      Dictionary(
        uniqueKeysWithValues: try row.boundsByComponentID.keys.map {
          ($0, try shownBounds(of: $0, in: parentID))
        })
    }
  }
#endif
