import CoreGraphics
import Foundation
import Testing

@testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

/// Measure version 5 (`CompositionalMeasurePolicy`): a component's modifiers are a chain evaluated
/// in declaration order, and a row or column hands its children min/max constraints the way
/// `CompositionalLinearMeasure` does. The expectations are the AndroidX reference's, worked through
/// by hand.
@Suite struct NativeCompositionalLayoutTests {
  private static let engine = NativeLayoutEngine(
    context: NativeLayoutContext(honoursMeasureVersion: true))

  @Test func aSizeBeforeABoundIsNotWidenedByIt() {
    // `width(50).widthIn(100, 200)`: the bound narrows constraints already fixed at 50.
    let root = item(
      .root, id: 1,
      children: [
        item(.box, id: 2) {
          $0.layoutModifiers = [
            .dimension(horizontal: true, type: NativeSwiftDimensionType.exact, value: 50),
            .constraint(horizontal: true, required: false, minimum: 100, maximum: 200),
            .dimension(horizontal: false, type: NativeSwiftDimensionType.exact, value: 10),
          ]
        }
      ])
    let tree = Self.engine.frameTree(root: root, size: CGSize(width: 400, height: 400))
    expectFrame(tree, 2, CGRect(x: 0, y: 0, width: 50, height: 10))
  }

  @Test func aMarqueeRowLaysItsContentOutAtItsNaturalWidth() {
    func row(marquee: Bool) -> Item {
      let leaf = item(.box, id: 3) {
        $0.layoutModifiers = [
          .dimension(horizontal: true, type: NativeSwiftDimensionType.exact, value: 150),
          .dimension(horizontal: false, type: NativeSwiftDimensionType.exact, value: 20),
        ]
      }
      let row = item(.row, id: 1, children: [item(.box, id: 2, children: [leaf])]) {
        $0.marquee = marquee
        $0.layoutModifiers = [
          .dimension(horizontal: true, type: NativeSwiftDimensionType.exact, value: 100),
          .dimension(horizontal: false, type: NativeSwiftDimensionType.exact, value: 40),
        ]
      }
      return item(.root, id: 0, children: [row])
    }
    let size = CGSize(width: 400, height: 400)
    // The wrap-content box keeps its 150 points past the 100-point row, from the row's leading
    // edge, so the marquee has something to slide; the row itself stays 100.
    let marquee = Self.engine.frameTree(root: row(marquee: true), size: size)
    expectFrame(marquee, 1, CGRect(x: 0, y: 0, width: 100, height: 40))
    expectFrame(marquee, 2, CGRect(x: 0, y: 0, width: 150, height: 20))
    // Without the marquee the box is held to the row's 100.
    let plain = Self.engine.frameTree(root: row(marquee: false), size: size)
    expectFrame(plain, 2, CGRect(x: 0, y: 0, width: 100, height: 20))
  }

  @Test func paddingBeforeASizeAddsToIt() {
    let padding = NativeSwiftLayoutModifier.padding(left: 10, top: 10, right: 10, bottom: 10)
    let size: [NativeSwiftLayoutModifier] = [
      .dimension(horizontal: true, type: NativeSwiftDimensionType.exact, value: 100),
      .dimension(horizontal: false, type: NativeSwiftDimensionType.exact, value: 100),
    ]
    let root = item(
      .root, id: 1,
      children: [
        item(.column, id: 2) {
          $0.layoutModifiers = [
            .dimension(horizontal: true, type: NativeSwiftDimensionType.fill, value: 1)
          ]
        }
      ])
    root.layoutChildren[0].layoutChildren = [
      item(.box, id: 3) { $0.layoutModifiers = [padding] + size },
      item(.box, id: 4) { $0.layoutModifiers = size + [padding] },
    ]
    let tree = Self.engine.frameTree(root: root, size: CGSize(width: 400, height: 400))
    expectFrame(tree, 3, CGRect(x: 0, y: 0, width: 120, height: 120))
    expectFrame(tree, 4, CGRect(x: 0, y: 120, width: 100, height: 100))
    #expect(
      tree.frame(ofComponent: 3)?.contentFrame == CGRect(x: 10, y: 10, width: 100, height: 100))
    #expect(
      tree.frame(ofComponent: 4)?.contentFrame == CGRect(x: 10, y: 10, width: 80, height: 80))
  }

  @Test func weightsShareWhatTheSpacingLeaves() {
    let root = item(
      .root, id: 1,
      children: [
        item(.row, id: 2) {
          $0.spacing = 10
          $0.layoutModifiers = [
            .dimension(horizontal: true, type: NativeSwiftDimensionType.exact, value: 400),
            .dimension(horizontal: false, type: NativeSwiftDimensionType.exact, value: 20),
          ]
        }
      ])
    root.layoutChildren[0].layoutChildren = [weighted(3, 1), weighted(4, 2)]
    let tree = Self.engine.frameTree(root: root, size: CGSize(width: 500, height: 100))
    expectFrame(tree, 3, CGRect(x: 0, y: 0, width: 130, height: 20))
    expectFrame(tree, 4, CGRect(x: 140, y: 0, width: 260, height: 20))
  }

  @Test func aCoercedSizeIsCentredInTheBoxItWasGiven() {
    // `requiredWidthIn(min = 300)` under a 200-point parent measures at 300 and reports 200,
    // centring the overflow: the content box starts 50 points to the left.
    let root = item(
      .root, id: 1,
      children: [
        item(.box, id: 2) {
          $0.layoutModifiers = [
            .dimension(horizontal: true, type: NativeSwiftDimensionType.exact, value: 200),
            .dimension(horizontal: false, type: NativeSwiftDimensionType.exact, value: 20),
          ]
        }
      ])
    root.layoutChildren[0].layoutChildren = [
      item(.box, id: 3) {
        $0.layoutModifiers = [
          .constraint(horizontal: true, required: true, minimum: 300, maximum: -1),
          .dimension(horizontal: false, type: NativeSwiftDimensionType.exact, value: 20),
        ]
      }
    ]
    let tree = Self.engine.frameTree(root: root, size: CGSize(width: 400, height: 400))
    expectFrame(tree, 3, CGRect(x: 0, y: 0, width: 200, height: 20))
    #expect(
      tree.frame(ofComponent: 3)?.contentFrame == CGRect(x: -50, y: 0, width: 300, height: 20))
  }

  @Test func anEarlierMeasureVersionKeepsItsLayout() {
    let root = item(
      .root, id: 1,
      children: [
        item(.box, id: 2) {
          $0.measureVersion = NativeSwiftMeasureVersion.enforceConstraints
          $0.widthType = NativeSwiftDimensionType.exact
          $0.widthValue = 50
          $0.heightType = NativeSwiftDimensionType.exact
          $0.heightValue = 10
          $0.minimumWidth = 100
          $0.layoutModifiers = [
            .dimension(horizontal: true, type: NativeSwiftDimensionType.exact, value: 50),
            .constraint(horizontal: true, required: false, minimum: 100, maximum: 200),
          ]
        }
      ]
    ) { $0.measureVersion = NativeSwiftMeasureVersion.enforceConstraints }
    let tree = Self.engine.frameTree(root: root, size: CGSize(width: 400, height: 400))
    #expect(tree.frame(ofComponent: 2)?.frame.width == 100)
  }

  // MARK: - Fixtures

  private final class Item: NativeLayoutItem {
    var layoutNode: NativeLayoutNode
    var layoutChildren: [Item]
    let layoutCache = NativeLayoutSizeCache()

    init(_ node: NativeLayoutNode, children: [Item]) {
      layoutNode = node
      layoutChildren = children
    }

    func layoutContentSize(fitting available: CGSize) -> CGSize { .zero }
  }

  private func item(
    _ kind: NativeLayoutNode.Kind, id: Int, children: [Item] = [],
    _ configure: (inout NativeLayoutNode) -> Void = { _ in }
  ) -> Item {
    var node = NativeLayoutNode(kind: kind)
    node.componentID = id
    node.componentKind = kind == .row ? "RowLayout" : kind == .column ? "ColumnLayout" : "BoxLayout"
    node.measureVersion = NativeSwiftMeasureVersion.compositional
    configure(&node)
    return Item(node, children: children)
  }

  private func weighted(_ id: Int, _ weight: Float) -> Item {
    item(.box, id: id) {
      $0.widthType = NativeSwiftDimensionType.weight
      $0.widthValue = CGFloat(weight)
      $0.layoutModifiers = [
        .dimension(horizontal: true, type: NativeSwiftDimensionType.weight, value: weight),
        .dimension(horizontal: false, type: NativeSwiftDimensionType.exact, value: 20),
      ]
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
