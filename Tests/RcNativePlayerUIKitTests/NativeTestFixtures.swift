import Foundation
import RcNativePlayerTestDocuments

@testable import RcNativePlayerCore

/// The platform tests' fixtures, copied into this test bundle by the manifest's `.copy("Fixtures")`.
///
/// The fonts live here, with the `.rc` documents the platform suites lay out or draw. The other
/// `.rc` documents belong to `RcNativePlayerCoreTests`, which has its own copy of this helper
/// reading its own bundle, so the core suite can run without the platform targets.
enum NativeTestFixtures {
  struct Missing: Error, CustomStringConvertible {
    let name: String
    var description: String { "test fixture not bundled: Fixtures/\(name)" }
  }

  static func url(_ name: String) throws -> URL {
    guard let directory = Bundle.module.url(forResource: "Fixtures", withExtension: nil) else {
      throw Missing(name: name)
    }
    let url = directory.appendingPathComponent(name)
    guard FileManager.default.fileExists(atPath: url.path) else { throw Missing(name: name) }
    return url
  }

  static func data(_ name: String) throws -> Data {
    try Data(contentsOf: url(name))
  }
}

// MARK: - Wire operations

/// The AndroidX operations the bitmap documents are written from, one builder per operation.
extension NativeTestWire {
  typealias Op = NativeSwiftWireOpcode

  /// The root component's id; each test document has one root.
  static let rootComponentID = 1
  /// The animation id of a layout with no enter or exit animation, as AndroidX writes it.
  static let noAnimationID = -1
  /// A `DrawBitmapScaled` content description id when there is none.
  static let noContentDescriptionID = 0
  /// Where a packed wire word's high half starts: `BitmapData`'s type and encoding.
  static let highHalfShift = 16

  func beginRoot() { u8(Op.layoutRoot).int(Self.rootComponentID) }

  /// A `CanvasLayout` `id` of exactly `side`×`side`, opening its `CanvasContent` `contentID`;
  /// closed by `end(2)`.
  func beginCanvas(id: Int, side: Float, contentID: Int) {
    u8(Op.layoutCanvas).int(id).int(Self.noAnimationID)
    for opcode in [Op.modifierWidth, Op.modifierHeight] {
      u8(opcode).int(NativeSwiftDimensionType.exact).float(side)
    }
    u8(Op.layoutCanvasContent).int(contentID)
  }

  /// Closes the `count` innermost containers.
  func end(_ count: Int = 1) {
    for _ in 0..<count { u8(Op.containerEnd) }
  }

  /// An inline `BitmapData` `id` of `png`, a `width`×`height` PNG.
  func inlinePNG(id: Int, _ png: Data, width: Int, height: Int) {
    let typeAndWidth = NativeSwiftBitmapType.pngARGB8888 << Self.highHalfShift | width
    let encodingAndHeight = NativeSwiftBitmapEncoding.inline << Self.highHalfShift | height
    u8(Op.dataBitmap).int(id).int(typeAndWidth).int(encodingAndHeight).int(png.count)
    for byte in png { u8(Int(byte)) }
  }

  /// A `BitmapData` `id` declared by `url`, a `width`×`height` PNG the host resolves.
  func urlBitmap(id: Int, _ url: String, width: Int, height: Int) {
    let typeAndWidth = NativeSwiftBitmapType.pngARGB8888 << Self.highHalfShift | width
    let encodingAndHeight = NativeSwiftBitmapEncoding.url << Self.highHalfShift | height
    let reference = Array(url.utf8)
    u8(Op.dataBitmap).int(id).int(typeAndWidth).int(encodingAndHeight).int(reference.count)
    for byte in reference { u8(Int(byte)) }
  }

  /// A `DrawBitmapScaled` of bitmap `imageID`'s `source` rectangle into `destination`, each
  /// `[left, top, right, bottom]`, without a content description.
  func drawBitmapScaled(
    imageID: Int, source: [Float], destination: [Float], scaleType: Int, scaleFactor: Float
  ) {
    u8(Op.drawBitmapScaled).int(imageID)
    for edge in source + destination { float(edge) }
    int(scaleType).float(scaleFactor).int(Self.noContentDescriptionID)
  }
}
