#if canImport(UIKit)
  import Foundation
  import RcNativePlayerTestDocuments
  import Testing
  import UIKit

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// A graphics layer changes how a component is painted, not its place or size: AndroidX lays it
  /// out first and hands the layer its width and height (LayoutComponent.java:787-807 at
  /// 81a15b38f0c7).
  @MainActor @Suite struct NativeUIKitGraphicsLayerLayoutTests {
    private typealias Op = NativeSwiftWireOpcode
    private typealias Attribute = NativeSwiftGraphicsLayerAttribute
    private static let boxID = 2
    private static let boxWidth: Float = 20
    private static let boxHeight: Float = 10
    private static let documentSide: CGFloat = 100

    /// In degrees, as the document writes a rotation.
    nonisolated private static let eighthTurn: Float = 45
    /// An attribute's tag holds its id in the low bits and its type above them.
    private static let typeShift = 10

    nonisolated private static let layers: [[(id: Int, value: Float)]] = [
      [(Attribute.scaleX, 2), (Attribute.scaleY, 2)],
      [(Attribute.rotationZ, eighthTurn)],
      [(Attribute.rotationZ, 2 * eighthTurn)],
      [(Attribute.scaleX, 0.5), (Attribute.rotationZ, eighthTurn)],
    ]

    @Test(arguments: layers.indices)
    func aSecondLayoutKeepsTheSizeAndThePlace(layer index: Int) async throws {
      let view = try await Self.componentView(Self.layers[index])
      view.frame = CGRect(x: 0, y: 0, width: Self.documentSide, height: Self.documentSide)
      view.layoutIfNeeded()
      let box = try #require(view.descendant(withID: Self.boxID))
      let center = box.center

      view.setNeedsLayout()
      view.layoutIfNeeded()

      let size = CGSize(width: CGFloat(Self.boxWidth), height: CGFloat(Self.boxHeight))
      #expect(Self.isSame(box.bounds.size, size))
      #expect(Self.isSame(box.documentFrame(documentScale: 1).size, size))
      #expect(box.center == center)
    }

    private static func isSame(_ size: CGSize, _ expected: CGSize) -> Bool {
      let rounding = 0.001
      return abs(size.width - expected.width) < rounding
        && abs(size.height - expected.height) < rounding
    }

    /// A root that holds one box under a graphics layer.
    private static func componentView(
      _ attributes: [(id: Int, value: Float)]
    ) async throws -> NativeComponentView {
      let wire = NativeTestWire()
      wire.header(width: Int(documentSide), height: Int(documentSide))
      wire.u8(Op.layoutRoot).int(1)
      wire.u8(Op.layoutBox).int(boxID).int(-1).int(NativeSwiftPositioning.start)
        .int(NativeSwiftPositioning.top)
      wire.u8(Op.modifierWidth).int(NativeSwiftDimensionType.exact).float(boxWidth)
      wire.u8(Op.modifierHeight).int(NativeSwiftDimensionType.exact).float(boxHeight)
      wire.u8(Op.modifierGraphicsLayer).int(attributes.count)
      for attribute in attributes {
        wire.int(attribute.id | NativeSwiftGraphicsLayerValueType.float << typeShift)
          .float(attribute.value)
      }
      wire.u8(Op.layoutContent).int(-1)
      for _ in ["content", "box", "root"] { wire.u8(Op.containerEnd) }

      let (_, frame) = try await NativePlayerEngine.open(
        prepared: NativeSwiftPreparedDocument.decode(data: wire.data),
        defaultMeasureVersion: NativeSwiftMeasureVersion.compositional)
      return NativeComponentView(
        node: NativeNode(
          swiftSnapshot: frame.snapshot.root, densityBehavior: frame.snapshot.densityBehavior),
        images: [:], fontNames: [:], offscreenTargets: NativeOffscreenTargets(),
        customComponents: RemoteComposeNativeCustomComponentRegistry(),
        onGesture: { _, _, _ in }, onCustomReturn: { _, _, _ in })
    }
  }
#endif
