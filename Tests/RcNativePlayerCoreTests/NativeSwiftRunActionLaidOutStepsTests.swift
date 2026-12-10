import Foundation
import Testing

@testable @_spi(Conformance) @_spi(LayoutAnimation) import RcNativePlayerCore

/// Steps outside a laid-out canvas that read its `RUN_ACTION` writes, and paints at a shown width,
/// against AndroidX (RunActionOperation.java:80-98@eea249910d72).
@Suite struct NativeSwiftRunActionLaidOutStepsTests {
  typealias Shapes = CanvasAndroidXShapes
  typealias Matrix = CanvasWireOrderMatrix
  typealias RunActionSpec = NativeSwiftRunActionSpecTests
  typealias Differential = NativeSwiftCanvasAndroidXDifferentialTests

  // MARK: A step before the canvas reading a canvas write

  /// The host value and its scaled copy, declared after the reader so the walk rewrites the copy
  /// after the reader; the width the run action copies, and the expression it evaluates.
  static let hostValueID = 500
  static let scaledHostValueID = 501
  static let canvasWidthCopyID = 502
  static let widthExpressionID = 503
  /// `canvasWidthCopy + scaledHostValue`, and its text.
  static let sumID = 504
  static let sumTextID = 505

  /// Where the sum and its text sit: before the canvas, ahead of the scaled host value, or in the
  /// canvas after the run action, where AndroidX draws them settled.
  enum SumPlacement: String, CaseIterable, CustomTestStringConvertible, Sendable {
    case beforeTheCanvas
    case afterTheRunAction

    var testDescription: String { rawValue }

    var shape: String {
      switch self {
      case .beforeTheCanvas: Shapes.canvasWriteReadBeforeTheCanvasInLayout
      case .afterTheRunAction: Shapes.canvasWriteReadAfterTheRunActionInLayout
      }
    }
  }

  /// The sum and its text.
  static func sum(_ writer: Writer) {
    writer.floatExpression(
      sumID, [.variable(canvasWidthCopyID), .variable(scaledHostValueID), .add])
    writer.textFromFloat(sumTextID, .variable(sumID))
  }

  /// A canvas in a layout whose run action copies the box's width, then draws the text and a rect
  /// of the sum of that copy and the host value's scaled copy, the sum placed as `placement` says.
  static func canvasWriteReadDocument(_ placement: SumPlacement) -> Data {
    Matrix.layoutDocument(
      prelude: { document in
        document.floatConstant(canvasWidthCopyID, 0)
        document.floatExpression(widthExpressionID, [.variable(Matrix.widthID)])
        if placement == .beforeTheCanvas { sum(document) }
        document.floatConstant(hostValueID, 0)
        document.namedVariable(
          id: hostValueID, type: NativeSwiftNamedVariableType.float, name: Matrix.hostVariableName)
        document.floatExpression(
          scaledHostValueID,
          [.variable(hostValueID), .literal(RunActionSpec.hostValueScale), .multiply])
      },
      canvas: { canvas in
        canvas.runAction { $0.setFloat(canvasWidthCopyID, toExpression: widthExpressionID) }
        if placement == .afterTheRunAction { sum(canvas) }
        canvas.drawText(sumTextID)
        canvas.drawRect(widthFrom: sumID)
      })
  }

  /// Each frame draws the sum a step before the canvas computes, at the value AndroidX settles on
  /// once the walk rewrites both operands: AndroidX's frame of lag is dropped (R40) (goldens
  /// shape-canvasWriteReadBeforeTheCanvasInLayout, shape-canvasWriteReadAfterTheRunActionInLayout).
  @Test(arguments: RunActionSpec.FrameShown.allCases)
  func aStepBeforeTheCanvasDrawsTheValueAndroidXSettlesOn(
    shown: RunActionSpec.FrameShown
  ) throws {
    let shape = SumPlacement.beforeTheCanvas.shape
    let golden = try Shapes.golden(shape)
    let settled = try Shapes.golden(SumPlacement.afterTheRunAction.shape).paints
      .map(RunActionSpec.DrawnFrame.init(paint:))
    let shownFrames = golden.paints.indices.filter { shown.includes(golden.paints[$0]) }

    let (swift, _) = try RunActionSpec.replay(shape, golden)

    #expect(!shownFrames.isEmpty)
    #expect(shownFrames.map { swift[$0].texts } == shownFrames.map { settled[$0].texts })
    #expect(shownFrames.map { swift[$0].rightEdges } == shownFrames.map { settled[$0].rightEdges })
  }

  /// What the canvas of the sum placed before it draws in `golden`'s frames through `lastFrame`:
  /// the host writes `USER:t` before the frames `beforeTheFrame` names, and between the layout and
  /// the paint at the shown width of the frames `beforeThePaint` names.
  static func sumBeforeTheCanvasFrames(
    _ golden: Differential.GoldenDocument, through lastFrame: Int,
    writingBeforeTheFrame beforeTheFrame: [Int: Float], beforeThePaint: [Int: Float] = [:]
  ) throws -> [RunActionSpec.DrawnFrame] {
    let session = try NativeSwiftDocumentSession.open(
      data: canvasWriteReadDocument(.beforeTheCanvas))
    return try golden.paints.prefix { $0.frame <= lastFrame }.map { paint in
      let timeSeconds = Differential.seconds(of: paint)
      let write = { (written: Float?) in
        _ = try written.map { try Shapes.apply(.write($0), to: session, timeSeconds: timeSeconds) }
      }
      try write(beforeTheFrame[paint.frame])
      let commands = try Differential.frameCommands(session, paint, timeSeconds: timeSeconds) {
        try write(beforeThePaint[paint.frame])
      }
      return RunActionSpec.DrawnFrame(commands: commands, hostSaw: [])
    }
  }

  /// A host write between a frame and its paint at the shown width reaches the sum a step before
  /// the canvas computes: the paint draws the settled sum of the new value, and the next frame
  /// draws what a session that got the write before that frame draws.
  // Expected paint: the settled golden's frame of the write, which AndroidX paints right after it.
  @Test func aHostWriteBeforeAPaintAtTheShownWidthReachesAStepBeforeTheCanvas() throws {
    let golden = try Shapes.golden(SumPlacement.beforeTheCanvas.shape)
    let settled = try Shapes.golden(SumPlacement.afterTheRunAction.shape).paints
    let writeFrame = Matrix.eventFrames[1]
    let nextFrame = writeFrame + 1
    let written = Matrix.hostWrites[1]
    let earlierWrite = [Matrix.eventFrames[0]: Matrix.hostWrites[0]]
    let settledPaint = try #require(settled.first { $0.frame == writeFrame })

    let writtenBeforeThePaint = try Self.sumBeforeTheCanvasFrames(
      golden, through: nextFrame, writingBeforeTheFrame: earlierWrite,
      beforeThePaint: [writeFrame: written])
    let writtenBeforeTheNextFrame = try Self.sumBeforeTheCanvasFrames(
      golden, through: nextFrame,
      writingBeforeTheFrame: earlierWrite.merging([nextFrame: written]) { $1 })

    #expect(writtenBeforeThePaint[writeFrame - 1] == RunActionSpec.DrawnFrame(paint: settledPaint))
    #expect(writtenBeforeThePaint.last == writtenBeforeTheNextFrame.last)
  }

  // MARK: A paint's run action text on the next frame

  /// The text the run action appends the width to, the width as text, and their merge.
  static let widthAppendedTextID = 510
  static let widthTextID = 511
  static let widthAppendedMergeID = 512

  /// A canvas in a layout that draws a text, runs an action appending the box's width to it, and
  /// draws it again: the first draw comes before the frame rewrites the text, the second shows
  /// what the action wrote.
  static let widthAppendedBeforeItsDrawDocument = Matrix.layoutDocument(
    prelude: { document in
      document.text(id: widthAppendedTextID, RunActionSpec.unwrittenText)
      document.textFromFloat(widthTextID, .variable(Matrix.widthID))
      document.textMerge(into: widthAppendedMergeID, widthAppendedTextID, widthTextID)
    },
    canvas: { canvas in
      canvas.drawText(widthAppendedTextID)
      canvas.runAction { $0.setText(into: widthAppendedTextID, fromTextAt: widthAppendedMergeID) }
      canvas.drawText(widthAppendedTextID)
    })

  /// The texts the canvas draws in a paint at `paintedWidth`, when one is given, and in the next
  /// frame of a session over the width-appending document.
  static func widthAppendedTexts(
    afterAPaintAt paintedWidth: Float?
  ) throws -> (painted: [String?], nextFrame: [String?]) {
    let frames = try SizeAnimationPaintSpec.HostFrames(
      session: NativeSwiftDocumentSession.open(data: widthAppendedBeforeItsDrawDocument))
    let texts: ([NativeSwiftDrawCommandSnapshot]) -> [String?] = {
      $0.filter { $0.kind == NativeSwiftDrawKind.text }.map(\.text)
    }
    let painted = try paintedWidth.map {
      try texts(frames.paint(of: Matrix.canvasContentID, boxWidth: $0))
    }
    let nextFrame = try frames.layOut(
      of: Matrix.canvasContentID, timeSeconds: RunActionSpec.frameSeconds)
    return (painted ?? [], texts(nextFrame))
  }

  /// A paint at the shown width leaves no run action text for a next frame that draws the text
  /// before rewriting it: that frame draws what a session that never painted at that width draws.
  // No golden: AndroidX paints once per frame, never again at a second width.
  @Test func aPaintAtTheShownWidthLeavesNoTextForANextFrameDrawingItBeforeItsRewrite() throws {
    let shownWidthText = "\(Int(SizeAnimationPaintSpec.shownWidth))"

    let paintedFirst = try Self.widthAppendedTexts(
      afterAPaintAt: SizeAnimationPaintSpec.shownWidth)

    let neverPainted = try Self.widthAppendedTexts(afterAPaintAt: nil)
    #expect(paintedFirst.painted.last??.hasSuffix(shownWidthText) == true, "\(paintedFirst)")
    #expect(paintedFirst.nextFrame == neverPainted.nextFrame, "\(paintedFirst)")
  }
}
