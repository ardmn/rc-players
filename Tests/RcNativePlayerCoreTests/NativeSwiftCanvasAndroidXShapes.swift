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

  /// `runActionCounter` with an unhandled host event between frames.
  static let runActionCounterAfterAHostEvent = "shape-runActionCounterAfterAHostEvent"

  /// A canvas in a layout whose run action writes a text and whose paint data sets the stroke.
  static let paintChangingCanvasInLayout = "shape-paintChangingCanvasInLayout"

  /// A canvas in a layout whose run action appends to a text, then draws it.
  static let runActionAppendingToItsDrawnTextInLayout =
    "shape-runActionAppendingToItsDrawnTextInLayout"

  /// A canvas in a layout whose run action copies the box's width as text, then draws it.
  static let runActionTextInLayout = "shape-runActionTextInLayout"

  /// `runActionTextInLayout` with an unhandled host event between frames.
  static let runActionTextAfterAHostEvent = "shape-runActionTextAfterAHostEvent"

  /// A clicked box naming its host actions by texts the root writes after it.
  static let actionTextsWrittenLater = "shape-actionTextsWrittenLater"

  /// A canvas in a layout whose run action steps a counter, with the counter's text declared
  /// before the run action, then draws the text.
  static let counterTextBeforeTheRunActionInLayout = "shape-counterTextBeforeTheRunActionInLayout"

  /// `counterTextBeforeTheRunActionInLayout` with the text declared after the run action.
  static let counterTextAfterTheRunActionInLayout = "shape-counterTextAfterTheRunActionInLayout"

  /// A canvas in a layout whose run action copies the width, with a sum of the copy and a scaled
  /// host value declared before the canvas, ahead of the scaled value, then drawn.
  static let canvasWriteReadBeforeTheCanvasInLayout = "shape-canvasWriteReadBeforeTheCanvasInLayout"

  /// `canvasWriteReadBeforeTheCanvasInLayout` with the sum declared after the run action.
  static let canvasWriteReadAfterTheRunActionInLayout =
    "shape-canvasWriteReadAfterTheRunActionInLayout"

  /// A canvas in a layout drawing a counter, beside a box whose width a component value binds.
  static let counterBesideAnUnreadComponentValueInLayout =
    "shape-counterBesideAnUnreadComponentValueInLayout"

  /// `counterBesideAnUnreadComponentValueInLayout` without the component value.
  static let counterWithoutAComponentValueInLayout = "shape-counterWithoutAComponentValueInLayout"

  /// A canvas in a layout whose two run actions copy the width, then step the copy.
  static let twoRunActionsWritingOneValueInLayout = "shape-twoRunActionsWritingOneValueInLayout"

  /// A canvas in a layout drawing `y`, which reads a value two writers declare around it and a
  /// value the canvas writes.
  static let twoWritersAroundAnOutsideReadInLayout = "shape-twoWritersAroundAnOutsideReadInLayout"

  /// A canvas in a layout rewriting an integer, reading `x`, then copying the integer into `x` by
  /// an integer run action.
  static let integerRunActionAfterAForwardReadInLayout =
    "shape-integerRunActionAfterAForwardReadInLayout"

  /// A canvas in a layout whose two run actions each write the other's value plus one.
  static let cycleOfTwoRunActionsInLayout = "shape-cycleOfTwoRunActionsInLayout"

  /// A canvas in a layout whose two run actions each step one counter.
  static let twoRunActionsSteppingOneCounterInLayout =
    "shape-twoRunActionsSteppingOneCounterInLayout"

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
      runActionCounterAfterAHostEvent: RunActionSpec.runActionCounterDocument,
      paintChangingCanvasInLayout: RunActionSpec.paintChangingDocument,
      runActionAppendingToItsDrawnTextInLayout: RunActionSpec
        .runActionAppendingToItsDrawnTextDocument,
      runActionTextInLayout: RunActionSpec.runActionTextDocument(
        playingASound: false, hostCallTargets: false),
      runActionTextAfterAHostEvent: RunActionSpec.runActionTextDocument(
        playingASound: false, hostCallTargets: false),
      actionTextsWrittenLater: RunActionSpec.actionTextsWrittenLaterDocument,
      counterTextBeforeTheRunActionInLayout: RunActionSpec.counterTextDocument(.beforeTheRunAction),
      counterTextAfterTheRunActionInLayout: RunActionSpec.counterTextDocument(.afterTheRunAction),
      canvasWriteReadBeforeTheCanvasInLayout: LaidOutSteps.canvasWriteReadDocument(
        .beforeTheCanvas),
      canvasWriteReadAfterTheRunActionInLayout: LaidOutSteps.canvasWriteReadDocument(
        .afterTheRunAction),
      counterBesideAnUnreadComponentValueInLayout: PaintReplay.counterDocument(
        bindingTheBoxWidth: true),
      counterWithoutAComponentValueInLayout: PaintReplay.counterDocument(bindingTheBoxWidth: false),
      twoRunActionsWritingOneValueInLayout: PaintReplay.twoRunActionsDocument,
      twoWritersAroundAnOutsideReadInLayout: PaintReplayMatrixTests.twoWritersAroundAnOutsideRead,
      integerRunActionAfterAForwardReadInLayout: FrameBoundary
        .integerRunActionAfterAForwardReadDocument,
      cycleOfTwoRunActionsInLayout: FrameBoundary.cycleOfTwoRunActionsDocument,
      twoRunActionsSteppingOneCounterInLayout: FrameBoundary
        .twoRunActionsSteppingOneCounterDocument,
    ].merging(PaintReplayMatrix.goldenShapes) { shape, _ in shape }
  }

  private typealias RunActionSpec = NativeSwiftRunActionSpecTests
  private typealias LaidOutSteps = NativeSwiftRunActionLaidOutStepsTests
  private typealias PaintReplay = NativeSwiftPaintReplayTests
  private typealias PaintReplayMatrixTests = NativeSwiftPaintReplayMatrixTests
  private typealias FrameBoundary = NativeSwiftFrameBoundaryTests

  /// The host events before `frame`'s paint in the shape `name`: the matrix's host writes, clicks
  /// before `RunActionSpec.clickFrames`, or the spec's host event before the matrix's frames.
  static func hostEvents(
    _ name: String, beforeFrame frame: Int
  ) -> [CanvasWireOrderMatrix.HostEvent] {
    switch name {
    case clickBesideRunAction:
      RunActionSpec.clickFrames.contains(frame) ? [.click] : []
    case runActionReadingAHostValue, canvasWriteReadBeforeTheCanvasInLayout,
      canvasWriteReadAfterTheRunActionInLayout:
      zip(CanvasWireOrderMatrix.eventFrames, CanvasWireOrderMatrix.hostWrites)
        .filter { eventFrame, _ in eventFrame == frame }.map { _, written in .write(written) }
    case runActionCounterAfterAHostEvent, runActionTextAfterAHostEvent:
      CanvasWireOrderMatrix.eventFrames.contains(frame) ? [RunActionSpec.hostEvent] : []
    case actionTextsWrittenLater:
      switch frame {
      case CanvasWireOrderMatrix.eventFrames[0]: [.write(RunActionSpec.writtenHostValue)]
      case RunActionSpec.namingClickFrame: [.click]
      default: []
      }
    default: PaintReplayMatrix.goldenHostEvents(name, beforeFrame: frame)
    }
  }

  /// Applies `event` to `session` as the golden probe does; returns what the host saw, in the
  /// golden's `actions` form.
  static func apply(
    _ event: CanvasWireOrderMatrix.HostEvent, to session: NativeSwiftDocumentSession,
    timeSeconds: TimeInterval
  ) throws -> [[String]] {
    switch event {
    case .write(let written):
      _ = session.setFloat(written, for: CanvasWireOrderMatrix.hostVariableName)
      return []
    case .click:
      let events = try session.click(
        componentID: CanvasWireOrderMatrix.clickBoxID, timeSeconds: timeSeconds)
      return (events ?? []).map(hostSaw)
    case .event(let type, let metadata, let eventData):
      let dispatch = try session.dispatchEvent(
        type: type, metadata: metadata, data: eventData, timeSeconds: timeSeconds)
      return [[hostEventAction, "\(dispatch.handledFlags.reduce(0, |))"]]
    }
  }

  /// The golden's `actions` kinds (CanvasGoldenProbe): a named action, an id action, an event.
  static let (namedAction, idAction, hostEventAction) = ("named", "id", "event")

  /// `event` in the golden's `actions` form.
  static func hostSaw(_ event: NativeSwiftEvent) -> [String] {
    switch event {
    case .namedAction(let name, let actionValue):
      if case .text(let text) = actionValue {
        [namedAction, name, text]
      } else {
        [namedAction, name, "\(actionValue)"]
      }
    case .actionWithMetadata(let actionID, let metadata): [idAction, "\(actionID)", metadata]
    default: ["\(event)"]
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
