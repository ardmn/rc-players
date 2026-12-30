import CoreGraphics
import Foundation
import Testing

@testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

/// The shared layout engine, driven through plain tree nodes and a fake text measurer: every
/// character is 10 points wide and every line 20 points tall, wrapping at the offered width.
///
/// The expectations are the geometry the UIKit renderer produced before the engine was extracted
/// (#399), worked through by hand from its rules.
@Suite struct NativeLayoutEngineTests {
  // MARK: - Linear layouts

  @Test func columnSplitsTheLeftoverBetweenWeights() {
    let root = item(
      .column, id: 1,
      children: [
        fixed(2, width: 40, height: 50),
        item(.box, id: 3) {
          $0.fillWidth()
          $0.heightType = NativeSwiftDimensionType.weight
          $0.heightValue = 1
        },
        item(.box, id: 4) {
          $0.fillWidth()
          $0.heightType = NativeSwiftDimensionType.weight
          $0.heightValue = 1
        },
      ])
    let tree = NativeLayoutEngine().frameTree(root: root, size: CGSize(width: 100, height: 200))
    expectFrame(tree, 2, CGRect(x: 0, y: 0, width: 40, height: 50))
    // 200 less the fixed 50 leaves 150, split 1:1.
    expectFrame(tree, 3, CGRect(x: 0, y: 50, width: 100, height: 75))
    expectFrame(tree, 4, CGRect(x: 0, y: 125, width: 100, height: 75))
  }

  @Test func rowWeightsIgnoreSpacingAndCentreVertically() {
    let root = item(.row, id: 1) {
      $0.spacing = 10
      $0.verticalPositioning = NativeSwiftPositioning.center
    }
    root.layoutChildren = [
      fixed(2, width: 50, height: 20),
      item(.box, id: 3) {
        $0.widthType = NativeSwiftDimensionType.weight
        $0.widthValue = 1
        $0.heightType = NativeSwiftDimensionType.exact
        $0.heightValue = 40
      },
    ]
    let tree = NativeLayoutEngine().frameTree(root: root, size: CGSize(width: 200, height: 100))
    // `spacedBy` is additive: the weight takes all 150 points the fixed child leaves, and the gap
    // is added during placement.
    expectFrame(tree, 2, CGRect(x: 0, y: 40, width: 50, height: 20))
    expectFrame(tree, 3, CGRect(x: 60, y: 30, width: 150, height: 40))
  }

  @Test func rowPlacesRightToLeft() {
    let root = item(
      .row, id: 1, children: [fixed(2, width: 20, height: 10), fixed(3, width: 30, height: 10)])
    let engine = NativeLayoutEngine(context: NativeLayoutContext(layoutDirection: .rightToLeft))
    let tree = engine.frameTree(root: root, size: CGSize(width: 100, height: 10))
    expectFrame(tree, 2, CGRect(x: 80, y: 0, width: 20, height: 10))
    expectFrame(tree, 3, CGRect(x: 50, y: 0, width: 30, height: 10))
  }

  @Test func structuralWrappersAreFlattenedIntoTheirParent() {
    let content = item(
      .content, id: 2, children: [fixed(3, width: 50, height: 20), fixed(4, width: 50, height: 20)])
    let root = item(.row, id: 1, children: [content])
    let tree = NativeLayoutEngine().frameTree(root: root, size: CGSize(width: 200, height: 50))
    #expect(NativeLayoutEngine.isStructural(content.layoutNode))
    #expect(tree.frames.map(\.componentID) == [1, 2, 3, 4])
    expectFrame(tree, 2, CGRect(x: 0, y: 0, width: 200, height: 50))
    expectFrame(tree, 3, CGRect(x: 0, y: 0, width: 50, height: 20))
    expectFrame(tree, 4, CGRect(x: 50, y: 0, width: 50, height: 20))
  }

  @Test func marqueeRowLaysItsContentOutAtItsNaturalWidth() {
    func row(marquee: Bool) -> Item {
      item(.row, id: 1, children: [item(.box, id: 2, children: [fixed(3, width: 150, height: 20)])])
      { $0.marquee = marquee }
    }
    let size = CGSize(width: 100, height: 40)
    // Unbounded along x, as a horizontal scroll is: the wrap-content box keeps its 150 points past
    // the 100-point row, which the renderer clips and slides it under.
    let marquee = NativeLayoutEngine().frameTree(root: row(marquee: true), size: size)
    expectFrame(marquee, 2, CGRect(x: 0, y: 0, width: 150, height: 20))
    // Without the marquee the box is held to the row's 100.
    let plain = NativeLayoutEngine().frameTree(root: row(marquee: false), size: size)
    expectFrame(plain, 2, CGRect(x: 0, y: 0, width: 100, height: 20))
  }

  // MARK: - Text, fill and padding

  @Test func textWrapsWithinItsPaddedContentBox() {
    let text = item(.text, id: 2, text: String(repeating: "a", count: 25)) {
      $0.padding = NativeLayoutInsets(top: 2, left: 5, bottom: 2, right: 5)
    }
    let root = item(.column, id: 1, children: [text])
    let tree = NativeLayoutEngine().frameTree(root: root, size: CGSize(width: 100, height: 300))
    // 90 points of content hold 9 characters a line, so 25 characters take 3 lines.
    expectFrame(tree, 2, CGRect(x: 0, y: 0, width: 100, height: 64))
    #expect(tree.frame(ofComponent: 2)?.contentFrame == CGRect(x: 5, y: 2, width: 90, height: 60))
  }

  @Test func wrapSizeIsTheTextsMeasurement() {
    let text = item(.text, id: 1, text: String(repeating: "a", count: 25))
    let engine = NativeLayoutEngine()
    #expect(
      engine.preferredSize(of: text, in: CGSize(width: 100, height: 300))
        == CGSize(width: 100, height: 60))
    #expect(
      engine.preferredSize(of: text, in: CGSize(width: 1000, height: 300))
        == CGSize(width: 250, height: 20))
  }

  @Test func fillChildrenCoverThePaddedBoxAndFractionsAlign() {
    let root = item(.box, id: 1) {
      $0.padding = NativeLayoutInsets(top: 10, left: 10, bottom: 10, right: 10)
      $0.horizontalPositioning = NativeSwiftPositioning.center
      $0.verticalPositioning = NativeSwiftPositioning.bottom
    }
    root.layoutChildren = [
      item(.box, id: 2) {
        $0.fillWidth()
        $0.fillHeight()
      },
      item(.box, id: 3) {
        $0.fillWidth(fraction: 0.5)
        $0.heightType = NativeSwiftDimensionType.exact
        $0.heightValue = 20
      },
    ]
    let tree = NativeLayoutEngine().frameTree(root: root, size: CGSize(width: 200, height: 100))
    expectFrame(tree, 2, CGRect(x: 10, y: 10, width: 180, height: 80))
    expectFrame(tree, 3, CGRect(x: 55, y: 70, width: 90, height: 20))
  }

  @Test func paddingAndSpacingFollowTheLayoutUnitScale() {
    let root = item(
      .column, id: 1,
      children: [fixed(2, width: 10, height: 10), fixed(3, width: 10, height: 10)]
    ) {
      $0.padding = NativeLayoutInsets(top: 5, left: 5, bottom: 0, right: 0)
      $0.spacing = 4
    }
    let engine = NativeLayoutEngine(context: NativeLayoutContext(layoutUnitScale: 2))
    let tree = engine.frameTree(root: root, size: CGSize(width: 100, height: 100))
    expectFrame(tree, 2, CGRect(x: 10, y: 10, width: 10, height: 10))
    expectFrame(tree, 3, CGRect(x: 10, y: 28, width: 10, height: 10))
  }

  // MARK: - Scroll measurement

  /// The default scrolled column: two short rows, then a tall last row, in a shorter viewport.
  private static let shortRowHeight: CGFloat = 50
  private static let lastRowHeight: CGFloat = 300
  private static let viewportHeight: CGFloat = 100
  /// Any width: the column scrolls vertically.
  private static let rowWidth: CGFloat = 10

  private func row(
    _ id: Int, width: CGFloat = NativeLayoutEngineTests.rowWidth,
    height: CGFloat = NativeLayoutEngineTests.shortRowHeight
  ) -> Item {
    fixed(id, width: width, height: height)
  }

  /// What the layout measures of a vertically scrolled column of `children` (by default two short
  /// rows and a tall one) in a viewport `viewportHeight` tall.
  private func scrolledColumnMeasurement(
    children: [Item]? = nil, viewportHeight: CGFloat = NativeLayoutEngineTests.viewportHeight,
    _ configure: (inout NativeLayoutNode) -> Void = { _ in }
  ) -> NativeSwiftScrollMeasurement? {
    let defaultChildren = [row(2), row(3), row(4, height: Self.lastRowHeight)]
    let column = item(.column, id: 1, children: children ?? defaultChildren) {
      $0.scrollDirection = .vertical
      configure(&$0)
    }
    return NativeLayoutEngine().arrange(
      column, in: CGRect(x: 0, y: 0, width: Self.rowWidth, height: viewportHeight)
    ).scrollMeasurement
  }

  /// AndroidX `ScrollModifierOperation.layout` caps the travel at the last child only when the
  /// modifier holds a touch expression; otherwise it is the whole overflow.
  @Test func onlyATouchExpressionCapsTheTravelAtTheLastChild() throws {
    let content = 2 * Self.shortRowHeight + Self.lastRowHeight
    let lastRowStart = 2 * Self.shortRowHeight

    let plain = try #require(scrolledColumnMeasurement())
    let dragged = try #require(scrolledColumnMeasurement { $0.scrollHasTouchExpression = true })

    #expect(plain.contentDimension == Float(content))
    #expect(plain.maximumOffset == Float(content - Self.viewportHeight))
    #expect(dragged.maximumOffset == Float(lastRowStart))
  }

  /// AndroidX caps at its last child component whatever its visibility, and its column leaves a
  /// GONE child where the visible ones end, past any overflow: a GONE last child caps nothing.
  @Test func aGoneLastChildDoesNotCapTheTravel() throws {
    let goneLast = fixed(4, width: Self.rowWidth, height: Self.shortRowHeight) {
      $0.visibility = NativeSwiftVisibility.gone
    }
    let visibleContent = Self.shortRowHeight + Self.lastRowHeight

    let measured = try #require(
      scrolledColumnMeasurement(
        children: [row(2), row(3, height: Self.lastRowHeight), goneLast]
      ) { $0.scrollHasTouchExpression = true })

    #expect(measured.contentDimension == Float(visibleContent))
    #expect(measured.maximumOffset == Float(visibleContent - Self.viewportHeight))
  }

  /// AndroidX's host dimension is the scroll's length within its padding, and its content is the
  /// children's.
  @Test func aScrollsPaddingShortensItsViewportNotItsContent() throws {
    let padding = NativeLayoutInsets(top: 15, left: 0, bottom: 5, right: 0)
    let content = 2 * Self.shortRowHeight + Self.lastRowHeight
    let viewport = Self.viewportHeight - padding.top - padding.bottom

    let padded = try #require(scrolledColumnMeasurement { $0.padding = padding })

    #expect(padded.hostDimension == Float(viewport))
    #expect(padded.contentDimension == Float(content))
    #expect(padded.maximumOffset == Float(content - viewport))
  }

  /// An offset modifier moves a child's paint, not its layout, so the content keeps its length.
  @Test func anOffsetChildDoesNotLengthenTheContent() throws {
    let movedDown = fixed(3, width: Self.rowWidth, height: Self.shortRowHeight) {
      $0.offset.y = 30
    }
    let measured = try #require(
      scrolledColumnMeasurement(
        children: [row(2), movedDown], viewportHeight: Self.shortRowHeight))

    #expect(measured.contentDimension == Float(2 * Self.shortRowHeight))
  }

  /// A column scrolled across its axis centers a child wider than the viewport; AndroidX's content
  /// is still the child's whole width.
  @Test func aCenteredChildWiderThanTheViewportIsTheContentLength() throws {
    let childWidth = 3 * Self.viewportHeight
    let wide = fixed(2, width: childWidth, height: Self.shortRowHeight)
    let column = item(.column, id: 1, children: [wide]) {
      $0.scrollDirection = .horizontal
      $0.horizontalPositioning = NativeSwiftPositioning.center
    }

    let measured = try #require(
      NativeLayoutEngine().arrange(
        column, in: CGRect(x: 0, y: 0, width: Self.viewportHeight, height: Self.shortRowHeight)
      ).scrollMeasurement)

    #expect(measured.contentDimension == Float(childWidth))
    #expect(measured.maximumOffset == Float(childWidth - Self.viewportHeight))
  }

  /// Right to left, a pager starts at its right edge, so a dragged pager still stops where its
  /// last page starts, as it does left to right, and its content is the pages' length.
  @Test func aRightToLeftPagerStopsWhereItsLastPageStarts() throws {
    let pageCount = 4
    let pageWidth: CGFloat = 240
    let viewportWidth = pageWidth / 2
    let pages = (0..<pageCount).map { fixed(2 + $0, width: pageWidth, height: Self.rowWidth) }
    let pager = item(.row, id: 1, children: pages) {
      $0.scrollDirection = .horizontal
      $0.scrollHasTouchExpression = true
    }
    let lastPageStart = CGFloat(pageCount - 1) * pageWidth

    let measured = try #require(
      NativeLayoutEngine(context: NativeLayoutContext(layoutDirection: .rightToLeft)).arrange(
        pager, in: CGRect(x: 0, y: 0, width: viewportWidth, height: Self.rowWidth)
      ).scrollMeasurement)

    #expect(measured.contentDimension == Float(CGFloat(pageCount) * pageWidth))
    #expect(measured.maximumOffset == Float(lastPageStart))
  }

  /// Right to left, content that fits hugs the right edge; its length is still the children's.
  @Test func rightToLeftContentThatFitsIsTheChildrensLength() throws {
    let childWidth: CGFloat = 20
    let viewportWidth = 5 * childWidth
    let scrolledRow = item(
      .row, id: 1, children: [row(2, width: childWidth), row(3, width: childWidth)]
    ) {
      $0.scrollDirection = .horizontal
    }

    let measured = try #require(
      NativeLayoutEngine(context: NativeLayoutContext(layoutDirection: .rightToLeft)).arrange(
        scrolledRow, in: CGRect(x: 0, y: 0, width: viewportWidth, height: Self.rowWidth)
      ).scrollMeasurement)

    #expect(measured.contentDimension == Float(2 * childWidth))
    #expect(measured.maximumOffset == 0)
  }

  // MARK: - Scroll measurement: ports of the AndroidX tests that pin it

  // Ports at androidx-main 66ea9cc404a4; values from each source's assertion or `.layout` golden
  // (<https://android.googlesource.com/platform/frameworks/support/+/66ea9cc404a424fed77dbc050d7e6d3143ec8a6f/compose/remote/remote-creation/tests/>).

  /// What the layout measures of a column (vertical) or row (horizontal) of `children` filling
  /// `viewport`; AndroidX's `verticalScroll()` always writes a touch expression.
  private func draggedScroll(
    _ direction: NativeSwiftScrollDirection, viewport: CGSize, children: [Item]
  ) throws -> NativeSwiftScrollMeasurement {
    try #require(
      NativeLayoutEngine().arrange(
        scrolledContainer(direction, id: 1, children: children),
        in: CGRect(origin: .zero, size: viewport)
      ).scrollMeasurement)
  }

  /// A column (vertical) or row (horizontal) scrolled with a touch expression.
  private func scrolledContainer(
    _ direction: NativeSwiftScrollDirection, id: Int, children: [Item]
  ) -> Item {
    item(direction == .vertical ? .column : .row, id: id, children: children) {
      $0.scrollDirection = direction
      $0.scrollHasTouchExpression = true
    }
  }

  /// A golden's `ScrollModifierOperation` line. Its `maxScrollValue` is the uncapped overflow,
  /// which is the loaded `max` in every port: no last child starts before the overflow.
  fileprivate struct GoldenScroll: Equatable {
    let hostDimension: Float
    let contentDimension: Float
    let maxScrollValue: Float
  }

  /// `count` squares `side` long from component `firstID`, as the goldens' `box(size(side))` loops.
  private func squares(_ count: Int, side: CGFloat, firstID: Int) -> [Item] {
    (0..<count).map { fixed(firstID + $0, width: side, height: side) }
  }

  /// The `LayoutScrollTest` goldens' document size (`width: 1000`, `height: 1000`).
  private static let goldenSide: CGFloat = 1000
  private static let goldenViewport = CGSize(width: goldenSide, height: goldenSide)
  /// `for (i in 0 until 10) { box(Modifier.size(200)) }` in the click, nested goldens.
  private static let squareCount = 10
  private static let squareSide: CGFloat = 200

  /// Port of `ScrollModifierOperationTest.dragBeyondEndOfContent_stopsAtMaxScrollPosition`: the
  /// `max` its drag is clamped to; the last box's start (400) does not cap it
  /// (<https://android.googlesource.com/platform/frameworks/support/+/66ea9cc404a424fed77dbc050d7e6d3143ec8a6f/compose/remote/remote-player-view/src/test/java/androidx/compose/remote/core/operations/layout/modifiers/ScrollModifierOperationTest.kt#168>).
  @Test func aDragStopsAtTheColumnsOverflow() throws {
    // "500px of content in a 200px container": five 200 by 100 boxes in a 200 by 200 column.
    let container: CGFloat = 200
    let boxHeight: CGFloat = 100
    let boxCount = 5
    let stoppedAt: Float = 300
    let boxes = (0..<boxCount).map { fixed(2 + $0, width: container, height: boxHeight) }

    let measured = try draggedScroll(
      .vertical, viewport: CGSize(width: container, height: container), children: boxes)

    #expect(measured.maximumOffset == stoppedAt)
  }

  /// Port of `LayoutScrollTest.testVerticalScrollClick`
  /// (<https://android.googlesource.com/platform/frameworks/support/+/66ea9cc404a424fed77dbc050d7e6d3143ec8a6f/compose/remote/remote-creation/src/jvmTest/java/androidx/compose/remote/core/LayoutScrollTest.kt#41>).
  @Test func aScrolledColumnMeasuresItsChildrensHeights() throws {
    let measured = try draggedScroll(
      .vertical, viewport: Self.goldenViewport,
      children: squares(Self.squareCount, side: Self.squareSide, firstID: 2))

    #expect(
      GoldenScroll(measured)
        == GoldenScroll(hostDimension: 1000, contentDimension: 2000, maxScrollValue: 1000))
  }

  /// Port of `LayoutScrollTest.testHorizontalScrollClick`
  /// (<https://android.googlesource.com/platform/frameworks/support/+/66ea9cc404a424fed77dbc050d7e6d3143ec8a6f/compose/remote/remote-creation/src/jvmTest/java/androidx/compose/remote/core/LayoutScrollTest.kt#86>).
  @Test func aScrolledRowMeasuresItsChildrensWidths() throws {
    let measured = try draggedScroll(
      .horizontal, viewport: Self.goldenViewport,
      children: squares(Self.squareCount, side: Self.squareSide, firstID: 2))

    #expect(
      GoldenScroll(measured)
        == GoldenScroll(hostDimension: 1000, contentDimension: 2000, maxScrollValue: 1000))
  }

  /// Port of `LayoutScrollTest.testNestedScrolling`: a 600 by 200 scrolled row between two 600
  /// squares in a scrolled column, each measured in the frame the layout gives it
  /// (<https://android.googlesource.com/platform/frameworks/support/+/66ea9cc404a424fed77dbc050d7e6d3143ec8a6f/compose/remote/remote-creation/src/jvmTest/java/androidx/compose/remote/core/LayoutScrollTest.kt#131>).
  @Test func aNestedScrollMeasuresWithinItsOwnFrame() throws {
    let outerSquare: CGFloat = 600
    let rowID = 3
    let row = item(
      .row, id: rowID,
      children: squares(Self.squareCount, side: Self.squareSide, firstID: rowID + 2)
    ) {
      $0.scrollDirection = .horizontal
      $0.scrollHasTouchExpression = true
      $0.widthType = NativeSwiftDimensionType.exact
      $0.widthValue = outerSquare
      $0.heightType = NativeSwiftDimensionType.exact
      $0.heightValue = Self.squareSide
    }
    let column = scrolledContainer(
      .vertical, id: 1,
      children: [
        fixed(2, width: outerSquare, height: outerSquare), row,
        fixed(rowID + 1, width: outerSquare, height: outerSquare),
      ])
    let engine = NativeLayoutEngine()

    let outer = try #require(
      engine.arrange(column, in: CGRect(origin: .zero, size: Self.goldenViewport))
        .scrollMeasurement)
    let rowFrame = try #require(
      engine.frameTree(root: column, size: Self.goldenViewport).frame(ofComponent: rowID)?.frame)
    let inner = try #require(engine.arrange(row, in: rowFrame).scrollMeasurement)

    #expect(
      GoldenScroll(outer)
        == GoldenScroll(hostDimension: 1000, contentDimension: 1400, maxScrollValue: 400))
    #expect(
      GoldenScroll(inner)
        == GoldenScroll(hostDimension: 600, contentDimension: 2000, maxScrollValue: 1400))
  }

  /// Port of `LayoutScrollTest.testFlingScroll`: its only child starts at 0, where
  /// `getMaxScrollPosition` caps nothing
  /// (<https://android.googlesource.com/platform/frameworks/support/+/66ea9cc404a424fed77dbc050d7e6d3143ec8a6f/compose/remote/remote-creation/src/jvmTest/java/androidx/compose/remote/core/LayoutScrollTest.kt#196>).
  @Test func aLastChildAtTheStartCapsNothing() throws {
    let tallBox = fixed(2, width: 600, height: 2000)

    let measured = try draggedScroll(.vertical, viewport: Self.goldenViewport, children: [tallBox])

    #expect(
      GoldenScroll(measured)
        == GoldenScroll(hostDimension: 1000, contentDimension: 2000, maxScrollValue: 1000))
  }

  private static let fillerID = 2

  /// The `LayoutScrollTest` fill-parent document along `direction`: a filler of `fraction` of the
  /// viewport, then a box 1000 long and 600 across; the filler's frame and the measurement.
  private func viewportFillerScroll(_ direction: NativeSwiftScrollDirection, fraction: CGFloat = 1)
    throws -> (measured: NativeSwiftScrollMeasurement, fillerFrame: CGRect?)
  {
    let vertical = direction == .vertical
    let filler = item(.box, id: Self.fillerID) {
      if vertical {
        $0.heightType = NativeSwiftDimensionType.fillParentMaxHeight
        $0.heightValue = fraction
        $0.fillWidth()
      } else {
        $0.widthType = NativeSwiftDimensionType.fillParentMaxWidth
        $0.widthValue = fraction
        $0.fillHeight()
      }
    }
    let longBox = fixed(
      Self.fillerID + 1, width: vertical ? 600 : 1000, height: vertical ? 1000 : 600)
    let container = scrolledContainer(direction, id: 1, children: [filler, longBox])
    let engine = NativeLayoutEngine()
    let measured = try #require(
      engine.arrange(container, in: CGRect(origin: .zero, size: Self.goldenViewport))
        .scrollMeasurement)
    let fillerFrame = engine.frameTree(root: container, size: Self.goldenViewport)
      .frame(ofComponent: Self.fillerID)?.frame
    return (measured, fillerFrame)
  }

  /// Port of `LayoutScrollTest.testFillParentViewport`
  /// (<https://android.googlesource.com/platform/frameworks/support/+/66ea9cc404a424fed77dbc050d7e6d3143ec8a6f/compose/remote/remote-creation/src/jvmTest/java/androidx/compose/remote/core/LayoutScrollTest.kt#230>).
  @Test func aFillParentHeightChildIsTheViewportTall() throws {
    let (measured, fillerFrame) = try viewportFillerScroll(.vertical)

    #expect(fillerFrame?.height == Self.goldenSide)
    #expect(
      GoldenScroll(measured)
        == GoldenScroll(hostDimension: 1000, contentDimension: 2000, maxScrollValue: 1000))
  }

  /// Port of `LayoutScrollTest.testFillParentMaxWidthHorizontal`
  /// (<https://android.googlesource.com/platform/frameworks/support/+/66ea9cc404a424fed77dbc050d7e6d3143ec8a6f/compose/remote/remote-creation/src/jvmTest/java/androidx/compose/remote/core/LayoutScrollTest.kt#256>).
  @Test func aFillParentWidthChildIsTheViewportWide() throws {
    let (measured, fillerFrame) = try viewportFillerScroll(.horizontal)

    #expect(fillerFrame?.width == Self.goldenSide)
    #expect(
      GoldenScroll(measured)
        == GoldenScroll(hostDimension: 1000, contentDimension: 2000, maxScrollValue: 1000))
  }

  /// Port of `LayoutScrollTest.testFillParentMaxFraction`. The engine applies a main-axis fill
  /// fraction twice (0.5 of 0.5), which only the filler and the content show
  /// (<https://android.googlesource.com/platform/frameworks/support/+/66ea9cc404a424fed77dbc050d7e6d3143ec8a6f/compose/remote/remote-creation/src/jvmTest/java/androidx/compose/remote/core/LayoutScrollTest.kt#306>).
  @Test func aFillParentFractionIsThatFractionOfTheViewport() throws {
    let half: CGFloat = 0.5
    let golden = GoldenScroll(hostDimension: 1000, contentDimension: 1500, maxScrollValue: 500)

    let (measured, fillerFrame) = try viewportFillerScroll(.vertical, fraction: half)

    #expect(measured.hostDimension == golden.hostDimension)
    withKnownIssue("a main-axis fill fraction is applied twice") {
      #expect(fillerFrame?.height == Self.goldenSide * half)
      #expect(GoldenScroll(measured) == golden)
    }
  }

  /// The `LayoutTest.testComponentsValues` document: eleven 100 squares and a 10 square in a 300 by
  /// 200 scroll. The square's `computePosition` runs only in a box, never in a column or row.
  private func componentsValuesScroll(_ direction: NativeSwiftScrollDirection) throws
    -> NativeSwiftScrollMeasurement
  {
    let squareCount = 11
    let firstID = 2
    let children =
      squares(squareCount, side: 100, firstID: firstID)
      + [fixed(firstID + squareCount, width: 10, height: 10)]
    return try draggedScroll(
      direction, viewport: CGSize(width: 300, height: 200), children: children)
  }

  /// Port of `LayoutTest.testComponentsValues3`
  /// (<https://android.googlesource.com/platform/frameworks/support/+/66ea9cc404a424fed77dbc050d7e6d3143ec8a6f/compose/remote/remote-creation/src/jvmTest/java/androidx/compose/remote/core/LayoutTest.kt#595>).
  @Test func aShortColumnScrollsOverAllItsChildren() throws {
    let measured = try componentsValuesScroll(.vertical)

    #expect(
      GoldenScroll(measured)
        == GoldenScroll(hostDimension: 200, contentDimension: 1110, maxScrollValue: 910))
  }

  /// Port of `LayoutTest.testComponentsValues4`
  /// (<https://android.googlesource.com/platform/frameworks/support/+/66ea9cc404a424fed77dbc050d7e6d3143ec8a6f/compose/remote/remote-creation/src/jvmTest/java/androidx/compose/remote/core/LayoutTest.kt#633>).
  @Test func aNarrowRowScrollsOverAllItsChildren() throws {
    let measured = try componentsValuesScroll(.horizontal)

    #expect(
      GoldenScroll(measured)
        == GoldenScroll(hostDimension: 300, contentDimension: 1110, maxScrollValue: 810))
  }

  // MARK: - Collapsible

  @Test func collapsibleColumnHidesTheChildrenThatDoNotFit() {
    let root = item(
      .column, id: 1,
      children: [fixed(2, width: 100, height: 30), fixed(3, width: 100, height: 30)]
    ) { $0.isCollapsible = true }
    let tree = NativeLayoutEngine().frameTree(root: root, size: CGSize(width: 100, height: 50))
    expectFrame(tree, 2, CGRect(x: 0, y: 0, width: 100, height: 30))
    #expect(tree.frame(ofComponent: 1)?.isHidden == false)
    #expect(tree.frame(ofComponent: 2)?.isHidden == false)
    #expect(tree.frame(ofComponent: 3)?.isHidden == true)
  }

  @Test func collapsibleColumnThatKeepsNothingIsGone() {
    let root = item(
      .column, id: 1,
      children: [fixed(2, width: 100, height: 30), fixed(3, width: 100, height: 30)]
    ) { $0.isCollapsible = true }
    let engine = NativeLayoutEngine()
    let tree = engine.frameTree(root: root, size: CGSize(width: 100, height: 20))
    #expect(tree.frames.allSatisfy { $0.isHidden })
    #expect(engine.preferredSize(of: root, in: CGSize(width: 100, height: 20)) == .zero)
  }

  @Test func descendantsOfAGoneContainerAreHidden() {
    let gone = item(
      .column, id: 2,
      children: [item(.row, id: 3, children: [fixed(4, width: 10, height: 10)])]
    ) { $0.visibility = NativeSwiftVisibility.gone }
    let root = item(.column, id: 1, children: [gone, fixed(5, width: 10, height: 10)])
    let tree = NativeLayoutEngine().frameTree(root: root, size: CGSize(width: 100, height: 100))
    #expect(tree.frame(ofComponent: 1)?.isHidden == false)
    #expect(tree.frame(ofComponent: 2)?.isHidden == true)
    #expect(tree.frame(ofComponent: 3)?.isHidden == true)
    #expect(tree.frame(ofComponent: 4)?.isHidden == true)
    #expect(tree.frame(ofComponent: 5)?.isHidden == false)
  }

  // MARK: - Flow

  @Test func flowWrapsOntoFurtherLines() {
    let root = item(
      .row, id: 1,
      children: (2...4).map { fixed($0, width: 40, height: 20) }
    ) { $0.flowMaximumItems = 0 }
    let engine = NativeLayoutEngine()
    let tree = engine.frameTree(root: root, size: CGSize(width: 100, height: 100))
    expectFrame(tree, 2, CGRect(x: 0, y: 0, width: 40, height: 20))
    expectFrame(tree, 3, CGRect(x: 40, y: 0, width: 40, height: 20))
    expectFrame(tree, 4, CGRect(x: 0, y: 20, width: 40, height: 20))
    #expect(
      engine.preferredSize(of: root, in: CGSize(width: 100, height: 100))
        == CGSize(width: 80, height: 40))
  }

  @Test func flowDiscardsWhatItsLineCapCannotHold() {
    let root = item(
      .row, id: 1,
      children: (2...4).map { fixed($0, width: 40, height: 20) }
    ) {
      $0.flowMaximumItems = 0
      $0.flowMaximumLines = 1
    }
    let tree = NativeLayoutEngine().frameTree(root: root, size: CGSize(width: 100, height: 100))
    #expect(tree.frame(ofComponent: 2)?.isHidden == false)
    #expect(tree.frame(ofComponent: 3)?.isHidden == false)
    #expect(tree.frame(ofComponent: 4)?.isHidden == true)
  }

  // MARK: - FitBox

  /// Measure version 4 (this engine's default context): the box overrides an alternative's own
  /// visibility. Version 5 does not — `NativeCompositionalLayoutTests` covers that.
  @Test func fitBoxShowsTheFirstAlternativeThatFits() {
    let root = item(
      .box, id: 1,
      children: [
        fixed(2, width: 150, height: 20),
        // An alternative's own visibility modifier is the document's switch, not the box's.
        fixed(3, width: 80, height: 20) { $0.visibility = NativeSwiftVisibility.gone },
      ]
    ) { $0.componentKind = "FitBoxLayout" }
    let engine = NativeLayoutEngine()
    let tree = engine.frameTree(root: root, size: CGSize(width: 100, height: 50))
    #expect(tree.frame(ofComponent: 1)?.isHidden == false)
    #expect(tree.frame(ofComponent: 2)?.isHidden == true)
    #expect(tree.frame(ofComponent: 3)?.isHidden == false)
    expectFrame(tree, 3, CGRect(x: 0, y: 0, width: 80, height: 20))
    #expect(
      engine.preferredSize(of: root, in: CGSize(width: 100, height: 50))
        == CGSize(width: 80, height: 20))
    let arrangement = engine.arrange(root, in: CGRect(x: 0, y: 0, width: 100, height: 50))
    #expect(arrangement.visibilityChanges.allSatisfy { $0.isFitBoxAlternative })
  }

  @Test func fitBoxWithNothingThatFitsIsGone() {
    let root = item(.box, id: 1, children: [fixed(2, width: 150, height: 20)]) {
      $0.componentKind = "FitBoxLayout"
    }
    let engine = NativeLayoutEngine()
    let tree = engine.frameTree(root: root, size: CGSize(width: 100, height: 50))
    #expect(tree.frame(ofComponent: 1)?.isHidden == true)
    #expect(engine.preferredSize(of: root, in: CGSize(width: 100, height: 50)) == .zero)
  }

  // MARK: - Measurement cache

  @Test func measurementsAreCachedPerConstraint() {
    let text = item(.text, id: 1, text: "abc")
    let engine = NativeLayoutEngine()
    _ = engine.preferredSize(of: text, in: CGSize(width: 100, height: 100))
    _ = engine.preferredSize(of: text, in: CGSize(width: 100, height: 100))
    #expect(text.measurements == 1)
    _ = engine.preferredSize(of: text, in: CGSize(width: 50, height: 100))
    #expect(text.measurements == 2)
    text.layoutCache.removeAll()
    _ = engine.preferredSize(of: text, in: CGSize(width: 100, height: 100))
    #expect(text.measurements == 3)
  }

  // MARK: - Layout computations

  /// AndroidX's `BoxLayout` and `TextInputLayout`, which extends it and keeps its measure and
  /// layout passes (TextInputLayout.java:70, BoxLayout.java:126/150/191 at eea249910d72).
  static let boxLayoutClasses = ["BoxLayout", "TextInputLayout"]

  @Test(arguments: boxLayoutClasses)
  func boxRunsItsChildsLayoutComputations(componentKind: String) {
    let child = fixed(2, width: 20, height: 10) {
      $0.layoutComputes = [Self.halfParentWidth(), Self.endAlignedWithInset(10)]
    }
    let root = item(.box, id: 1, children: [child]) {
      $0.componentKind = componentKind
      $0.horizontalPositioning = NativeSwiftPositioning.center
      $0.verticalPositioning = NativeSwiftPositioning.center
    }
    let tree = NativeLayoutEngine().frameTree(root: root, size: CGSize(width: 200, height: 100))
    // Measured 20 wide, the measure computation makes it half the box's 200; centring puts it at
    // y 45, and the position computation moves x to 200 - 100 - 10.
    expectFrame(tree, 2, CGRect(x: 90, y: 45, width: 100, height: 10))
  }

  @Test(arguments: boxLayoutClasses)
  func wrappingBoxSizesToTheComputedChild(componentKind: String) {
    let child = fixed(2, width: 20, height: 10) { $0.layoutComputes = [Self.halfParentWidth()] }
    let box = item(.box, id: 1, children: [child]) { $0.componentKind = componentKind }
    let engine = NativeLayoutEngine()
    #expect(
      engine.preferredSize(of: box, in: CGSize(width: 160, height: 100))
        == CGSize(width: 80, height: 10))
  }

  /// A position computation sees the child aligned in the layout direction and its result is where
  /// the child goes: right to left does not mirror it again, under measure version 4
  /// (`arrangeOverlay`) and 5 (`measureBox`, where only the UIKit host lays out right to left).
  @Test(arguments: [
    NativeSwiftMeasureVersion.enforceConstraints, NativeSwiftMeasureVersion.compositional,
  ])
  func aComputedPositionIsNotMirroredRightToLeft(measureVersion: Int) {
    func sized(_ width: Float, _ height: Float) -> [NativeSwiftLayoutModifier] {
      [
        .dimension(horizontal: true, type: NativeSwiftDimensionType.exact, value: width),
        .dimension(horizontal: false, type: NativeSwiftDimensionType.exact, value: height),
      ]
    }
    for direction in [NativeLayoutDirection.leftToRight, .rightToLeft] {
      let child = fixed(2, width: 20, height: 10) {
        $0.measureVersion = measureVersion
        $0.layoutModifiers = sized(20, 10)
        $0.layoutComputes = [Self.endAlignedWithInset(10)]
      }
      let root = item(.box, id: 1, children: [child]) {
        $0.componentKind = "BoxLayout"
        $0.measureVersion = measureVersion
        $0.layoutModifiers = sized(200, 100)
      }
      let engine = NativeLayoutEngine(
        context: NativeLayoutContext(layoutDirection: direction, honoursMeasureVersion: true))
      let tree = engine.frameTree(root: root, size: CGSize(width: 200, height: 100))
      // x = 200 - 20 - 10 whichever way the box aligned the child first.
      expectFrame(tree, 2, CGRect(x: 170, y: 0, width: 20, height: 10))
    }
  }

  @Test func layoutComputationsAreInertOutsideABox() {
    // The reference's row never calls `applyComputedLayout`.
    let child = fixed(2, width: 20, height: 10) {
      $0.layoutComputes = [Self.halfParentWidth(), Self.endAlignedWithInset(10)]
    }
    let root = item(.row, id: 1, children: [child]) { $0.componentKind = "RowLayout" }
    let tree = NativeLayoutEngine().frameTree(root: root, size: CGSize(width: 200, height: 100))
    expectFrame(tree, 2, CGRect(x: 0, y: 0, width: 20, height: 10))
  }

  @Test func canvasWithCanvasContentFillsAndSkipsComputations() {
    // `CanvasLayout` with a `CanvasContent` sizes every child to its content and never calls
    // `applyComputedLayout`; without one it lays its children out as `BoxLayout` does.
    func canvas(hasCanvasContent: Bool) -> Item {
      let child = fixed(2, width: 20, height: 10) {
        $0.layoutComputes = [Self.halfParentWidth(), Self.endAlignedWithInset(10)]
      }
      return item(.canvas, id: 1, children: [child]) {
        $0.componentKind = "CanvasLayout"
        $0.drawsContent = true
        $0.hasCanvasContent = hasCanvasContent
      }
    }
    let engine = NativeLayoutEngine()
    let size = CGSize(width: 200, height: 100)
    let filled = engine.frameTree(root: canvas(hasCanvasContent: true), size: size)
    expectFrame(filled, 2, CGRect(x: 0, y: 0, width: 200, height: 100))
    #expect(engine.preferredSize(of: canvas(hasCanvasContent: true), in: size).width == 20)
    let boxed = engine.frameTree(root: canvas(hasCanvasContent: false), size: size)
    expectFrame(boxed, 2, CGRect(x: 90, y: 0, width: 100, height: 10))
    #expect(engine.preferredSize(of: canvas(hasCanvasContent: false), in: size).width == 100)
  }

  @Test func canvasWithoutCanvasContentAlignsAPlainChild() {
    // Without a `CanvasContent` the canvas is a box: a child with no computation keeps its
    // measured size and is aligned rather than stretched to the canvas.
    func canvas(hasCanvasContent: Bool) -> Item {
      item(.canvas, id: 1, children: [fixed(2, width: 20, height: 10)]) {
        $0.componentKind = "CanvasLayout"
        $0.drawsContent = true
        $0.hasCanvasContent = hasCanvasContent
      }
    }
    let engine = NativeLayoutEngine()
    let size = CGSize(width: 200, height: 100)
    let boxed = engine.frameTree(root: canvas(hasCanvasContent: false), size: size)
    expectFrame(boxed, 2, CGRect(x: 0, y: 0, width: 20, height: 10))
    let filled = engine.frameTree(root: canvas(hasCanvasContent: true), size: size)
    expectFrame(filled, 2, CGRect(x: 0, y: 0, width: 200, height: 100))
  }

  @Test func canvasContentIsReadFromTheSnapshot() throws {
    typealias Op = NativeSwiftWireOpcode
    // root { canvas 2 { [content 5 {] canvas content 3 { rect } [}] } }, and a canvas holding a
    // plain content 4 instead.
    func document(nestInContent: Bool, canvasContent: Bool) -> Data {
      var words: [Int] = [0, 1, 0, 0, 100, 100, 0, 0]
      var bytes: [UInt8] = []
      func u8(_ value: Int) { bytes.append(UInt8(truncatingIfNeeded: value)) }
      func int(_ value: Int) {
        let raw = UInt32(bitPattern: Int32(value))
        for shift in [24, 16, 8, 0] { u8(Int(raw >> UInt32(shift))) }
      }
      u8(words.removeFirst())
      for word in words { int(word) }
      u8(Op.layoutRoot)
      int(1)
      u8(Op.layoutCanvas)
      int(2)
      int(-1)
      if nestInContent {
        u8(Op.layoutContent)
        int(5)
      }
      u8(canvasContent ? Op.layoutCanvasContent : Op.layoutContent)
      int(canvasContent ? 3 : 4)
      u8(Op.drawRect)
      for value: Float in [0, 0, 5, 5] { int(Int(Int32(bitPattern: value.bitPattern))) }
      u8(Op.containerEnd)
      if nestInContent { u8(Op.containerEnd) }
      u8(Op.containerEnd)
      u8(Op.containerEnd)
      return Data(bytes)
    }
    func canvasNode(_ data: Data) throws -> NativeLayoutNode {
      let root = try NativeSwiftDocumentSession.open(data: data).snapshot().root
      let canvas = try #require(root.children.first { $0.componentID == 2 })
      return NativeLayoutNode(snapshot: canvas)
    }
    #expect(try canvasNode(document(nestInContent: false, canvasContent: true)).hasCanvasContent)
    #expect(try canvasNode(document(nestInContent: true, canvasContent: true)).hasCanvasContent)
    #expect(
      try !canvasNode(document(nestInContent: false, canvasContent: false)).hasCanvasContent)
  }

  private static let boundsID = NativeSwiftIDRegion.array + 42

  private static func word(_ value: Float) -> UInt32 { value.bitPattern }

  private static func reference(_ id: Int) -> UInt32 { 0xff80_0000 | UInt32(id) }

  private static func bound(_ index: Float) -> [UInt32] {
    [
      reference(boundsID), word(index),
      NativeSwiftFloatExpression.operatorWord(NativeSwiftFloatOperator.arrayDeref),
    ]
  }

  /// Measure: width = parent width / 2.
  private static func halfParentWidth() -> NativeSwiftLayoutComputeSnapshot {
    let divide = NativeSwiftFloatExpression.operatorWord(NativeSwiftFloatOperator.div)
    return NativeSwiftLayoutComputeSnapshot(
      type: NativeSwiftLayoutComputeType.measure, boundsID: boundsID, animateChanges: false,
      steps: [
        .float(id: 50, words: bound(4) + [word(2), divide], offset: 0),
        .update(listID: boundsID, index: word(2), value: reference(50)),
      ],
      dynamicListIDs: [boundsID], lists: [:], values: [:])
  }

  /// Position: x = parent width - width - inset.
  private static func endAlignedWithInset(_ inset: Float) -> NativeSwiftLayoutComputeSnapshot {
    let subtract = NativeSwiftFloatExpression.operatorWord(NativeSwiftFloatOperator.sub)
    return NativeSwiftLayoutComputeSnapshot(
      type: NativeSwiftLayoutComputeType.position, boundsID: boundsID, animateChanges: false,
      steps: [
        .float(
          id: 51, words: bound(4) + bound(2) + [subtract, word(inset), subtract], offset: 0),
        .update(listID: boundsID, index: word(0), value: reference(51)),
      ],
      dynamicListIDs: [boundsID], lists: [:], values: [:])
  }

  // MARK: - Fixtures

  private final class Item: NativeLayoutItem {
    var layoutNode: NativeLayoutNode
    var layoutChildren: [Item]
    let layoutCache = NativeLayoutSizeCache()
    var committedKey: NativeCompositionalKey?
    let text: String?
    private(set) var measurements = 0

    init(_ node: NativeLayoutNode, children: [Item], text: String?) {
      layoutNode = node
      layoutChildren = children
      self.text = text
    }

    /// The fake text measurer: 10 points a character, 20 a line.
    func layoutContentSize(fitting available: CGSize) -> CGSize {
      guard let text else { return .zero }
      measurements += 1
      let perLine = max(Int(available.width / 10), 1)
      let lines = (text.count + perLine - 1) / perLine
      return CGSize(width: CGFloat(min(text.count, perLine) * 10), height: CGFloat(lines * 20))
    }
  }

  private func item(
    _ kind: NativeLayoutNode.Kind, id: Int, text: String? = nil, children: [Item] = [],
    _ configure: (inout NativeLayoutNode) -> Void = { _ in }
  ) -> Item {
    var node = NativeLayoutNode(kind: kind)
    node.componentID = id
    node.drawsContent = text != nil
    configure(&node)
    return Item(node, children: children, text: text)
  }

  private func fixed(
    _ id: Int, width: CGFloat, height: CGFloat,
    _ configure: (inout NativeLayoutNode) -> Void = { _ in }
  ) -> Item {
    item(.box, id: id) {
      $0.widthType = NativeSwiftDimensionType.exact
      $0.widthValue = width
      $0.heightType = NativeSwiftDimensionType.exact
      $0.heightValue = height
      configure(&$0)
    }
  }

  private func expectFrame(
    _ tree: NativeLayoutFrameTree, _ componentID: Int, _ expected: CGRect,
    sourceLocation: SourceLocation = #_sourceLocation
  ) {
    guard let frame = tree.frame(ofComponent: componentID)?.frame else {
      Issue.record("component \(componentID) was not laid out", sourceLocation: sourceLocation)
      return
    }
    let close =
      abs(frame.minX - expected.minX) < 0.001 && abs(frame.minY - expected.minY) < 0.001
      && abs(frame.width - expected.width) < 0.001 && abs(frame.height - expected.height) < 0.001
    #expect(
      close, "component \(componentID): expected \(expected), got \(frame)",
      sourceLocation: sourceLocation)
  }
}

extension NativeLayoutNode {
  fileprivate mutating func fillWidth(fraction: CGFloat = 1) {
    widthType = NativeSwiftDimensionType.fill
    widthValue = fraction
  }

  fileprivate mutating func fillHeight(fraction: CGFloat = 1) {
    heightType = NativeSwiftDimensionType.fill
    heightValue = fraction
  }
}

extension NativeLayoutEngineTests.GoldenScroll {
  /// What the layout measured, in a golden's terms.
  fileprivate init(_ measured: NativeSwiftScrollMeasurement) {
    self.init(
      hostDimension: measured.hostDimension, contentDimension: measured.contentDimension,
      maxScrollValue: measured.maximumOffset)
  }
}
