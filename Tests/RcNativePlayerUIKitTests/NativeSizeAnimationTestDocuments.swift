import Foundation
import RcNativePlayerTestDocuments

@testable import RcNativePlayerCore

/// Documents the size-animation host tests build beyond the AndroidX oracle fixtures, all
/// `sizeAnimationDocumentSize` large.
enum NativeSizeAnimationTestDocuments {
  /// The box in `boxFollowingAMeasuredWidth()` as wide as `NativeTestDocuments.boxID` measures.
  static let followingBoxID = 11
  /// The float named `measuredBoxWidthName`, which sets `NativeTestDocuments.boxID`'s width.
  static let hostWidthVariableID = 570
  /// The float a `ComponentValue` fills with `NativeTestDocuments.boxID`'s measured width.
  static let measuredWidthVariableID = 571
  static let measuredBoxWidthName = "boxWidth"
  /// `NativeTestDocuments.boxID`'s width until the host writes another.
  static let initialMeasuredBoxWidth: Float = 80
  /// The height of every box these documents hold: any height that shows them.
  static let boxHeight: Float = 10

  /// Box `NativeTestDocuments.boxID` as wide as the float named `measuredBoxWidthName`, and box
  /// `followingBoxID` as wide as the first one measures.
  static func boxFollowingAMeasuredWidth() -> Data {
    typealias Op = NativeSwiftWireOpcode
    let wire = documentWire()
    wire.u8(Op.dataFloat).int(hostWidthVariableID).float(initialMeasuredBoxWidth)
      .named(hostWidthVariableID, NativeTestWire.NamedType.float, measuredBoxWidthName)
    wire.u8(Op.componentValue).int(NativeSwiftComponentValueType.width)
      .int(NativeTestDocuments.boxID).int(measuredWidthVariableID)
    wire.u8(Op.layoutRoot).int(1)
    wire.box(
      id: NativeTestDocuments.boxID, size: reading(hostWidthVariableID),
      height: boxHeight)
    wire.box(
      id: followingBoxID, size: reading(measuredWidthVariableID), height: boxHeight)
    wire.u8(Op.containerEnd)
    return wire.data
  }

  /// Box `NativeTestDocuments.boxID` as wide as the last touch's x.
  static func boxAsWideAsTheTouch() -> Data {
    typealias Op = NativeSwiftWireOpcode
    let wire = documentWire()
    wire.u8(Op.layoutRoot).int(1)
    wire.box(
      id: NativeTestDocuments.boxID, size: reading(NativeSwiftSystemVariables.touchX),
      height: boxHeight)
    wire.u8(Op.containerEnd)
    return wire.data
  }

  /// A wire that starts with the header of a `sizeAnimationDocumentSize` document.
  private static func documentWire() -> NativeTestWire {
    let wire = NativeTestWire()
    wire.header(
      width: Int(sizeAnimationDocumentSize.width), height: Int(sizeAnimationDocumentSize.height))
    return wire
  }

  /// The float word that reads variable `variableID`.
  private static func reading(_ variableID: Int) -> Float {
    Float(bitPattern: NativeSwiftFloatExpression.referenceWord(UInt32(variableID)))
  }
}
