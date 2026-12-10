import Foundation
import Testing

@testable import RcNativePlayerCore

/// Documents outside `CanvasWireOrderMatrix` that tests compare with AndroidX: the golden
/// generator (scripts/canvas-androidx-goldens) plays each one into `androidx-goldens/shapes.json`.
enum CanvasAndroidXShapes {
  typealias GoldenDocument = NativeSwiftCanvasAndroidXDifferentialTests.GoldenDocument

  /// A canvas in a layout that appends a text to itself and draws it.
  static let selfAppendingTextInLayout = "shape-selfAppendingTextInLayout"

  /// A root running an action that writes a value another value, declared before it, reads.
  static let runActionDerivedValue = "shape-runActionDerivedValue"

  /// Each shape's document, by name.
  static var documents: [String: Data] {
    [
      selfAppendingTextInLayout: NativeSwiftComponentPaintTests.selfAppendingTextDocument,
      runActionDerivedValue: NativeSwiftActionResolutionTests.runActionDerivedValueDocument,
    ]
  }

  static let goldens: Result<[String: GoldenDocument], any Error> = Result {
    let json = try NativeTestFixtures.data("androidx-goldens/shapes.json")
    let decoded = try JSONDecoder().decode(
      NativeSwiftCanvasAndroidXDifferentialTests.Goldens.self, from: json)
    return Dictionary(uniqueKeysWithValues: decoded.documents.map { ($0.name, $0) })
  }

  /// AndroidX's paints of the shape `name`, recorded from the document the test plays.
  static func golden(_ name: String) throws -> GoldenDocument {
    let golden = try #require(try goldens.get()[name], "no golden: regenerate")
    try #require(
      golden.document == documents[name]?.base64EncodedString(),
      "the document changed since the goldens were recorded: regenerate")
    try #require(golden.error == nil, "AndroidX refused the document: \(golden.error ?? "")")
    return golden
  }
}
