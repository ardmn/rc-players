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

  /// A root running `counter := counter + 1` each frame.
  static let runActionCounter = "shape-runActionCounter"

  /// A clicked box whose click writes a value a run action also writes each frame.
  static let clickBesideRunAction = "shape-clickBesideRunAction"

  /// A root whose run action copies an expression of a host-written named value.
  static let runActionReadingAHostValue = "shape-runActionReadingAHostValue"

  /// A root whose run action evaluates an expression id that holds none, then steps a counter.
  static let runActionWithAMissingExpression = "shape-runActionWithAMissingExpression"

  /// A root whose run action sends a host action, then steps a counter.
  static let runActionWithAHostAction = "shape-runActionWithAHostAction"

  /// Each shape's document, by name.
  static var documents: [String: Data] {
    [
      selfAppendingTextInLayout: NativeSwiftComponentPaintTests.selfAppendingTextDocument,
      runActionDerivedValue: NativeSwiftActionResolutionTests.runActionDerivedValueDocument,
      runActionCounter: RunActionSpec.runActionCounterDocument,
      clickBesideRunAction: RunActionSpec.clickBesideRunActionDocument,
      runActionReadingAHostValue: RunActionSpec.runActionReadingAHostValueDocument,
      runActionWithAMissingExpression: RunActionSpec.runActionWithAMissingExpressionDocument,
      runActionWithAHostAction: RunActionSpec.runActionWithAHostActionDocument,
    ]
  }

  private typealias RunActionSpec = NativeSwiftRunActionSpecTests

  /// The host events before `frame`'s paint in the shape `name`: the matrix's host writes, or a
  /// click before each of `RunActionSpec.clickFrames`.
  static func hostEvents(
    _ name: String, beforeFrame frame: Int
  ) -> [CanvasWireOrderMatrix.HostEvent] {
    switch name {
    case clickBesideRunAction:
      RunActionSpec.clickFrames.contains(frame) ? [.click] : []
    case runActionReadingAHostValue:
      zip(CanvasWireOrderMatrix.eventFrames, CanvasWireOrderMatrix.hostWrites)
        .filter { eventFrame, _ in eventFrame == frame }.map { _, written in .write(written) }
    default: []
    }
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
