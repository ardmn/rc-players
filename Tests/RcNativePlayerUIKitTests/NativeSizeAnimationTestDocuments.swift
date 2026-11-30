import CoreGraphics
import Foundation
import RcNativePlayerTestDocuments

@testable import RcNativePlayerCore

/// A host size other than `sizeAnimationDocumentSize` in both dimensions, for resizes and captures.
let sizeAnimationResizedViewport = CGSize(width: 200, height: 150)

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

  /// Box `NativeTestDocuments.boxID` as wide as the float named `measuredBoxWidthName` and shown
  /// as the integer named `NativeTestDocuments.shownName` says, visible at first.
  static func boxWithAHostWidthAndVisibility() -> Data {
    typealias Op = NativeSwiftWireOpcode
    let wire = documentWire()
    wire.u8(Op.dataFloat).int(hostWidthVariableID).float(initialMeasuredBoxWidth)
      .named(hostWidthVariableID, NativeTestWire.NamedType.float, measuredBoxWidthName)
    wire.u8(Op.dataInt).int(visibilityVariableID).int(NativeSwiftVisibility.visible)
      .named(visibilityVariableID, NativeTestWire.NamedType.int, NativeTestDocuments.shownName)
    wire.u8(Op.layoutRoot).int(1)
    wire.box(
      id: NativeTestDocuments.boxID, size: reading(hostWidthVariableID),
      visibility: visibilityVariableID, height: boxHeight)
    wire.u8(Op.containerEnd)
    return wire.data
  }

  /// The integer that shows or hides the box in `boxWithAHostWidthAndVisibility()`.
  static let visibilityVariableID = 573

  /// The StateLayout in `boxBesideAStateLayout()`, and the integer that picks its branch.
  static let stateLayoutID = 20
  static let stateIndexVariableID = 572
  static let stateIndexName = "branch"

  /// Box `NativeTestDocuments.boxID` as wide as the float named `sizeAnimationHostValueName`
  /// (the oracle documents' write, `initialWidth` until then), beside a StateLayout whose branch
  /// the integer named `stateIndexName` picks: a branch switch rebuilds the AppKit view tree.
  static func boxBesideAStateLayout(initialWidth: Float) -> Data {
    typealias Op = NativeSwiftWireOpcode
    let wire = documentWire()
    wire.u8(Op.dataFloat).int(hostWidthVariableID).float(initialWidth)
      .named(hostWidthVariableID, NativeTestWire.NamedType.float, sizeAnimationHostValueName)
    wire.u8(Op.dataInt).int(stateIndexVariableID).int(0)
      .named(stateIndexVariableID, NativeTestWire.NamedType.int, stateIndexName)
    wire.u8(Op.layoutRoot).int(1)
    wire.box(id: NativeTestDocuments.boxID, size: reading(hostWidthVariableID), height: boxHeight)
    wire.u8(Op.layoutState).int(stateLayoutID).int(noLayoutAnimation)
      .int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.top).int(stateIndexVariableID)
    for (branch, side) in stateBranchSides.enumerated() {
      wire.box(id: stateLayoutID + 1 + branch, size: side)
    }
    wire.u8(Op.containerEnd)
    wire.u8(Op.containerEnd)
    return wire.data
  }

  /// The StateLayout's two branches, as squares of these sides: any two sizes.
  private static let stateBranchSides: [Float] = [10, 20]
  /// The animation id a component without a layout animation carries.
  private static let noLayoutAnimation = -1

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

  /// The text in `textWithAHostWidth()`, and its words: more than one fits on a line only at the
  /// initial width.
  static let textID = 12
  static let textStringID = 574
  static let wrappingText = "MMMM MMMM MMMM MMMM"

  /// Text `textID` (`NativeTestWire.text`'s style), aligned as `alignment` says, overflowing as
  /// `overflow` says on at most `maximumLines` lines, as wide as the float named
  /// `measuredBoxWidthName` and `textBoxHeight` tall.
  static func textWithAHostWidth(
    alignment: NativeSwiftTextAlignment = .left, overflow: Int = NativeSwiftTextOverflow.clip,
    maximumLines: Int = wrappingTextLines
  ) -> Data {
    typealias Op = NativeSwiftWireOpcode
    let wire = documentWire()
    wire.u8(Op.dataFloat).int(hostWidthVariableID).float(initialMeasuredBoxWidth)
      .named(hostWidthVariableID, NativeTestWire.NamedType.float, measuredBoxWidthName)
    wire.u8(Op.dataText).int(textStringID).utf8(wrappingText)
    wire.u8(Op.layoutRoot).int(1)
    wire.u8(Op.layoutText).int(textID).int(noLayoutAnimation).int(textStringID)
      .int(NativeTestDocuments.opaqueBlack)
    wire.float(textSize).int(textStyle).float(textWeight).int(noFontFamily).int(alignment.rawValue)
      .int(overflow).int(maximumLines)
    wire.u8(Op.modifierWidth).int(NativeSwiftDimensionType.exact).float(
      reading(hostWidthVariableID))
    wire.u8(Op.modifierHeight).int(NativeSwiftDimensionType.exact).float(textBoxHeight)
    wire.u8(Op.containerEnd)
    wire.u8(Op.containerEnd)
    return wire.data
  }

  /// `NativeTestWire.text`'s size, style (normal), weight and font family (none).
  private static let textSize: Float = 16
  private static let textStyle = 0
  private static let textWeight: Float = 400
  private static let noFontFamily = -1
  /// The lines `wrappingText` may take: one per word.
  static let wrappingTextLines = 4
  /// Tall enough for `wrappingText` on `wrappingTextLines` lines at `textSize`.
  private static let textBoxHeight: Float = 80

  /// The FitBox in `fitBoxWithAHostWidth()`, and its one alternative.
  static let fitBoxID = 13
  static let fitBoxContentID = 14
  /// The alternative's width: it fits at `initialMeasuredBoxWidth`, not at a narrower FitBox.
  static let fitBoxContentWidth: Float = 60
  /// The FitBox's content area: an id no component in the document uses.
  private static let fitBoxContentAreaID = 113

  /// FitBox `fitBoxID`, as wide as the float named `measuredBoxWidthName`, holding one box
  /// `fitBoxContentWidth` wide: narrower than that, nothing fits and the FitBox hides itself.
  static func fitBoxWithAHostWidth() -> Data {
    typealias Op = NativeSwiftWireOpcode
    let wire = documentWire()
    wire.u8(Op.dataFloat).int(hostWidthVariableID).float(initialMeasuredBoxWidth)
      .named(hostWidthVariableID, NativeTestWire.NamedType.float, measuredBoxWidthName)
    wire.u8(Op.layoutRoot).int(1)
    wire.u8(Op.layoutFitBox).int(fitBoxID).int(noLayoutAnimation)
      .int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.top)
    wire.u8(Op.modifierWidth).int(NativeSwiftDimensionType.exact).float(
      reading(hostWidthVariableID))
    wire.u8(Op.modifierHeight).int(NativeSwiftDimensionType.exact).float(boxHeight)
    wire.u8(Op.layoutContent).int(fitBoxContentAreaID)
    wire.box(id: fitBoxContentID, size: fitBoxContentWidth, height: boxHeight)
    wire.u8(Op.containerEnd)
    wire.u8(Op.containerEnd)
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
