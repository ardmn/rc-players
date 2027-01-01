import CoreGraphics
import Foundation
import RcNativePlayerTestDocuments
import Testing

@testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

/// A measurement is kept, unless a host's control stands below the component.
@Suite struct NativeLayoutCacheTests {
  private static let engine = NativeLayoutEngine(
    context: NativeLayoutContext(honoursMeasureVersion: true))
  private static let available = CGSize(width: 100, height: 80)
  private static let measureVersions = [
    NativeSwiftMeasureVersion.enforceConstraints, NativeSwiftMeasureVersion.compositional,
  ]

  private final class Item: NativeLayoutItem {
    let layoutNode: NativeLayoutNode
    let layoutCache = NativeLayoutSizeCache()
    var children: [Item]
    var contentSize = CGSize.zero
    private(set) var childReads = 0

    init(_ kind: NativeLayoutNode.Kind, measureVersion: Int, children: [Item] = []) {
      var node = NativeLayoutNode(kind: kind)
      node.componentKind = NativeSwiftComponentKind.box
      node.measureVersion = measureVersion
      layoutNode = node
      self.children = children
    }

    var layoutChildren: [Item] {
      childReads += 1
      return children
    }

    func layoutContentSize(fitting available: CGSize) -> CGSize { contentSize }

    func forgetReads() { childReads = 0 }
  }

  private func size(of item: Item) -> CGSize {
    Self.engine.preferredSize(of: item, in: Self.available)
  }

  @Test(arguments: measureVersions)
  func aCachedSizeIsAnsweredWithoutReadingTheSubtree(measureVersion: Int) {
    let child = Item(.box, measureVersion: measureVersion)
    let box = Item(.box, measureVersion: measureVersion, children: [child])
    _ = size(of: box)
    box.forgetReads()

    _ = size(of: box)

    #expect(box.childReads == 0)
  }

  /// Every ancestor's cache is emptied by the update that gives it the control; from then on the
  /// control's own size, which no update announces, is asked for again.
  @Test(arguments: measureVersions)
  func aTreeThatGainsAHostsControlIsMeasuredEachTime(measureVersion: Int) {
    let (small, large) = (CGSize(width: 30, height: 10), CGSize(width: 60, height: 20))
    let holder = Item(.box, measureVersion: measureVersion)
    let top = Item(.box, measureVersion: measureVersion, children: [holder])
    #expect(size(of: top) == .zero)
    let control = Item(.custom, measureVersion: measureVersion)
    control.contentSize = small

    holder.children = [control]
    holder.layoutCache.removeAll()
    top.layoutCache.removeAll()

    #expect(size(of: top) == small)
    control.contentSize = large
    #expect(size(of: top) == large)
  }

  private static let holderID = 2
  private static let controlID = 3

  /// A box in the root, around an empty box or around a host's text input.
  private func document(holdsControl: Bool) -> Data {
    typealias Op = NativeSwiftWireOpcode
    let (rootID, configID) = (1, 4)
    let wire = NativeTestWire()
    wire.header(width: Int(Self.available.width), height: Int(Self.available.height))
    wire.u8(Op.dataText).int(configID).utf8(NativeSwiftInput.text)
    wire.u8(Op.layoutRoot).int(rootID)
    wire.u8(Op.layoutBox).int(Self.holderID).int(NativeTestWire.noAnimationID)
      .int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.top)
    if holdsControl {
      wire.u8(Op.layoutCustom).int(Self.controlID).int(NativeTestWire.noAnimationID).int(configID)
        .int(0)
    } else {
      wire.u8(Op.layoutBox).int(Self.controlID).int(NativeTestWire.noAnimationID)
        .int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.top)
    }
    wire.u8(Op.containerEnd).u8(Op.containerEnd).u8(Op.containerEnd)
    return wire.data
  }

  @Test(arguments: [false, true])
  func theTwoDocumentsDifferInTheControl(holdsControl: Bool) throws {
    let session = try NativeSwiftDocumentSession.open(data: document(holdsControl: holdsControl))

    let holder = try #require(try session.snapshot().root.children.first)

    #expect(holder.children.map(\.componentID) == [Self.controlID])
    #expect((holder.children.first?.custom != nil) == holdsControl)
  }

  #if canImport(UIKit)
    /// The iPhone's player builds its views again, with empty caches, for such a tree.
    @MainActor @Test func aViewDoesNotTakeAControlInPlace() throws {
      func root(holdsControl: Bool) throws -> NativeNode {
        let snapshot = try NativeSwiftDocumentSession.open(
          data: document(holdsControl: holdsControl)
        ).snapshot()
        return NativeNode(swiftSnapshot: snapshot.root, densityBehavior: snapshot.densityBehavior)
      }
      let view = NativeComponentView(
        node: try root(holdsControl: false), images: [:], fontNames: [:],
        offscreenTargets: NativeOffscreenTargets(),
        customComponents: RemoteComposeNativeCustomComponentRegistry(),
        onGesture: { _, _, _ in }, onCustomReturn: { _, _, _ in })

      let takesTheControl = view.canUpdate(
        with: try root(holdsControl: true), images: [:], fontNames: [:])

      #expect(!takesTheControl)
    }
  #endif
}
