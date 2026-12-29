import CoreGraphics
import Foundation
import RcNativePlayerTestDocuments
import Testing

/// The box a picture is clipped to and the rectangle the whole bitmap is scaled into, in points.
struct ImagePlace {
  let bitmap: BitmapSize
  let box: CGRect
  var picture: CGRect

  /// The part of the picture the box shows; nil when it shows nothing.
  var visiblePicture: CGRect? {
    let visible = box.intersection(picture)
    return visible.isEmpty ? nil : visible
  }
}

/// Each scene's rectangles, a box and a picture for each image. Printed by AndroidX 81a15b38f0c7,
/// `ImageLayout` and `ImageScaling`.
struct AndroidXImagePlaces {
  static let whole = Result { try AndroidXImagePlaces(fixture: "image-placement-androidx.txt") }
  static let fractions = Result {
    try AndroidXImagePlaces(fixture: "image-placement-fractions-androidx.txt")
  }

  private let rectangles: [String: [CGRect]]

  private init(fixture: String) throws {
    let text = String(decoding: try NativeTestFixtures.data(fixture), as: UTF8.self)
    let rows = text.split(separator: "\n").filter { !$0.hasPrefix("#") }
    rectangles = try Dictionary(
      uniqueKeysWithValues: rows.map { row in
        let cells = row.components(separatedBy: " | ")
        return (cells[0], try cells.dropFirst().map(Self.rectangle))
      })
  }

  /// Where each of `bitmaps` belongs in the scene of the row `key`.
  func places(_ key: String, bitmaps: [BitmapSize]) throws -> [ImagePlace] {
    let rectangles = try #require(rectangles[key], "no place for \(key)")
    try #require(rectangles.count == 2 * bitmaps.count)
    return bitmaps.enumerated().map { index, bitmap in
      ImagePlace(
        bitmap: bitmap, box: rectangles[2 * index], picture: rectangles[2 * index + 1])
    }
  }

  private static func rectangle(_ edges: String) throws -> CGRect {
    let lengths = try edges.split(separator: " ").map(length)
    try #require(lengths.count == 4, "not `left top right bottom`: \(edges)")
    // A rectangle whose edges have crossed shows nothing.
    return CGRect(
      x: lengths[0], y: lengths[1], width: max(0, lengths[2] - lengths[0]),
      height: max(0, lengths[3] - lengths[1]))
  }

  /// A length written `12`, `12.5` or `25/2`.
  private static func length(_ text: Substring) throws -> CGFloat {
    let terms = try text.split(separator: "/").map { term in
      CGFloat(try #require(Double(term), "not a length: \(text)"))
    }
    return terms.dropFirst().reduce(terms[0], /)
  }
}
