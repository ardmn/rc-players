import Foundation
import RcNativePlayerTestDocuments

@testable import RcNativePlayerCore

/// A box that comes and goes with the target, drawn by a function of the document meanwhile.
extension InputAnimationDocument {
  private typealias Op = NativeSwiftWireOpcode

  private static let appearingBoxID = 25
  private static let appearanceID = 100
  private static let specID = 1
  private static let appearanceMilliseconds: Float = 300
  private static let appearingSide: Float = 20

  /// The function that draws the box while it appears or disappears: the box as it is.
  static func writeAppearance(in wire: NativeTestWire) {
    let arguments = 0
    wire.u8(Op.functionDefine).int(appearanceID).int(arguments)
    wire.u8(Op.drawContent)
    wire.end()
  }

  static func writeAppearingBox(in wire: NativeTestWire) {
    let containers = 2
    let easing = Int(NativeSwiftFloatEasingType.cubicLinear.rawValue)
    wire.u8(Op.layoutBox).int(appearingBoxID).int(NativeTestWire.noAnimationID)
      .int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.top)
    wire.u8(Op.modifierWidth).int(NativeSwiftDimensionType.exact).float(appearingSide)
    wire.u8(Op.modifierHeight).int(NativeSwiftDimensionType.exact).float(appearingSide)
    wire.u8(Op.modifierVisibility).int(targetID)
    wire.u8(Op.animationSpec).int(specID).float(appearanceMilliseconds).int(easing)
      .float(appearanceMilliseconds).int(easing)
      .int(NativeSwiftLayoutAnimation.custom).int(NativeSwiftLayoutAnimation.custom)
      .int(appearanceID).int(appearanceID)
    wire.u8(Op.layoutContent).int(appearingBoxID + NativeTestWire.contentIDOffset)
    wire.end(containers)
  }
}
