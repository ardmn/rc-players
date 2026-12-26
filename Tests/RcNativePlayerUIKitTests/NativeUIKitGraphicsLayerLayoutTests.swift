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
    private static let otherSide: CGFloat = 60
    /// An attribute's tag holds its id in the low bits and its type above them.
    private static let typeShift = 10

    struct Scene: Sendable {
      var scale: Float
      /// In degrees, as the document writes a rotation.
      var rotation: Float
      var origin: Float
      var translation: Float
      var isHalfAsWideAsTheDocument: Bool
    }

    /// Every combination: no size at all, mirrored, smaller, unchanged and larger; the turns that
    /// keep, mix and swap the sides; an origin at the start, the center and the end.
    nonisolated static let scenes: [Scene] = {
      let eighthTurn: Float = 45
      let anyDistance: Float = 7
      var scenes: [Scene] = []
      for scale: Float in [0, -1, 0.5, 1, 2] {
        for rotation in [0, eighthTurn, 2 * eighthTurn] {
          for origin: Float in [0, 0.5, 1] {
            for translation in [0, anyDistance] {
              for isHalf in [false, true] {
                scenes.append(
                  Scene(
                    scale: scale, rotation: rotation, origin: origin, translation: translation,
                    isHalfAsWideAsTheDocument: isHalf))
              }
            }
          }
        }
      }
      return scenes
    }()

    @Test(arguments: scenes)
    func everyLayoutKeepsTheSizeAndThePlace(_ scene: Scene) async throws {
      let view = try await Self.componentView(scene)

      for side in [Self.documentSide, Self.documentSide, Self.otherSide, Self.documentSide] {
        view.frame = CGRect(x: 0, y: 0, width: side, height: side)
        view.setNeedsLayout()
        view.layoutIfNeeded()

        let box = try #require(view.descendant(withID: Self.boxID))
        let width = scene.isHalfAsWideAsTheDocument ? side / 2 : CGFloat(Self.boxWidth)
        let expected = CGRect(x: 0, y: 0, width: width, height: CGFloat(Self.boxHeight))
        #expect(Self.isSame(box.documentFrame(documentScale: 1), expected))
      }
    }

    private static func isSame(_ frame: CGRect, _ expected: CGRect) -> Bool {
      let rounding = 0.001
      return abs(frame.minX - expected.minX) < rounding
        && abs(frame.minY - expected.minY) < rounding
        && abs(frame.width - expected.width) < rounding
        && abs(frame.height - expected.height) < rounding
    }

    /// A root that holds one box under a graphics layer.
    private static func componentView(_ scene: Scene) async throws -> NativeComponentView {
      let attributes: [(id: Int, value: Float)] = [
        (Attribute.scaleX, scene.scale), (Attribute.scaleY, scene.scale),
        (Attribute.rotationZ, scene.rotation),
        (Attribute.transformOriginX, scene.origin), (Attribute.transformOriginY, scene.origin),
        (Attribute.translationX, scene.translation), (Attribute.translationY, scene.translation),
      ]
      let wire = NativeTestWire()
      wire.header(width: Int(documentSide), height: Int(documentSide))
      wire.u8(Op.layoutRoot).int(1)
      wire.u8(Op.layoutBox).int(boxID).int(-1).int(NativeSwiftPositioning.start)
        .int(NativeSwiftPositioning.top)
      if scene.isHalfAsWideAsTheDocument {
        wire.u8(Op.modifierWidth).int(NativeSwiftDimensionType.fill).float(0.5)
      } else {
        wire.u8(Op.modifierWidth).int(NativeSwiftDimensionType.exact).float(boxWidth)
      }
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
