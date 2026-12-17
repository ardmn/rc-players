import Foundation
import Testing

@_spi(Conformance) @testable import RcNativePlayerCore

/// Where a press handler answers: within the box the modifier chain has at the handler's own
/// position, as Compose UI's `clickable` and `pointerInput` do (`RC_CONFORMANCE_PUSHBACK.md` §27,
/// and the CMP player's `HandlerHitBoundsTest`).
@Suite struct NativeSwiftPressRegionTests {
  typealias Op = NativeSwiftWireOpcode

  /// A 100x100 box whose modifiers `chain` writes, in a document of that size.
  static func regions(_ chain: (Writer) -> Void) throws -> [NativeSwiftPressRegion] {
    let boxID = 3
    let document = Writer()
    document.header(width: 100, height: 100)
    document.u8(Op.layoutRoot).int(1)
    document.u8(Op.layoutBox).int(boxID).int(-1).int(1).int(1)
    chain(document)
    document.u8(Op.containerEnd).u8(Op.containerEnd)
    let root = try NativeSwiftDocumentSession.open(data: document.data).snapshot().root
    return try #require(root.node(withComponentID: boxID)).pressRegions
  }

  static func padding(_ document: Writer, _ inset: Float) {
    document.u8(Op.modifierPadding).float(inset).float(inset).float(inset).float(inset)
  }

  static func offset(_ document: Writer, _ x: Float, _ y: Float) {
    document.u8(Op.modifierOffset).float(x).float(y)
  }

  static func click(_ document: Writer) {
    document.u8(Op.modifierClick).u8(Op.containerEnd)
  }

  static func answers(_ region: NativeSwiftPressRegion, _ x: Float, _ y: Float) -> Bool {
    region.contains(x: x, y: y, width: 100, height: 100, scale: 1)
  }

  /// `padding(20) -> onClick`: the padding is outside the handler.
  @Test func aPaddingBeforeAHandlerIsOutsideIt() throws {
    let region = try #require(
      try Self.regions {
        Self.padding($0, 20)
        Self.click($0)
      }.first)
    #expect(region.gesture == .tap)
    #expect(!Self.answers(region, 10, 10))
    #expect(Self.answers(region, 20, 20))
    #expect(Self.answers(region, 79, 79))
    #expect(!Self.answers(region, 80, 50))
  }

  /// `onClick -> padding(20)`: the padding is inside the handler.
  @Test func aPaddingAfterAHandlerIsInsideIt() throws {
    let region = try #require(
      try Self.regions {
        Self.click($0)
        Self.padding($0, 20)
      }.first)
    #expect(Self.answers(region, 0, 0))
    #expect(Self.answers(region, 99, 99))
  }

  /// `offset(50, 20) -> onClick` moves the handler; `onClick -> offset(50, 20)` does not.
  @Test func anOffsetMovesOnlyTheHandlersAfterIt() throws {
    let moved = try #require(
      try Self.regions {
        Self.offset($0, 50, 20)
        Self.click($0)
      }.first)
    #expect(!Self.answers(moved, 10, 10))
    #expect(Self.answers(moved, 60, 30))
    #expect(Self.answers(moved, 149, 119))
    let fixed = try #require(
      try Self.regions {
        Self.click($0)
        Self.offset($0, 50, 20)
      }.first)
    #expect(Self.answers(fixed, 10, 10))
    #expect(!Self.answers(fixed, 120, 110))
  }

  /// A clip before a handler cuts it to the box the chain had at the clip: here the offset after
  /// the clip carries the handler half out of it.
  @Test func aClipBeforeAHandlerCutsIt() throws {
    let region = try #require(
      try Self.regions {
        $0.u8(Op.modifierClipRect)
        Self.offset($0, 50, 0)
        $0.u8(Op.modifierTouchDown).u8(Op.containerEnd)
      }.first)
    #expect(region.gesture == .touchDown)
    #expect(!Self.answers(region, 20, 50))
    #expect(Self.answers(region, 60, 50))
    #expect(!Self.answers(region, 120, 50))
  }

  /// `clip -> offset(50, 0) -> clip -> onClick`: every clip cuts the handler, not only the last.
  /// The first keeps it within the layout box and the second within the moved one, so it answers
  /// only where the two overlap.
  @Test func successiveClipsIntersect() throws {
    let region = try #require(
      try Self.regions {
        $0.u8(Op.modifierClipRect)
        Self.offset($0, 50, 0)
        $0.u8(Op.modifierClipRect)
        Self.click($0)
      }.first)
    #expect(!Self.answers(region, 20, 50))
    #expect(Self.answers(region, 50, 50))
    #expect(Self.answers(region, 99, 50))
    #expect(!Self.answers(region, 120, 50))
    #expect(!Self.answers(region, 100, 50))
  }

  /// `offset(50, 0) -> offset(50, 0) -> onClick`: AndroidX places the component by the sum of its
  /// offsets (`ComponentModifiers.getOffsetBeforeDrawContent`), and the handler moves with both,
  /// so the placement and the press region agree.
  @Test func successiveOffsetsAddUp() throws {
    let boxID = 3
    let document = Writer()
    document.header(width: 100, height: 100)
    document.u8(Op.layoutRoot).int(1)
    document.u8(Op.layoutBox).int(boxID).int(-1).int(1).int(1)
    Self.offset(document, 50, 10)
    Self.offset(document, 50, -30)
    Self.click(document)
    document.u8(Op.containerEnd).u8(Op.containerEnd)
    let root = try NativeSwiftDocumentSession.open(data: document.data).snapshot().root
    let node = try #require(root.node(withComponentID: boxID))
    #expect(node.offsetX == 100 && node.offsetY == -20, "\(node.offsetX), \(node.offsetY)")
    let region = try #require(node.pressRegions.first)
    #expect(region.box.offsetX == node.offsetX && region.box.offsetY == node.offsetY)
    #expect(!Self.answers(region, 60, 50))
    #expect(Self.answers(region, 100, 0))
    #expect(Self.answers(region, 199, 79))
  }

  /// Each handler keeps the chain at its own position, and a component with none has no region.
  @Test func eachHandlerKeepsItsOwnPosition() throws {
    let regions = try Self.regions {
      Self.click($0)
      Self.padding($0, 10)
      $0.u8(Op.modifierTouchDown).u8(Op.containerEnd)
    }
    #expect(regions.map(\.gesture) == [.tap, .touchDown])
    #expect(regions.map { Self.answers($0, 5, 5) } == [true, false])
    #expect(try Self.regions { Self.padding($0, 10) }.isEmpty)
  }

  /// Lengths scale with the layout's unit scale, as the host lays the chain out.
  @Test func aRegionScalesWithTheLayout() throws {
    let region = try #require(
      try Self.regions {
        Self.padding($0, 10)
        Self.click($0)
      }.first)
    #expect(!region.contains(x: 15, y: 15, width: 200, height: 200, scale: 2))
    #expect(region.contains(x: 25, y: 25, width: 200, height: 200, scale: 2))
  }

  /// `lean_hit_test_modifiers` vector 3 (`hit_mod_3`, conformance steps 12 to 15): a box under
  /// `widthIn(0, 100) -> heightIn(0, 200) -> width(80) -> requiredWidth(160) -> offset(25, 0) ->
  /// onClick -> height(60)`, in a Box whose content is 350 by 300. The required width is wider
  /// than the 80 its parent allows, so the box measures 80 and centres the 160-wide element
  /// inside it, from -40 to 120; the click sits on that element, moved by the offset to -15..145.
  /// The gold's `p2` probe at (8, 5) lands left of the 80-wide layout box (25..105 once offset)
  /// and still expects a hit: it failed on AppKit at step 14 until the chain's frames placed it.
  @Test func aRequiredSizeWiderThanItsParentCentresTheHandler() throws {
    let boxID = 3
    let document = Writer()
    document.header(width: 350, height: 300)
    document.u8(Op.layoutRoot).int(1)
    document.u8(Op.layoutBox).int(boxID).int(-1).int(1).int(1)
    document.u8(Op.modifierWidthIn).float(0).float(100)
    document.u8(Op.modifierHeightIn).float(0).float(200)
    document.u8(Op.modifierWidth).int(NativeSwiftDimensionType.exact).float(80)
    document.u8(Op.modifierDimensionConstraints)
      .u8(NativeSwiftDimensionConstraintType.requiredHorizontal).float(160).float(160)
    Self.offset(document, 25, 0)
    Self.click(document)
    document.u8(Op.modifierHeight).int(NativeSwiftDimensionType.exact).float(60)
    document.u8(Op.containerEnd).u8(Op.containerEnd)
    let root = try NativeSwiftDocumentSession.open(data: document.data).snapshot().root
    let node = try #require(root.node(withComponentID: boxID))
    let region = try #require(node.pressRegions.first)
    #expect(node.layoutModifiers.count == 5)
    #expect(region.box.chainPosition == 4)

    // The constraints each modifier received, as the host's forward pass narrows them.
    func step(
      _ link: NativeSwiftChainFrames.Link, _ minW: Float, _ maxW: Float, _ minH: Float,
      _ maxH: Float
    ) -> NativeSwiftChainFrames.Step {
      .init(link: link, minWidth: minW, maxWidth: maxW, minHeight: minH, maxHeight: maxH)
    }
    let chain = NativeSwiftChainFrames(
      steps: [
        step(.dimension, 0, 350, 0, 300),  // widthIn(0, 100)
        step(.dimension, 0, 100, 0, 300),  // heightIn(0, 200)
        step(.dimension, 0, 100, 0, 200),  // width(80)
        step(.dimension, 80, 80, 0, 200),  // requiredWidth(160)
        step(.dimension, 160, 160, 0, 200),  // height(60)
      ], contentWidth: 160, contentHeight: 60)
    #expect(chain.frame(at: 0) == .init(x: 0, y: 0, width: 80, height: 60))
    #expect(chain.frame(at: 4) == .init(x: -40, y: 0, width: 160, height: 60))

    func answers(_ x: Float, _ y: Float) -> Bool {
      region.contains(x: x, y: y, width: 80, height: 60, scale: 1, chain: chain)
    }
    // The gold's four probes, relative to the box's origin: all hits.
    #expect(answers(36, 30))
    #expect(answers(61, 30))
    #expect(answers(8, 5))
    #expect(answers(40, 30))
    // The element's edges, moved by the offset.
    #expect(answers(-15, 0))
    #expect(!answers(-16, 30))
    #expect(answers(144, 59))
    #expect(!answers(145, 30))
    #expect(!answers(40, 60))
    // Without the chain's frames only the layout box, moved by the offset, answers.
    #expect(!region.contains(x: 8, y: 5, width: 80, height: 60, scale: 1))
  }

  /// A required size smaller than its parent's minimum: the box keeps the minimum and the handler
  /// after the modifier answers only on the centred element.
  @Test func aRequiredSizeNarrowerThanItsParentCentresTheHandlerInside() throws {
    let chain = NativeSwiftChainFrames(
      steps: [
        .init(link: .dimension, minWidth: 100, maxWidth: 100, minHeight: 50, maxHeight: 50)
      ], contentWidth: 40, contentHeight: 50)
    #expect(chain.frame(at: 0) == .init(x: 0, y: 0, width: 100, height: 50))
    #expect(chain.frame(at: 1) == .init(x: 30, y: 0, width: 40, height: 50))
    var box = NativeSwiftPressRegion.Box()
    box.chainPosition = 1
    let region = NativeSwiftPressRegion(gesture: .tap, box: box)
    #expect(!region.contains(x: 29, y: 10, width: 100, height: 50, scale: 1, chain: chain))
    #expect(region.contains(x: 30, y: 10, width: 100, height: 50, scale: 1, chain: chain))
    #expect(region.contains(x: 69, y: 10, width: 100, height: 50, scale: 1, chain: chain))
    #expect(!region.contains(x: 70, y: 10, width: 100, height: 50, scale: 1, chain: chain))
  }

  /// A padding chain's frames are the layout box inset by the paddings before each position, the
  /// same box the insets alone give, so a chain without coerced sizes answers as it did before.
  @Test func aPaddingChainsFramesMatchItsInsets() throws {
    let region = try #require(
      try Self.regions {
        Self.padding($0, 20)
        Self.click($0)
      }.first)
    #expect(region.box.chainPosition == 1)
    let chain = NativeSwiftChainFrames(
      steps: [
        .init(
          link: .padding(left: 20, top: 20, right: 20, bottom: 20), minWidth: 100, maxWidth: 100,
          minHeight: 100, maxHeight: 100)
      ], contentWidth: 60, contentHeight: 60)
    for x in stride(from: Float(0), through: 100, by: 5) {
      for y in stride(from: Float(0), through: 100, by: 5) {
        #expect(
          region.contains(x: x, y: y, width: 100, height: 100, scale: 1, chain: chain)
            == Self.answers(region, x, y), "(\(x), \(y))")
      }
    }
  }

  /// A clip's box is the chain's element at the clip, so a clip written after a required size
  /// cuts the handler to the centred element rather than to the layout box.
  @Test func aClipTakesTheChainsElementAtItsPosition() throws {
    var clip = NativeSwiftPressRegion.Box()
    clip.chainPosition = 1
    var box = NativeSwiftPressRegion.Box()
    box.chainPosition = 1
    box.offsetX = 30
    let region = NativeSwiftPressRegion(gesture: .tap, box: box, clips: [clip])
    let chain = NativeSwiftChainFrames(
      steps: [
        .init(link: .dimension, minWidth: 50, maxWidth: 50, minHeight: 50, maxHeight: 50)
      ], contentWidth: 100, contentHeight: 50)
    // The element spans -25..75; the offset handler 5..105; the clip keeps 5..75.
    #expect(!region.contains(x: 4, y: 10, width: 50, height: 50, scale: 1, chain: chain))
    #expect(region.contains(x: 5, y: 10, width: 50, height: 50, scale: 1, chain: chain))
    #expect(region.contains(x: 74, y: 10, width: 50, height: 50, scale: 1, chain: chain))
    #expect(!region.contains(x: 75, y: 10, width: 50, height: 50, scale: 1, chain: chain))
  }

  /// `horizontalScroll -> onClick` in a 100-wide viewport over 500 of content, beside a sibling:
  /// the handler answers only within the viewport, where the content is drawn, so a press past
  /// it falls through to whatever is there rather than to invisible content.
  @Test func aHandlerAfterAScrollKeepsToTheViewport() throws {
    let scrollerID = 3
    let siblingID = 5
    let document = Writer()
    document.header(width: 300, height: 100)
    document.u8(Op.layoutRoot).int(1)
    document.u8(Op.layoutRow).int(2).int(-1).int(1).int(1).float(0)
    document.u8(Op.layoutBox).int(scrollerID).int(-1).int(1).int(1)
    document.u8(Op.modifierWidth).int(NativeSwiftDimensionType.exact).float(100)
    document.u8(Op.modifierScroll).int(NativeSwiftScrollDirection.horizontal.rawValue)
      .float(0).float(0).float(0).u8(Op.containerEnd)
    Self.click(document)
    document.u8(Op.containerEnd)
    document.u8(Op.layoutBox).int(siblingID).int(-1).int(1).int(1)
    Self.click(document)
    document.u8(Op.containerEnd)
    document.u8(Op.containerEnd).u8(Op.containerEnd)
    let root = try NativeSwiftDocumentSession.open(data: document.data).snapshot().root
    let scroller = try #require(root.node(withComponentID: scrollerID))
    let region = try #require(scroller.pressRegions.first)
    #expect(region.box.chainPosition == 2)

    // width(100) receives the row's 0..300, the scroll 100..100, and the content measures 500.
    let chain = NativeSwiftChainFrames(
      steps: [
        .init(link: .dimension, minWidth: 0, maxWidth: 300, minHeight: 0, maxHeight: 100),
        .init(link: .scroll, minWidth: 100, maxWidth: 100, minHeight: 0, maxHeight: 100),
      ], contentWidth: 500, contentHeight: 100)
    #expect(chain.frame(at: 2) == .init(x: 0, y: 0, width: 500, height: 100))
    #expect(chain.viewports(at: 2) == [.init(x: 0, y: 0, width: 100, height: 100)])
    #expect(region.contains(x: 50, y: 50, width: 100, height: 100, scale: 1, chain: chain))
    // 150 is on the sibling, placed after the 100-wide scroller: the scroller does not take it.
    #expect(!region.contains(x: 150, y: 50, width: 100, height: 100, scale: 1, chain: chain))
    #expect(!region.contains(x: 100, y: 50, width: 100, height: 100, scale: 1, chain: chain))
  }
}
