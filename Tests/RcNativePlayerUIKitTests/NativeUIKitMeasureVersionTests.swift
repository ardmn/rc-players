import Foundation
import RcNativePlayerTestDocuments
import Testing

@testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

#if canImport(UIKit)
  import UIKit
#endif

/// The UIKit host lays a document out with the measure version the AppKit player does: version 5
/// (`COMPOSITIONAL_MEASURE`) for a document that declares no header key 17, unless the host's
/// `defaultMeasureVersion` says otherwise, and always the version a document declares.
@Suite struct NativeUIKitMeasureVersionTests {
  private typealias Op = NativeSwiftWireOpcode
  static let boxID = 5

  /// A 400×400 document holding one box with `width(50).widthIn(100, 200).height(10)`: 50 wide
  /// under version 5, where the bound only narrows constraints the width already fixed, and 100
  /// under version 4, where `widthIn` clamps the declared width.
  static func document(declaring measureVersion: Int?) -> Data {
    let wire = NativeTestWire()
    if let measureVersion {
      wire.u8(Op.header).int(nativeSwiftHeaderMagic | 1).int(0).int(0).int(3)
      wire.u16(NativeSwiftHeaderKey.documentWidth).u16(4).int(400)
      wire.u16(NativeSwiftHeaderKey.documentHeight).u16(4).int(400)
      wire.u16(NativeSwiftHeaderKey.featureMeasureVersion).u16(4).int(measureVersion)
    } else {
      wire.header(width: 400, height: 400)
    }
    wire.u8(Op.layoutRoot).int(1)
    wire.u8(Op.layoutBox).int(boxID).int(-1).int(NativeSwiftPositioning.start)
      .int(NativeSwiftPositioning.top)
    wire.u8(Op.modifierWidth).int(NativeSwiftDimensionType.exact).float(50)
    wire.u8(Op.modifierWidthIn).float(100).float(200)
    wire.u8(Op.modifierHeight).int(NativeSwiftDimensionType.exact).float(10)
    wire.u8(Op.layoutContent).int(-1).u8(Op.containerEnd)
    wire.u8(Op.containerEnd).u8(Op.containerEnd)
    return wire.data
  }

  /// The cases every test below runs: what the document declares, what the host defaults to (nil
  /// leaves the player's own default), and the version that must win.
  static let cases: [(declared: Int?, hostDefault: Int?, expected: Int)] = [
    (nil, nil, compositional),
    (nil, legacy, legacy),
    (legacy, nil, legacy),
    (legacy, compositional, legacy),
    (compositional, legacy, compositional),
  ]
  private static let legacy = NativeSwiftMeasureVersion.enforceConstraints
  private static let compositional = NativeSwiftMeasureVersion.compositional

  /// The engine the UIKit view opens its sessions through carries the host's default into the
  /// snapshot its views lay out from.
  @Test func theEngineOpensWithTheHostDefault() async throws {
    for testCase in Self.cases {
      let (_, frame) = try await NativePlayerEngine.open(
        prepared: NativeSwiftPreparedDocument.decode(
          data: Self.document(declaring: testCase.declared)),
        defaultMeasureVersion: testCase.hostDefault ?? NativeSwiftMeasureVersion.compositional)
      let box = try #require(frame.snapshot.root.node(withComponentID: Self.boxID))
      #expect(box.measureVersion == testCase.expected, "\(testCase)")
    }
  }

  #if canImport(UIKit)
    /// The UIKit component views lay the snapshot out with the version it carries.
    @MainActor @Test func theComponentViewsLayOutWithThatVersion() async throws {
      for testCase in Self.cases {
        let (_, frame) = try await NativePlayerEngine.open(
          prepared: NativeSwiftPreparedDocument.decode(
            data: Self.document(declaring: testCase.declared)),
          defaultMeasureVersion: testCase.hostDefault ?? NativeSwiftMeasureVersion.compositional)
        let snapshot = frame.snapshot
        let view = NativeComponentView(
          node: NativeNode(swiftSnapshot: snapshot.root, densityBehavior: snapshot.densityBehavior),
          images: [:], fontNames: [:], offscreenTargets: NativeOffscreenTargets(),
          customComponents: RemoteComposeNativeCustomComponentRegistry(),
          onGesture: { _, _, _ in }, onCustomReturn: { _, _, _ in })
        view.frame = CGRect(x: 0, y: 0, width: 400, height: 400)
        view.layoutIfNeeded()
        let box = try #require(view.descendant(withID: Self.boxID))
        let expectedWidth: CGFloat =
          testCase.expected == NativeSwiftMeasureVersion.compositional ? 50 : 100
        #expect(box.frame.width == expectedWidth, "\(testCase)")
        #expect(box.frame.height == 10, "\(testCase)")
      }
    }

    /// The player view's `defaultMeasureVersion` defaults to 5 and ignores a value that names no
    /// measure version.
    @MainActor @Test func thePlayerViewDefaultsToVersionFive() {
      let view = RemoteComposeNativePlayerView(data: Self.document(declaring: nil))
      #expect(view.defaultMeasureVersion == NativeSwiftMeasureVersion.compositional)
      view.defaultMeasureVersion = NativeSwiftMeasureVersion.enforceConstraints
      #expect(view.defaultMeasureVersion == NativeSwiftMeasureVersion.enforceConstraints)
      view.defaultMeasureVersion = 42
      #expect(view.defaultMeasureVersion == NativeSwiftMeasureVersion.enforceConstraints)
      let legacy = RemoteComposeNativePlayerView(
        data: Self.document(declaring: nil),
        defaultMeasureVersion: NativeSwiftMeasureVersion.enforceConstraints)
      #expect(legacy.defaultMeasureVersion == NativeSwiftMeasureVersion.enforceConstraints)
    }
  #endif
}

extension NativeSwiftNodeSnapshot {
  /// This node or the first descendant, depth first, with `componentID`. The core tests' copy
  /// lives in their own target, which this one does not link.
  fileprivate func node(withComponentID componentID: Int) -> NativeSwiftNodeSnapshot? {
    if self.componentID == componentID { return self }
    return children.lazy.compactMap { $0.node(withComponentID: componentID) }.first
  }
}
