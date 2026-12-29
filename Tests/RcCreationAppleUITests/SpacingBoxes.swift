import RcCreation
@_spi(RemoteComposeController) import RcNativePlayerCore

/// Where a row's members stand and how large a label's symbol is, in points.
struct SpacingBoxes: Equatable, CustomStringConvertible {
  /// The least distance between each two painted neighbours of the view's rows, in order.
  let distances: [Double]
  /// The width and the height of the symbol, where the view has one.
  let symbolSides: [Double]

  var description: String { "distances \(distances), symbol \(symbolSides)" }

  /// The wire carries 32-bit floats, so lengths are compared to a thousandth of a point.
  private static let stepsPerPoint = 1000.0

  private static func rounded(_ length: Double) -> Double {
    (length * stepsPerPoint).rounded() / stepsPerPoint
  }

  init(distances: [Double], symbolSide: Double? = nil) {
    self.distances = distances.map(Self.rounded)
    symbolSides = symbolSide.map { [Self.rounded($0), Self.rounded($0)] } ?? []
  }

  init(drawnBy node: NativeSwiftNodeSnapshot, hasSymbol: Bool) {
    distances = node.shownNodes.flatMap(\.distancesInRow).map { Self.rounded(Double($0)) }
    // A symbol is drawn in a canvas: the box has the side, the drawing is inside it.
    let symbol = hasSymbol ? node.shownNodes.first { $0.kind == .canvas } : nil
    symbolSides =
      symbol.map { [$0.widthValue, $0.heightValue].map { Self.rounded(Double($0)) } } ?? []
  }
}

extension NativeSwiftNodeSnapshot {
  private var isPainted: Bool { shownNodes.contains { !$0.paintedColors.isEmpty } }

  /// The width this box takes at least: its own, or the minimum of a flexible one.
  private var leastWidth: Float {
    widthType == NativeSwiftDimensionType.exact ? widthValue : max(minimumWidth, 0)
  }

  /// The least distance between each two painted members of this row: the row's own spacing and
  /// the empty boxes between them.
  fileprivate var distancesInRow: [Float] {
    guard kind == .row else { return [] }

    var distances: [Float] = []
    var distanceFromLastPainted: Float?
    for member in viewsSideBySide {
      if member.isPainted {
        if let distance = distanceFromLastPainted { distances.append(distance + spacing) }
        distanceFromLastPainted = 0
      } else if let distance = distanceFromLastPainted {
        distanceFromLastPainted = distance + spacing + member.leastWidth
      }
    }
    return distances
  }
}

/// A view as the document a developer encodes.
enum SpacingDocument {
  static func bytes(
    _ view: some RemoteView, displayScale: Double = 1
  ) throws(RemoteEncodingError) -> [UInt8] {
    try RemoteDocument(
      width: ThemeSession.documentWidth, height: ThemeSession.documentHeight,
      displayScale: displayScale
    ) { view }.encode()
  }
}
