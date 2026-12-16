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
}
