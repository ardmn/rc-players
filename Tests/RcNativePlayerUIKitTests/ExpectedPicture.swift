import CoreGraphics

/// What the pixels of a page show, one a point, when a picture is drawn in its place.
///
/// Every pixel is judged but one kind: next to an edge between two colours of a bitmap that is made
/// smaller, where the smoothing differs from one drawing quality to another.
struct ExpectedPicture {
  /// The red, green and blue of a pixel, 0...255.
  typealias Channels = SIMD3<Double>

  /// The channels a pixel may have.
  struct Range {
    let least: Channels
    let greatest: Channels

    func accepts(_ painted: Channels) -> Bool {
      all(painted .>= least) && all(painted .<= greatest)
    }
  }

  enum Pixel {
    case page
    /// Partly covered by the picture: its colour by that share, the page by the rest.
    case edge(Range)
    case picture(Range)
    case notJudged
  }

  private static let pageChannel: Double = 255
  /// What rounding and colour conversion may change a channel by.
  private static let conversionTolerance: Double = 20
  /// The same between two colours, where one smoothing also differs from another.
  private static let smoothingTolerance: Double = 32

  private let columns: [Line]
  private let rows: [Line]
  private let alpha: Double

  init(
    _ place: ImagePlace, width: Int, height: Int, alpha: Float,
    edgeSmoothing: EdgeSmoothing = .once
  ) {
    columns = Line.all(
      count: width, bitmapLength: place.bitmap.width,
      picture: (place.picture.minX, place.picture.maxX), box: (place.box.minX, place.box.maxX),
      edgeSmoothing: edgeSmoothing)
    rows = Line.all(
      count: height, bitmapLength: place.bitmap.height,
      picture: (place.picture.minY, place.picture.maxY), box: (place.box.minY, place.box.maxY),
      edgeSmoothing: edgeSmoothing)
    self.alpha = Double(alpha)
  }

  static func isPage(_ painted: Channels) -> Bool {
    painted.min() >= pageChannel - conversionTolerance
  }

  /// Whether row `y` shows the same of the picture as the row above it.
  func expectsRowLikeTheLast(_ y: Int) -> Bool {
    y > 0 && rows[y] == rows[y - 1]
  }

  func pixel(x: Int, y: Int) -> Pixel {
    let column = columns[x]
    let row = rows[y]
    let coverage = column.coverage * row.coverage
    guard coverage > 0 else { return .page }
    guard column.isJudged, row.isJudged else { return .notJudged }

    let range = range(column, row, share: Double(column.paintedShare * row.paintedShare) * alpha)
    return coverage < 1 ? .edge(range) : .picture(range)
  }

  /// The colour at the pixel's centre, or on the way from it to the mixture a linear smoothing
  /// gives: a better smoothing mixes less.
  private func range(_ column: Line, _ row: Line, share: Double) -> Range {
    let centre = Self.quarterChannels[column.centreQuarter][row.centreQuarter]
    var mixture = Channels()
    for columnQuarter in column.quarterShares {
      for rowQuarter in row.quarterShares {
        mixture +=
          Double(columnQuarter.share * rowQuarter.share)
          * Self.quarterChannels[columnQuarter.quarter][rowQuarter.quarter]
      }
    }
    let isMixed = column.quarterShares.count > 1 || row.quarterShares.count > 1
    let tolerance = (isMixed ? Self.smoothingTolerance : Self.conversionTolerance) * alpha
    let page = Channels(repeating: Self.pageChannel)
    let least = page + share * (pointwiseMin(centre, mixture) - page)
    let greatest = page + share * (pointwiseMax(centre, mixture) - page)
    return Range(least: least - tolerance, greatest: greatest + tolerance)
  }

  /// The channels of the bitmap's colours, by quarters of its width and then of its height.
  private static let quarterChannels = PlacementBitmap.quarters.map { column in
    PlacementBitmap.quarters.map { row in
      Channels(PlacementBitmap.colour(column: column, row: row).channels.map { Double($0) })
    }
  }
}

extension ExpectedPicture {
  /// What one column or row of pixels shows of the picture.
  fileprivate struct Line: Equatable {
    /// How much of the smoothing one quarter of the bitmap has.
    struct QuarterShare: Equatable {
      let quarter: Int
      let share: CGFloat
    }

    /// The share of the pixel that the visible picture covers.
    let coverage: CGFloat
    /// The share of the picture's colour in it, by the drawing's smoothing.
    let paintedShare: CGFloat
    /// The quarters of the bitmap within the smoothing, by their shares in it.
    let quarterShares: [QuarterShare]
    let centreQuarter: Int
    let isJudged: Bool

    static func all(
      count: Int, bitmapLength: Int, picture: (start: CGFloat, end: CGFloat),
      box: (start: CGFloat, end: CGFloat), edgeSmoothing: EdgeSmoothing
    ) -> [Line] {
      let isCut = picture.start < box.start || picture.end > box.end
      let bitmapPixel = (picture.end - picture.start) / CGFloat(bitmapLength)
      // Rounding of a length that is the bitmap's own does not make it smaller.
      let isReduced = bitmapPixel < 0.999
      // Linear smoothing reaches half a bitmap pixel to each side; one that reduces, a page pixel.
      let smoothing = isReduced ? 2 : max(1, bitmapPixel)
      let starts = PlacementBitmap.quarterStarts(length: bitmapLength).map {
        picture.start + CGFloat($0) * bitmapPixel
      }
      let ends = starts.dropFirst() + [.infinity]
      // The bitmap's edge pixels go on outside it.
      let quarters = zip([-CGFloat.infinity] + starts.dropFirst(), ends)
      return (0..<count).map { pixel in
        let start = CGFloat(pixel)
        let centre = start + 0.5
        let coverage = max(
          0, min(start + 1, picture.end, box.end) - max(start, picture.start, box.start))
        let shares = quarters.enumerated().compactMap { quarter, edges in
          let overlap =
            min(centre + smoothing / 2, edges.1) - max(centre - smoothing / 2, edges.0)
          let share = overlap / smoothing
          // Less is rounding.
          return share > 0.001 ? QuarterShare(quarter: quarter, share: share) : nil
        }
        let paintedShare: CGFloat =
          switch edgeSmoothing {
          case .twiceWhereUncut where !isCut: coverage * coverage
          case .once, .twiceWhereUncut: coverage
          case .none: coverage.rounded(.up)
          }
        return Line(
          coverage: coverage,
          paintedShare: paintedShare,
          quarterShares: shares,
          centreQuarter: starts.lastIndex { $0 <= centre } ?? 0,
          isJudged: !isReduced || shares.count == 1)
      }
    }
  }
}
