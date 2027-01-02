import RcCreation
@_spi(RemoteComposeController) import RcNativePlayerCore
import RcWireOperations

/// The least lengths of a played view along one axis. A spacing, a padding and an empty box of the
/// same length look the same to a user, so they are not told apart.
struct PlayedLengths: Equatable, CustomStringConvertible {
  enum Axis: Sendable { case horizontal, vertical }

  /// Before the first painted box, between each two, and after the last.
  private(set) var empty: [Double]
  private(set) var painted: [Double]

  var description: String { "empty \(empty), painted \(painted)" }

  init(empty: [Double], painted: [Double]) {
    self.empty = empty
    self.painted = painted
  }

  /// The first stack of `root` along `axis`, or the view itself where it has none.
  init(drawnBy root: NativeSwiftNodeSnapshot, along axis: Axis) {
    let stack = root.shownNodes.first { $0.isStack(along: axis) }
    let lengths = (stack ?? root).playedLengths(along: axis)
    self.init(empty: lengths.empty.map(Self.rounded), painted: lengths.painted.map(Self.rounded))
  }

  /// The wire carries 32-bit floats, so lengths are compared to a thousandth of a pixel.
  private static func rounded(_ length: Double) -> Double {
    let stepsPerPixel = 1000.0
    return (length * stepsPerPixel).rounded() / stepsPerPixel
  }

  static func * (points: PlayedLengths, displayScale: Double) -> PlayedLengths {
    PlayedLengths(
      empty: points.empty.map { rounded($0 * displayScale) },
      painted: points.painted.map { rounded($0 * displayScale) })
  }

  fileprivate static let nothing = PlayedLengths(empty: [0], painted: [])

  fileprivate mutating func append(_ next: PlayedLengths) {
    empty[empty.count - 1] += next.empty[0]
    empty += next.empty.dropFirst()
    painted += next.painted
  }

  fileprivate func inset(before: Double, after: Double) -> PlayedLengths {
    var inset = PlayedLengths(empty: [before], painted: [])
    inset.append(self)
    inset.append(PlayedLengths(empty: [after], painted: []))
    return inset
  }
}

extension NativeSwiftNodeSnapshot {
  fileprivate func isStack(along axis: PlayedLengths.Axis) -> Bool {
    kind == (axis == .horizontal ? .row : .column)
  }

  fileprivate func playedLengths(along axis: PlayedLengths.Axis) -> PlayedLengths {
    let isHorizontal = axis == .horizontal
    let isExact =
      (isHorizontal ? widthType : heightType) == NativeSwiftDimensionType.exact
    let exactLength = Double(isHorizontal ? widthValue : heightValue)
    let minimum = Double(isHorizontal ? minimumWidth : minimumHeight)
    let before = Double(isHorizontal ? padding.left : padding.top)
    let after = Double(isHorizontal ? padding.right : padding.bottom)

    // The player's minimum takes the padding in.
    if !isPainted {
      return PlayedLengths(
        empty: [isExact ? before + exactLength + after : max(minimum, before + after)],
        painted: [])
    }
    let content =
      isExact || !members.contains(where: \.isPainted)
      ? PlayedLengths(empty: [0, 0], painted: [isExact ? exactLength : 0])
      : stackedLengths(along: axis)
    return content.inset(before: before, after: after)
  }

  /// The shown views inside this one, past the player's own `content` node.
  private var members: [NativeSwiftNodeSnapshot] {
    children.filter { $0.visibility != NativeSwiftVisibility.gone }
      .flatMap { $0.kind == .content ? $0.members : [$0] }
  }

  private func stackedLengths(along axis: PlayedLengths.Axis) -> PlayedLengths {
    let lengths = members.map { $0.playedLengths(along: axis) }
    // Nothing here overlays painted views, so across the axis the first one stands for all.
    guard isStack(along: axis) else { return lengths.first { !$0.painted.isEmpty } ?? .nothing }

    let gap = PlayedLengths(empty: [Double(spacing)], painted: [])
    return lengths.enumerated().reduce(into: .nothing) { joined, member in
      if member.offset > 0 { joined.append(gap) }
      joined.append(member.element)
    }
  }
}

/// A theme's length as a variable of the host, and a document that plays with it.
struct LiveLengthSession {
  static let variableName = "themesLength"
  static let startLength = 12.0

  static func variable(startingAt start: Double = startLength) -> RemoteFloat {
    RemoteFloat(RemoteVariable(variableName, default: start))
  }

  let session: ThemeSession

  init(displayScale: Double = 1, @RemoteViewBuilder content: () -> some RemoteView) throws {
    session = try ThemeSession(
      RemoteDocument(
        width: ThemeSession.documentWidth, height: ThemeSession.documentHeight,
        displayScale: displayScale, content: content))
  }

  /// Whether the document took the host's write.
  func write(_ length: Double, for name: String = variableName) -> Bool {
    session.player.setNamedValue(.float(Float(length)), for: name)
  }

  func hide(_ name: String) -> Bool { session.player.setNamedValue(.integer(0), for: name) }

  func lengths(along axis: PlayedLengths.Axis = .horizontal) throws -> PlayedLengths {
    PlayedLengths(drawnBy: try session.root(in: .light), along: axis)
  }
}

/// What a document's bytes say of its variables and its rows.
enum LiveLengthWire {
  static func variableNames(in document: [UInt8]) throws -> Set<String> {
    Set(
      try WireDocument.load(from: document).operations.compactMap { operation in
        if case .namedVariable(let variable) = operation { variable.name } else { nil }
      })
  }

  static func paddingCount(in document: [UInt8]) throws -> Int {
    try WireDocument.load(from: document).operations.count { operation in
      if case .paddingModifierOperation = operation { true } else { false }
    }
  }

  static func spacingsOfRows(in document: [UInt8]) throws -> [Float] {
    try WireDocument.load(from: document).operations.compactMap { operation in
      if case .rowLayout(let row) = operation { row.spacedBy } else { nil }
    }
  }
}
