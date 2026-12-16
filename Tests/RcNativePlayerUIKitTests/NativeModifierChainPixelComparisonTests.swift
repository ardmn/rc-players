import Foundation
import Testing

@testable import RcNativePlayerCore

/// `ChainPixelComparison` on an input matrix of small pages, and on real goldens.
@Suite struct NativeModifierChainPixelComparisonTests {
  /// A pixel position, `x` its column and `y` its row.
  struct Position: Hashable {
    let x: Int
    let y: Int
  }

  /// One cell of the comparator's input matrix: a golden, a frame of its size, the frame rows
  /// read above and below the golden, and the golden positions the comparator must report.
  struct ComparatorCell: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let golden: [[[UInt8]]]
    let frame: [[[UInt8]]]
    var rowAbove: [[UInt8]] = Page.fillerRow
    var rowBelow: [[UInt8]] = Page.fillerRow
    let reported: Set<Position>
  }

  /// The matrix pages: `width`×`height`, white, with a blue bar over `barColumns`.
  enum Page {
    static let width = 12
    static let height = 4
    static let rows = 0..<height
    static let barColumns = 4..<6
    /// The column right of the bar, where a blended edge goes.
    static let blendColumn = barColumns.upperBound
    /// A column whose 3×3 neighbourhood is white on every golden: a flat pixel.
    static let flatColumn = 9
    /// Two adjacent rows of `flatColumn` a frame changes.
    static let changedFlatRows = [1, 2]
    /// Two adjacent columns of the blend a frame paints only outside the golden's rows.
    static let outsideBlendColumns = [7, 8]

    static let white = ModifierChainDocument.Color.white.rgba
    static let blue = ModifierChainDocument.Color.blue.rgba
    static let transparent: [UInt8] = [0, 0, 0, 0]
    /// Levels a flat golden pixel must get and no more: measured on seed-043 on UIKit.
    static let measuredFlatSlack = 4
    /// Levels a pixel beside an edge must get and no more: measured on seed-065.
    static let measuredEdgeSlack = 39
    /// The first and last columns, where a pixel's neighbourhood is cut by the image's side.
    static let sideColumns = [0, width - 1]
    /// Two diagonal neighbours a frame changes, inside the flat area right of the bar.
    static let diagonalPair = [(x: flatColumn, y: 1), (x: flatColumn + 1, y: 2)]
    /// Blue over white at half coverage: an antialiased edge pixel.
    static let halfBlue: [UInt8] = [128, 128, UInt8.max, UInt8.max]
    /// Red over white at half coverage: an antialiased outline in a colour the page does not use.
    static let halfRed: [UInt8] = [UInt8.max, 128, 128, UInt8.max]
    /// The frame rows outside the golden: a colour no page pixel is close to.
    static let fillerRow = Array(
      repeating: ModifierChainDocument.Color.magenta.rgba, count: width)

    /// One row: `background`, a blue `bar`, and `pixels` by column.
    static func row(
      background: [UInt8] = white, bar: Range<Int> = barColumns, pixels: [Int: [UInt8]] = [:]
    ) -> [[UInt8]] {
      (0..<width).map { column in
        pixels[column] ?? (bar.contains(column) ? blue : background)
      }
    }

    /// `height` copies of `row`, with `changed` rows replaced.
    static func rows(_ row: [[UInt8]], changed: [Int: [[UInt8]]] = [:]) -> [[[UInt8]]] {
      self.rows.map { changed[$0] ?? row }
    }

    /// `columns` on every row.
    static func everyRow(_ columns: some Sequence<Int>) -> Set<Position> {
      Set(columns.flatMap { x in rows.map { Position(x: x, y: $0) } })
    }

    /// `pixel` with its red and green channels raised by `levels`.
    static func lighter(_ pixel: [UInt8], by levels: Int) -> [UInt8] {
      [pixel[0] + UInt8(levels), pixel[1] + UInt8(levels), pixel[2], pixel[3]]
    }

    /// `white` with its colour channels lowered by `levels`.
    static func darkerWhite(by levels: Int) -> [UInt8] {
      white.dropLast().map { $0 - UInt8(levels) } + [UInt8.max]
    }
  }

  /// An image of `rows`, top row first, each row a list of RGBA pixels.
  static func page(rows: [[[UInt8]]]) -> RGBAImage {
    RGBAImage(
      width: rows.first?.count ?? 0, height: rows.count, bytes: rows.flatMap { $0.flatMap { $0 } })
  }

  /// Pixel kind × frame difference (each tolerance, offset, lone or diagonal, an outline in one
  /// image only), and the golden's first and last rows and columns.
  static let matrix: [ComparatorCell] = {
    let (flatSlack, edgeSlack) = (Page.measuredFlatSlack, Page.measuredEdgeSlack)
    let plain = Page.rows(Page.row())
    let flat = Page.flatColumn
    let changedFlat = Set(Page.changedFlatRows.map { Position(x: flat, y: $0) })
    func flatRows(_ pixel: [UInt8], at rows: [Int]) -> [[[UInt8]]] {
      Page.rows(
        Page.row(),
        changed: Dictionary(
          uniqueKeysWithValues: rows.map { ($0, Page.row(pixels: [flat: pixel])) }))
    }
    func bar(_ columns: Range<Int>) -> ComparatorCell {
      ComparatorCell(
        testDescription: "crisp edge, bar \(columns)", golden: plain,
        frame: Page.rows(Page.row(bar: columns)),
        reported: Page.everyRow(Set(Page.barColumns).symmetricDifference(columns)))
    }
    let blended = Page.rows(Page.row(pixels: [Page.blendColumn: Page.halfBlue]))
    func blend(_ pixel: [UInt8], movedBy offset: Int, reported: Set<Position>, _ name: String)
      -> ComparatorCell
    {
      ComparatorCell(
        testDescription: "blended edge, \(name)", golden: blended,
        frame: Page.rows(Page.row(pixels: [Page.blendColumn + offset: pixel])), reported: reported)
    }
    let duplicatedBlend = [Page.blendColumn: Page.halfBlue, Page.blendColumn + 1: Page.halfBlue]
    // A blend step past the flat tolerance and within the edge one.
    let step = (flatSlack + edgeSlack) / 2
    let blendSteps = [
      Page.blendColumn: Page.halfBlue, Page.blendColumn + 1: Page.darkerWhite(by: 2 * step),
    ]
    let blendStepsShiftedRight = [
      Page.blendColumn: Page.lighter(Page.halfBlue, by: step),
      Page.blendColumn + 1: Page.lighter(Page.halfBlue, by: step),
      Page.blendColumn + 2: Page.darkerWhite(by: step),
    ]
    // The duplicated blend with the page pixel past it a step or two steps darker, so only one
    // direction of the comparison can fail the duplicate.
    let duplicatedBlendBesideAStep = duplicatedBlend.merging(
      [Page.blendColumn + 2: Page.darkerWhite(by: step)]) { kept, _ in kept }
    let blendBesideTwoSteps = [
      Page.blendColumn: Page.halfBlue, Page.blendColumn + 2: Page.darkerWhite(by: 2 * step),
    ]
    let outsideBlend = Page.row(
      pixels: Dictionary(uniqueKeysWithValues: Page.outsideBlendColumns.map { ($0, Page.halfBlue) })
    )
    func blendOnFirstOrLastRow(_ goldenRow: Int) -> ComparatorCell {
      let isFirst = goldenRow == Page.rows.lowerBound
      return ComparatorCell(
        testDescription: "blended edge on the golden's \(isFirst ? "first" : "last") row",
        golden: Page.rows(Page.row(), changed: [goldenRow: outsideBlend]), frame: plain,
        rowAbove: isFirst ? outsideBlend : Page.fillerRow,
        rowBelow: isFirst ? Page.fillerRow : outsideBlend,
        reported: Set(Page.outsideBlendColumns.map { Position(x: $0, y: goldenRow) }))
    }
    return [
      ComparatorCell(testDescription: "same page", golden: plain, frame: plain, reported: []),
      ComparatorCell(
        testDescription: "flat, off by the tolerance", golden: plain,
        frame: flatRows(Page.darkerWhite(by: flatSlack), at: Page.changedFlatRows), reported: []),
      ComparatorCell(
        testDescription: "flat, off by one level more", golden: plain,
        frame: flatRows(Page.darkerWhite(by: flatSlack + 1), at: Page.changedFlatRows),
        reported: changedFlat),
      ComparatorCell(
        testDescription: "flat, off by the edge tolerance", golden: plain,
        frame: flatRows(Page.darkerWhite(by: edgeSlack), at: Page.changedFlatRows),
        reported: changedFlat),
      ComparatorCell(
        testDescription: "flat, two diagonal pixels", golden: plain,
        frame: Page.rows(
          Page.row(),
          changed: Dictionary(
            uniqueKeysWithValues: Page.diagonalPair.map {
              ($0.y, Page.row(pixels: [$0.x: Page.blue]))
            })),
        reported: Set(Page.diagonalPair.map { Position(x: $0.x, y: $0.y) })),
      ComparatorCell(
        testDescription: "flat, one lone pixel", golden: plain,
        frame: flatRows(Page.blue, at: [Page.changedFlatRows[0]]), reported: []),
      ComparatorCell(
        testDescription: "flat, two adjacent pixels", golden: plain,
        frame: flatRows(Page.blue, at: Page.changedFlatRows), reported: changedFlat),
      bar(Page.barColumns.lowerBound + 1..<Page.barColumns.upperBound + 1),
      bar(Page.barColumns.lowerBound..<Page.barColumns.upperBound + 1),
      bar(Page.barColumns.lowerBound..<Page.barColumns.upperBound - 1),
      blend(Page.halfBlue, movedBy: 0, reported: [], "same"),
      blend(Page.halfBlue, movedBy: 1, reported: [], "a pixel off"),
      blend(
        Page.halfBlue, movedBy: 2,
        reported: Page.everyRow([Page.blendColumn, Page.blendColumn + 2]), "two pixels off"),
      blend(
        Page.lighter(Page.halfBlue, by: edgeSlack), movedBy: 0, reported: [],
        "off by the tolerance"),
      blend(
        Page.lighter(Page.halfBlue, by: edgeSlack + 1), movedBy: 0,
        reported: Page.everyRow([Page.blendColumn]), "off by one level more"),
      ComparatorCell(
        testDescription: "transparent page, bar a pixel wider",
        golden: Page.rows(Page.row(background: Page.transparent)),
        frame: Page.rows(
          Page.row(
            background: Page.transparent,
            bar: Page.barColumns.lowerBound..<Page.barColumns.upperBound + 1)),
        reported: Page.everyRow([Page.barColumns.upperBound])),
      ComparatorCell(
        testDescription: "blended edge duplicated beside itself", golden: blended,
        frame: Page.rows(Page.row(pixels: duplicatedBlend)),
        reported: Page.everyRow([Page.blendColumn + 1])),
      ComparatorCell(
        testDescription: "blended edge's steps a pixel over, each within the edge tolerance",
        golden: Page.rows(Page.row(pixels: blendSteps)),
        frame: Page.rows(Page.row(pixels: blendStepsShiftedRight)), reported: []),
      ComparatorCell(
        testDescription: "blended edge duplicated beside itself, the page past it a step darker",
        golden: Page.rows(Page.row(pixels: blendBesideTwoSteps)),
        frame: Page.rows(Page.row(pixels: duplicatedBlendBesideAStep)),
        reported: Page.everyRow([Page.blendColumn + 1])),
      ComparatorCell(
        testDescription: "blended edge's duplicate missing, the page past it a step darker",
        golden: Page.rows(Page.row(pixels: duplicatedBlendBesideAStep)),
        frame: Page.rows(Page.row(pixels: blendBesideTwoSteps)),
        reported: Page.everyRow([Page.blendColumn + 1])),
      ComparatorCell(
        testDescription: "blended edge's duplicate missing",
        golden: Page.rows(Page.row(pixels: duplicatedBlend)),
        frame: blended, reported: Page.everyRow([Page.blendColumn + 1])),
      blendOnFirstOrLastRow(Page.rows.lowerBound),
      blendOnFirstOrLastRow(Page.rows.upperBound - 1),
      ComparatorCell(
        testDescription: "extra outline in the frame beside a crisp edge", golden: plain,
        frame: Page.rows(Page.row(pixels: [Page.blendColumn: Page.halfRed])),
        reported: Page.everyRow([Page.blendColumn])),
      ComparatorCell(
        testDescription: "missing outline in the frame beside a crisp edge",
        golden: Page.rows(Page.row(pixels: [Page.blendColumn: Page.halfRed])), frame: plain,
        reported: Page.everyRow([Page.blendColumn])),
      ComparatorCell(
        testDescription: "same-colour blend in the frame beside a crisp edge", golden: plain,
        frame: Page.rows(Page.row(pixels: [Page.blendColumn: Page.halfBlue])),
        reported: Page.everyRow([Page.blendColumn])),
    ]
      + Page.sideColumns.map { side in
        let inward = side == 0 ? 1 : -1
        return ComparatorCell(
          testDescription: "blended edge on column \(side), a pixel inward",
          golden: Page.rows(Page.row(pixels: [side: Page.halfBlue])),
          frame: Page.rows(Page.row(pixels: [side + inward: Page.halfBlue])), reported: [])
      }
  }()

  /// Each matrix cell, with the golden at the frame's top and lower down: the comparator reports
  /// exactly the cell's positions, in frame rows.
  @Test(arguments: matrix, [0, 3])
  func theComparatorReportsExactlyTheCellsPositions(cell: ComparatorCell, rowOffset: Int) throws {
    let frame = Self.page(
      rows: Array(repeating: cell.rowAbove, count: rowOffset) + cell.frame + [cell.rowBelow])

    let mismatches = try ChainPixelComparison.mismatches(
      expected: Self.page(rows: cell.golden), actual: frame, rowOffset: rowOffset)

    let reported = Set(mismatches.map { Position(x: $0.x, y: $0.y) })
    #expect(reported == Set(cell.reported.map { Position(x: $0.x, y: $0.y + rowOffset) }))
  }

  /// A frame of another width, or too short for the golden from its row offset, and a negative
  /// row offset are refused, not read as transparent pixels.
  @Test(arguments: [
    (widthChange: -1, heightChange: 0, rowOffset: 0),
    (widthChange: 1, heightChange: 0, rowOffset: 0),
    (widthChange: 0, heightChange: -1, rowOffset: 0),
    (widthChange: 0, heightChange: 0, rowOffset: 1),
    (widthChange: 0, heightChange: 0, rowOffset: -1),
  ])
  func theComparatorRefusesAFrameThatCannotHoldTheGolden(
    widthChange: Int, heightChange: Int, rowOffset: Int
  ) {
    let golden = Self.page(rows: Page.rows(Page.row()))
    let frame = Self.page(
      rows: Array(
        repeating: Array(repeating: Page.white, count: Page.width + widthChange),
        count: Page.height + heightChange))

    #expect(throws: ChainPixelComparison.FrameCannotHoldTheGolden.self) {
      try ChainPixelComparison.mismatches(expected: golden, actual: frame, rowOffset: rowOffset)
    }
  }

  @Test func theComparatorPassesAGoldenAgainstItself() throws {
    let golden = try ChainGoldenManifest.golden(ChainCell.seed(0).name)

    let mismatches = try ChainPixelComparison.mismatches(expected: golden, actual: golden)

    #expect(mismatches.isEmpty)
  }

  /// The padded canvas golden with its `ChainNode.markSide` square mark moved right by `shift`:
  /// exactly the pixels the move uncovers and the ones it covers are reported.
  @Test func theComparatorFailsAShiftedBlock() throws {
    let golden = try ChainGoldenManifest.golden(
      ChainCell.paddedCanvas(paddingFirst: false, wrapsDrawing: false).name)
    let markColor = ChainCell.paddedCanvasMarkColor.rgba
    let underMark = ChainCell.paddedCanvasRectColor.rgba
    // Any shift smaller than the mark that keeps it inside the rect under it.
    let shift = 3
    let markPixels = (0..<golden.height).flatMap { y in
      (0..<golden.width).filter { golden.pixel(x: $0, y: y) == markColor }.map {
        Position(x: $0, y: y)
      }
    }
    try #require(!markPixels.isEmpty, "the golden shows no mark")
    var shifted = golden
    for pixel in markPixels { shifted.setPixel(x: pixel.x, y: pixel.y, underMark) }
    for pixel in markPixels { shifted.setPixel(x: pixel.x + shift, y: pixel.y, markColor) }

    let mismatches = try ChainPixelComparison.mismatches(expected: golden, actual: shifted)

    let before = Set(markPixels)
    let after = Set(markPixels.map { Position(x: $0.x + shift, y: $0.y) })
    #expect(Set(mismatches.map { Position(x: $0.x, y: $0.y) }) == before.symmetricDifference(after))
  }

  /// AndroidX centres a legacy 1 px border (reserved word 0, as the generator writes it) on the
  /// edge (`legacyDrawing`, BorderModifierOperation.java:322-340 at eea249910d72), so the golden
  /// shows its outer half just outside the box; a frame painting the page there fails there.
  @Test func theComparatorFailsARemovedOnePixelBorder() throws {
    let (golden, box) = try Self.seed7GoldenAndBorderedBox()
    let page = ModifierChainDocument.Color.white.rgba
    let outsideRight = (0...box.height).map { Position(x: box.width, y: $0) }
    let outsideBottom = (0..<box.width).map { Position(x: $0, y: box.height) }
    let borderPixels = outsideRight + outsideBottom
    try #require(borderPixels.allSatisfy { golden.pixel(x: $0.x, y: $0.y) != page })

    var withoutBorder = golden
    for pixel in borderPixels { withoutBorder.setPixel(x: pixel.x, y: pixel.y, page) }

    let mismatches = try ChainPixelComparison.mismatches(expected: golden, actual: withoutBorder)

    #expect(Set(mismatches.map { Position(x: $0.x, y: $0.y) }) == Set(borderPixels))
  }

  /// Seed 7's blended border line copied onto the page beside it, the original kept: one golden
  /// pixel of the line cannot match both, so exactly the copy is reported.
  @Test func theComparatorFailsADuplicatedBorderLine() throws {
    let (golden, box) = try Self.seed7GoldenAndBorderedBox()
    let page = ModifierChainDocument.Color.white.rgba
    let outsideRight = (0...box.height).map { Position(x: box.width, y: $0) }
    let copies = outsideRight.map { Position(x: $0.x + 1, y: $0.y) }
    try #require(copies.allSatisfy { golden.pixel(x: $0.x, y: $0.y) == page })

    var duplicated = golden
    for (line, copy) in zip(outsideRight, copies) {
      duplicated.setPixel(x: copy.x, y: copy.y, golden.pixel(x: line.x, y: line.y))
    }
    let mismatches = try ChainPixelComparison.mismatches(expected: golden, actual: duplicated)

    #expect(Set(mismatches.map { Position(x: $0.x, y: $0.y) }) == Set(copies))
  }

  /// Levels the dashed copy tints the original line and the gaps by: one past `flatTolerance`, so
  /// neither stays matched in place.
  private static let dashedCopyTint = UInt8(ChainPixelComparison.flatTolerance + 1)

  /// Known limitation: seed 7's border line copied beside itself on every other row, the line and
  /// the gaps tinted, reads as antialiasing. A thin line beside an edge stays within the edge
  /// tolerance; the region rule that would catch it failed on cells that match AndroidX.
  @Test func theComparatorMissesADashedCopyOfABorderLine() throws {
    let (golden, box) = try Self.seed7GoldenAndBorderedBox()
    let page = ModifierChainDocument.Color.white.rgba
    let tint = Self.dashedCopyTint
    let tintedGap = [page[0], page[1] - tint, page[2] - tint, page[3]]
    let line = (0...box.height).map { golden.pixel(x: box.width, y: $0) }
    try #require(
      (0...box.height).allSatisfy { golden.pixel(x: box.width + 1, y: $0) == page }
        && line.allSatisfy { $0[1] <= UInt8.max - tint && $0[2] <= UInt8.max - tint })
    var dashed = golden
    for (y, edge) in zip(0...box.height, line) {
      dashed.setPixel(x: box.width, y: y, [edge[0], edge[1] + tint, edge[2] + tint, edge[3]])
      dashed.setPixel(x: box.width + 1, y: y, y.isMultiple(of: 2) ? edge : tintedGap)
    }

    let mismatches = try ChainPixelComparison.mismatches(expected: golden, actual: dashed)

    withKnownIssue("a thin line beside an edge is within the edge tolerance") {
      #expect(!mismatches.isEmpty)
    }
  }

  /// The rows of the thin-line bar: any count over the two rows a lone pixel needs.
  private static let thinLineBarRows = 8
  /// The bar's greys in the golden, by column: page, a dark line, its blend, page, a faint blend,
  /// page, page.
  private static let thinLineBarGolden: [UInt8] = [255, 0, 128, 255, 245, 255, 255]
  /// The bar's greys in the frame: the blend darkened and doubled into the page beside it.
  private static let thinLineBarFrame: [UInt8] = [255, 0, 136, 136, 250, 255, 255]

  /// Known limitation: a thin line's blend copied onto the page beside it, each pixel within the
  /// edge tolerance of a neighbour, is not reported.
  @Test func theComparatorMissesABlendCopiedBesideAThinLine() throws {
    func bar(_ greys: [UInt8]) -> RGBAImage {
      let row = greys.map { [$0, $0, UInt8.max, UInt8.max] }
      return Self.page(rows: Array(repeating: row, count: Self.thinLineBarRows))
    }

    let mismatches = try ChainPixelComparison.mismatches(
      expected: bar(Self.thinLineBarGolden), actual: bar(Self.thinLineBarFrame))

    withKnownIssue("a thin line beside an edge is within the edge tolerance") {
      #expect(!mismatches.isEmpty)
    }
  }

  /// Seed 7's golden and the size of its first child box, at the page's top-left corner, whose
  /// chain starts with a 1 px red rectangular border.
  private static func seed7GoldenAndBorderedBox() throws
    -> (golden: RGBAImage, box: (width: Int, height: Int))
  {
    let cell = ChainCell.seed(7)
    let box = try firstChildBoxWithAOnePixelRedBorder(cell.document.root)
    return (try ChainGoldenManifest.golden(cell.name), box)
  }

  /// The width and height of `page`'s first child, a box whose chain starts with a 1 px red
  /// rectangular border.
  private static func firstChildBoxWithAOnePixelRedBorder(_ page: ChainNode) throws
    -> (width: Int, height: Int)
  {
    guard case .box(_, _, let pageChildren) = page,
      case .box(_, let modifiers, _)? = pageChildren.first,
      case .border(1, .red, .rectangle)? = modifiers.first
    else { throw ChainShapeNotAsExpected() }

    let widths = modifiers.compactMap { if case .width(let side) = $0 { Int(side) } else { nil } }
    let heights = modifiers.compactMap { if case .height(let side) = $0 { Int(side) } else { nil } }
    guard let width = widths.last, let height = heights.last else {
      throw ChainShapeNotAsExpected()
    }
    return (width, height)
  }

  /// Seed 7's document is no longer the shape the border tests need.
  private struct ChainShapeNotAsExpected: Error {}

  /// AndroidX's player paints a document that fails as an opaque black frame (`drawDisable`,
  /// https://cs.android.com/androidx/platform/frameworks/support/+/eea249910d72:compose/remote/remote-player-view/src/main/java/androidx/compose/remote/player/view/platform/RemoteComposeView.java;l=1469
  /// ); no palette colour or blend of them over the white page is black.
  @Test func noGoldenIsAndroidXsErrorFrame() throws {
    let manifest = try ChainGoldenManifest.shared.get()
    let opaqueBlack: [UInt8] = [0, 0, 0, UInt8.max]

    let errorFrames = try manifest.documents.keys.filter { name in
      let golden = try ChainGoldenManifest.golden(name)
      return (0..<golden.height).contains { y in
        (0..<golden.width).contains { x in golden.pixel(x: x, y: y) == opaqueBlack }
      }
    }

    #expect(errorFrames.isEmpty)
  }

  /// Generated cells no known difference touches: two seeds, and on UIKit the tall cell, whose
  /// golden holds only rows from the middle of its document; AppKit cannot open the tall cell.
  static let cellsWithNoKnownDifference: [ChainCell] = {
    // Measured: the cells that need the most flat (seed 43, UIKit) and edge (seed 65) slack.
    let seeds = [43, 65].map(ChainCell.seed)  // lint-ok: R13 measured cells
    let measured = seeds + [ChainCell.tallInsetClip]
    return measured.filter(ChainCell.onThisPlatform.contains)
  }()

  /// A cell no known difference touches, painted by this platform's player, matches its AndroidX
  /// golden from the golden's first row in the frame.
  @MainActor @Test(arguments: cellsWithNoKnownDifference)
  func aCellWithNoKnownDifferencePaintsAsAndroidX(cell: ChainCell) throws {
    let entry = try ChainGoldenManifest.shared.get().entry(for: cell)
    let golden = try ChainGoldenManifest.golden(cell.name)

    let frame = try RGBAImage(ModifierChainPixels.frame(cell.document))

    let mismatches = try ChainPixelComparison.mismatches(
      expected: golden, actual: frame, rowOffset: entry.rowOffset)
    #expect(mismatches.isEmpty)
  }
}
