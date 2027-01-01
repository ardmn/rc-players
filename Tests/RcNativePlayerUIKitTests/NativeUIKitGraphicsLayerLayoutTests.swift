#if canImport(UIKit)
  import Foundation
  import RcNativePlayerTestDocuments
  import RcWireOperations
  import Testing
  import UIKit

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  /// A graphics layer changes how a component is painted, not its place or size: AndroidX lays it
  /// out first and hands the layer its width and height (LayoutComponent.java:788-808 at
  /// 81a15b38f0c7).
  @MainActor @Suite struct NativeUIKitGraphicsLayerLayoutTests {
    private typealias Op = NativeSwiftWireOpcode
    private typealias Attribute = NativeSwiftGraphicsLayerAttribute
    private static let boxID = 2
    private static let boxWidth: Float = 20
    private static let boxHeight: Float = 10
    private static let documentSide: CGFloat = 100
    private static let otherSide: CGFloat = 60
    /// Any place but the corner, another one along each axis.
    private static let offset: (x: Float, y: Float) = (13, 7)  // lint-ok: any

    struct Scene: Sendable {
      var scale: (x: Float, y: Float)
      /// In degrees, as the document writes a rotation.
      var rotation: Float
      var origin: Float
      var translation: Float
      let isHalfAsWideAsTheDocument: Bool
      var hasLayer = true
      /// On the `LayoutContent` around the box, which fills the root.
      var layerIsOnTheWrapper = false
    }

    /// Every combination: no size at all, mirrored, smaller, unchanged, larger and unlike along the
    /// two axes; the turns that keep, mix and swap the sides; an origin at the start, the center and
    /// the end.
    nonisolated static let scenes: [Scene] = {
      let eighthTurn: Float = 45
      let anyDistance: Float = 7
      var scenes: [Scene] = []
      let scales: [(x: Float, y: Float)] = [(0, 0), (-1, 1), (0.5, 0.5), (1, 1), (2, 2), (2, 0.5)]
      for scale in scales {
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
    func everyLayoutKeepsTheSizeThePlaceAndTheLayer(_ scene: Scene) async throws {
      let view = Self.componentView(of: try await Self.node(scene))

      for side in [Self.documentSide, Self.documentSide, Self.otherSide, Self.documentSide] {
        Self.layOut(view, side: side)

        try Self.expect(view, shows: scene, side: side)
      }
    }

    /// AndroidX fills the layer's attributes in at every paint, so nothing of an old one is left.
    @Test(arguments: scenes)
    func aNewDocumentLeavesNothingOfTheOldLayer(_ scene: Scene) async throws {
      var withoutEffect = scene
      withoutEffect.scale = (1, 1)
      withoutEffect.rotation = 0
      withoutEffect.translation = 0
      var withoutLayer = withoutEffect
      withoutLayer.hasLayer = false
      let view = Self.componentView(of: try await Self.node(scene))
      Self.layOut(view, side: Self.documentSide)

      for next in [withoutEffect, scene, withoutLayer, scene] {
        let isUpdated = view.update(node: try await Self.node(next), images: [:], fontNames: [:])
        Self.layOut(view, side: Self.documentSide)

        #expect(isUpdated)
        try Self.expect(view, shows: next, side: Self.documentSide)
      }
    }

    @Test(arguments: scenes)
    func aWrapperLaidOutAgainLooksAsInANewPlayer(_ scene: Scene) async throws {
      var wrapped = scene
      wrapped.layerIsOnTheWrapper = true
      let node = try await Self.node(wrapped)
      let view = Self.componentView(of: node)

      for side in [Self.documentSide, Self.otherSide, Self.documentSide] {
        Self.layOut(view, side: side)
        let opened = Self.componentView(of: node)
        Self.layOut(opened, side: side)

        for (corner, expected) in zip(try Self.corners(in: view), try Self.corners(in: opened)) {
          #expect(Self.isSame(corner, expected))
        }
      }
    }

    /// Where `view` shows the top left and the bottom right corner of the box.
    private static func corners(in view: NativeComponentView) throws -> [CGPoint] {
      let box = try #require(view.descendant(withID: boxID))
      return [CGPoint.zero, CGPoint(x: box.bounds.width, y: box.bounds.height)]
        .map { box.convert($0, to: view) }
    }

    private static func layOut(_ view: NativeComponentView, side: CGFloat) {
      view.frame = CGRect(x: 0, y: 0, width: side, height: side)
      view.setNeedsLayout()
      view.layoutIfNeeded()
    }

    /// The box has its laid-out frame, and its corners are where the layer takes them: scaled, then
    /// turned about the origin, then moved.
    private static func expect(
      _ view: NativeComponentView, shows scene: Scene, side: CGFloat,
      sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
      let box = try #require(view.descendant(withID: boxID))
      let width = scene.isHalfAsWideAsTheDocument ? side / 2 : CGFloat(boxWidth)
      let size = CGSize(width: width, height: CGFloat(boxHeight))
      let place = CGPoint(x: CGFloat(offset.x), y: CGFloat(offset.y))
      let frame = box.documentFrame(documentScale: 1)
      #expect(isSame(frame.origin, place), sourceLocation: sourceLocation)
      #expect(
        isSame(CGPoint(x: frame.width, y: frame.height), CGPoint(x: size.width, y: size.height)),
        sourceLocation: sourceLocation)

      let origin = CGPoint(
        x: size.width * CGFloat(scene.origin), y: size.height * CGFloat(scene.origin))
      let angle = CGFloat(scene.rotation) * .pi / 180
      for corner in [CGPoint.zero, CGPoint(x: size.width, y: size.height)] {
        let scaled = CGPoint(
          x: (corner.x - origin.x) * CGFloat(scene.scale.x),
          y: (corner.y - origin.y) * CGFloat(scene.scale.y))
        let painted = CGPoint(
          x: place.x + origin.x + CGFloat(scene.translation)
            + scaled.x * cos(angle) - scaled.y * sin(angle),
          y: place.y + origin.y + CGFloat(scene.translation)
            + scaled.x * sin(angle) + scaled.y * cos(angle))
        #expect(isSame(box.convert(corner, to: view), painted), sourceLocation: sourceLocation)
      }
    }

    private static func isSame(_ point: CGPoint, _ expected: CGPoint) -> Bool {
      let rounding = 0.001
      return abs(point.x - expected.x) < rounding && abs(point.y - expected.y) < rounding
    }

    /// A root that holds one box, under a graphics layer when the scene has one.
    private static func node(_ scene: Scene) async throws -> NativeNode {
      let wire = NativeTestWire()
      wire.header(width: Int(documentSide), height: Int(documentSide))
      wire.beginRoot()
      if scene.layerIsOnTheWrapper {
        wire.u8(Op.layoutContent).int(-1)
        writeLayer(scene, to: wire)
      }
      wire.u8(Op.layoutBox).int(boxID).int(NativeTestWire.noAnimationID)
        .int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.top)
      if scene.isHalfAsWideAsTheDocument {
        wire.u8(Op.modifierWidth).int(NativeSwiftDimensionType.fill).float(0.5)
      } else {
        wire.u8(Op.modifierWidth).int(NativeSwiftDimensionType.exact).float(boxWidth)
      }
      wire.u8(Op.modifierHeight).int(NativeSwiftDimensionType.exact).float(boxHeight)
      wire.u8(Op.modifierOffset).float(offset.x).float(offset.y)
      if scene.hasLayer, !scene.layerIsOnTheWrapper { writeLayer(scene, to: wire) }
      wire.u8(Op.layoutContent).int(-1)
      wire.end(scene.layerIsOnTheWrapper ? 4 : 3)

      let (_, frame) = try await NativePlayerEngine.open(
        prepared: NativeSwiftPreparedDocument.decode(data: wire.data),
        defaultMeasureVersion: NativeSwiftMeasureVersion.compositional)
      return NativeNode(
        swiftSnapshot: frame.snapshot.root, densityBehavior: frame.snapshot.densityBehavior)
    }

    private static func writeLayer(_ scene: Scene, to wire: NativeTestWire) {
      let attributes: [(id: Int, value: Float)] = [
        (Attribute.scaleX, scene.scale.x), (Attribute.scaleY, scene.scale.y),
        (Attribute.rotationZ, scene.rotation),
        (Attribute.transformOriginX, scene.origin), (Attribute.transformOriginY, scene.origin),
        (Attribute.translationX, scene.translation), (Attribute.translationY, scene.translation),
      ]
      let tagTypeShift = Int(GraphicsLayerAttribute.BitLayout.tagDataTypeShift)
      wire.u8(Op.modifierGraphicsLayer).int(attributes.count)
      for attribute in attributes {
        wire.int(attribute.id | NativeSwiftGraphicsLayerValueType.float << tagTypeShift)
          .float(attribute.value)
      }
    }

    private static func componentView(of node: NativeNode) -> NativeComponentView {
      NativeComponentView(
        node: node, images: [:], fontNames: [:], offscreenTargets: NativeOffscreenTargets(),
        customComponents: RemoteComposeNativeCustomComponentRegistry(),
        onGesture: { _, _, _ in }, onCustomReturn: { _, _, _ in })
    }
  }
#endif
