import Foundation
import RcNativePlayerTestDocuments

@testable import RcNativePlayerCore

extension ImagePlacementDocument {
  /// The first of the boxes around the image; each has an id for itself and one for its content.
  private static let firstFrameID = 20

  static func data(
    _ image: FractionalImage, stored orientation: StoredOrientation = .upright
  ) throws -> Data {
    let boxes = image.frames.dropLast()
    let imageModifiers = image.frames.last ?? []
    let photo = try PlacementBitmap.png(image.bitmap, stored: orientation)
    return try document([orientation.storedSize(of: image.bitmap)], pngs: [photo]) { wire in
      for (index, modifiers) in boxes.enumerated() {
        box(firstFrameID + 2 * index, in: wire) { write(modifiers, in: wire) }
      }
      self.image(0, image.scale, in: wire) { write(imageModifiers, in: wire) }
      wire.end(2 * boxes.count)
    }
  }

  /// Opens a box, which two `end`s close.
  private static func box(_ boxID: Int, in wire: NativeTestWire, modifiers: () -> Void) {
    wire.u8(NativeSwiftWireOpcode.layoutBox).declare(boxID).int(NativeTestWire.noAnimationID)
      .int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.top)
    modifiers()
    wire.u8(NativeSwiftWireOpcode.layoutContent).declare(boxID + NativeTestWire.contentIDOffset)
  }

  private static func write(_ modifiers: [ImageModifier], in wire: NativeTestWire) {
    typealias Op = NativeSwiftWireOpcode
    typealias Dimension = NativeSwiftDimensionType
    for modifier in modifiers {
      switch modifier {
      case .width(let points): wire.u8(Op.modifierWidth).int(Dimension.exact).float(points)
      case .height(let points): wire.u8(Op.modifierHeight).int(Dimension.exact).float(points)
      case .widthShare(let share): wire.u8(Op.modifierWidth).int(Dimension.fill).float(share)
      case .heightShare(let share): wire.u8(Op.modifierHeight).int(Dimension.fill).float(share)
      case .leastWidth: wire.u8(Op.modifierWidth).int(Dimension.intrinsicMin).float(0)
      case .greatestWidth: wire.u8(Op.modifierWidth).int(Dimension.intrinsicMax).float(0)
      case .padding(let before, let after):
        wire.u8(Op.modifierPadding).float(before).float(before).float(after).float(after)
      case .sidePadding(let left, let right):
        wire.u8(Op.modifierPadding).float(left).float(0).float(right).float(0)
      }
    }
  }
}
