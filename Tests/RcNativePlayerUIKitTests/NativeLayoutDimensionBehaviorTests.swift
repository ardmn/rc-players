import CoreGraphics
import Foundation
import RcNativePlayerTestDocuments
import Testing

@testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

/// AndroidX's `LayoutDimensionBehaviorTest` on the decoded snapshot and shared layout engine. Not
/// ported, as this decoder does not read `DimensionConstraints` (opcode 243): the two `required…`
/// cases and `DimensionConstraintsTest` (the Kotlin `RcDimensionConstraintsTest` ports them).
@Suite struct NativeLayoutDimensionBehaviorTests {
  typealias Dimension = NativeSwiftDimensionType

  /// Ported from https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-player-compose/src/test/java/androidx/compose/remote/player/compose/embedded/LayoutDimensionBehaviorTest.kt (fillParentMaxWidthUsesTheAvailableWidth).
  @Test func fillParentMaxWidthUsesTheAvailableWidth() throws {
    let frame = try Self.targetFrame(in: Self.wideParent) {
      $0.width(Dimension.fillParentMaxWidth, 1)
    }

    #expect(frame.width == Self.longSide)
  }

  /// Ported from https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-player-compose/src/test/java/androidx/compose/remote/player/compose/embedded/LayoutDimensionBehaviorTest.kt (fillMaxWidthPreservesItsFraction).
  @Test func fillMaxWidthPreservesItsFraction() throws {
    let frame = try Self.targetFrame(in: Self.wideParent) {
      $0.width(Dimension.fill, Float(Self.half))
    }

    #expect(frame.width == Self.longSide * Self.half)
  }

  /// Ported from https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-player-compose/src/test/java/androidx/compose/remote/player/compose/embedded/LayoutDimensionBehaviorTest.kt (fillParentMaxHeightUsesTheAvailableHeight).
  @Test func fillParentMaxHeightUsesTheAvailableHeight() throws {
    let frame = try Self.targetFrame(in: Self.tallParent) {
      $0.height(Dimension.fillParentMaxHeight, 1)
    }

    #expect(frame.height == Self.longSide)
  }

  /// Ported from https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-player-compose/src/test/java/androidx/compose/remote/player/compose/embedded/LayoutDimensionBehaviorTest.kt (fillMaxHeightPreservesItsFraction).
  @Test func fillMaxHeightPreservesItsFraction() throws {
    let frame = try Self.targetFrame(in: Self.tallParent) {
      $0.height(Dimension.fill, Float(Self.half))
    }

    #expect(frame.height == Self.longSide * Self.half)
  }

  /// Ported from https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-player-compose/src/test/java/androidx/compose/remote/player/compose/embedded/LayoutDimensionBehaviorTest.kt (dynamicWidthInRespondsToVariableUpdates).
  @Test func dynamicWidthInRespondsToVariableUpdates() throws {
    let document = Self.hostDrivenTarget(initial: Self.widthInInitialMaximum) {
      $0.widthIn(minimum: 0, maximum: NativeTestWire.reading(Self.hostFloatID))
      $0.exactSize(width: Self.bigSize, height: Self.bigSize)
    }

    let widths = try Self.targetFramesBeforeAndAfterAHostWrite(
      document, playerSide: Self.dynamicPlayerSide, written: Self.widthInWrittenMaximum
    ).map(\.width)

    #expect(widths == [CGFloat(Self.widthInInitialMaximum), CGFloat(Self.widthInWrittenMaximum)])
  }

  /// Ported from https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-player-compose/src/test/java/androidx/compose/remote/player/compose/embedded/LayoutDimensionBehaviorTest.kt (dynamicHeightInRespondsToVariableUpdates).
  @Test func dynamicHeightInRespondsToVariableUpdates() throws {
    let document = Self.hostDrivenTarget(initial: Self.heightInInitialMaximum) {
      $0.heightIn(minimum: 0, maximum: NativeTestWire.reading(Self.hostFloatID))
      $0.exactSize(width: Self.bigSize, height: Self.bigSize)
    }

    let heights = try Self.targetFramesBeforeAndAfterAHostWrite(
      document, playerSide: Self.dynamicPlayerSide, written: Self.heightInWrittenMaximum
    ).map(\.height)

    #expect(
      heights == [CGFloat(Self.heightInInitialMaximum), CGFloat(Self.heightInWrittenMaximum)])
  }

  /// Ported from https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-player-compose/src/test/java/androidx/compose/remote/player/compose/embedded/LayoutDimensionBehaviorTest.kt (dynamicOffsetRespondsToVariableUpdates).
  @Test func dynamicOffsetRespondsToVariableUpdates() throws {
    let document = Self.hostDrivenTarget(initial: Self.offsetInitial) {
      $0.offset(x: NativeTestWire.reading(Self.hostFloatID), y: 0)
      $0.exactSize(width: Self.offsetBoxSize, height: Self.offsetBoxSize)
    }

    let lefts = try Self.targetFramesBeforeAndAfterAHostWrite(
      document, playerSide: Self.offsetPlayerSide, written: Self.offsetWritten
    ).map(\.minX)

    #expect(lefts == [CGFloat(Self.offsetInitial), CGFloat(Self.offsetWritten)])
  }

  /// Ported from https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-player-compose/src/test/java/androidx/compose/remote/player/compose/embedded/LayoutDimensionBehaviorTest.kt (dynamicPaddingRespondsToVariableUpdates).
  @Test func dynamicPaddingRespondsToVariableUpdates() throws {
    let wire = NativeTestWire()
    wire.header(width: Self.documentSide, height: Self.documentSide)
    wire.hostFloat(id: Self.hostFloatID, initial: Self.paddingInitial, hostName: Self.hostName)
    wire.beginRoot()
    wire.beginBox(id: Self.outerID)
    wire.padding(left: NativeTestWire.reading(Self.hostFloatID), top: 0, right: 0, bottom: 0)
    wire.beginContent(id: Self.outerID + Self.contentIDOffset)
    wire.beginBox(id: Self.targetID)
    wire.exactSize(width: Self.paddedChildSize, height: Self.paddedChildSize)
    wire.beginContent(id: Self.targetID + Self.contentIDOffset)
    wire.end(5)

    let lefts = try Self.targetFramesBeforeAndAfterAHostWrite(
      wire.data, playerSide: Self.offsetPlayerSide, written: Self.paddingWritten
    ).map(\.minX)

    #expect(lefts == [CGFloat(Self.paddingInitial), CGFloat(Self.paddingWritten)])
  }

  // MARK: - Documents and layout

  /// The source's `assertMeasuredWidth` / `assertMeasuredHeight`: a 10 × 10 target after
  /// `modifier`, in a box filling a player of `playerSize`.
  private static func targetFrame(
    in playerSize: CGSize, modifier: (NativeTestWire) -> Void
  ) throws -> CGRect {
    let wire = NativeTestWire()
    wire.header(width: documentSide, height: documentSide)
    wire.beginRoot()
    wire.beginBox(id: outerID)
    wire.width(Dimension.fill, 1)
    wire.height(Dimension.fill, 1)
    wire.beginContent(id: outerID + contentIDOffset)
    wire.beginBox(id: targetID)
    modifier(wire)
    wire.exactSize(width: smallSize, height: smallSize)
    wire.beginContent(id: targetID + contentIDOffset)
    wire.end(5)
    let session = try NativeSwiftDocumentSession.open(data: wire.data)
    return try targetFrame(of: session, playerSize: playerSize)
  }

  /// A target box with `modifiers`, reading the host float that starts at `initial`.
  private static func hostDrivenTarget(initial: Float, modifiers: (NativeTestWire) -> Void)
    -> Data
  {
    let wire = NativeTestWire()
    wire.header(width: documentSide, height: documentSide)
    wire.hostFloat(id: hostFloatID, initial: initial, hostName: hostName)
    wire.beginRoot()
    wire.beginBox(id: targetID)
    modifiers(wire)
    wire.beginContent(id: targetID + contentIDOffset)
    wire.end(3)
    return wire.data
  }

  /// The target's frame in a `playerSide` square player, before and after the host writes
  /// `written`.
  private static func targetFramesBeforeAndAfterAHostWrite(
    _ document: Data, playerSide: CGFloat, written: Float
  ) throws -> [CGRect] {
    let session = try NativeSwiftDocumentSession.open(data: document)
    let player = CGSize(width: playerSide, height: playerSide)
    let before = try targetFrame(of: session, playerSize: player)

    #expect(session.setFloat(written, for: hostName))

    return [before, try targetFrame(of: session, playerSize: player)]
  }

  private static func targetFrame(of session: NativeSwiftDocumentSession, playerSize: CGSize)
    throws -> CGRect
  {
    let root = try session.snapshot().root
    let tree = NativeLayoutEngine().frameTree(
      root: root, size: playerSize, measurer: NoContentMeasurer())
    return try #require(tree.frame(ofComponent: targetID)).frame
  }

  /// The documents hold no text, image or custom component to measure.
  private struct NoContentMeasurer: NativeLayoutContentMeasuring {
    func size(of text: NativeSwiftTextSnapshot, maximumWidth: CGFloat) -> CGSize { .zero }
  }

  /// The side of the document AndroidX's `buildDocument` writes (EmbeddedTestDocuments.kt:54).
  static let documentSide = 100
  /// Added to a container's id for its content's id: no document here uses ids that high.
  static let contentIDOffset = 1000
  static let outerID = 10
  static let targetID = 20
  static let hostFloatID = 50
  static let hostName = "USER:size"

  /// The source's `assertMeasured*` players: `Modifier.size(100.dp, 50.dp)` and its turn.
  static let longSide: CGFloat = 100
  static let shortSide: CGFloat = 50
  static let wideParent = CGSize(width: longSide, height: shortSide)
  static let tallParent = CGSize(width: shortSide, height: longSide)

  /// The source's exact size after the modifier under test.
  static let smallSize: Float = 10
  static let half: CGFloat = 0.5

  /// The source's dynamic `widthIn` / `heightIn` case: a 200 px box in a 300 px player.
  static let dynamicPlayerSide: CGFloat = 300
  static let bigSize: Float = 200
  static let widthInInitialMaximum: Float = 100
  static let widthInWrittenMaximum: Float = 60
  static let heightInInitialMaximum: Float = 120
  static let heightInWrittenMaximum: Float = 75

  /// The source's offset and padding cases: a 200 px player.
  static let offsetPlayerSide: CGFloat = 200
  static let offsetBoxSize: Float = 50
  static let offsetInitial: Float = 15
  static let offsetWritten: Float = 30
  static let paddedChildSize: Float = 40
  static let paddingInitial: Float = 10
  static let paddingWritten: Float = 25
}
