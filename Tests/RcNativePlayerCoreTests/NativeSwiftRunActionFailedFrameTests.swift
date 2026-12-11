import Foundation
import Testing

@testable @_spi(Conformance) @_spi(LayoutAnimation) import RcNativePlayerCore

/// What a host call reads after a frame that failed after its `RUN_ACTION` wrote: the values the
/// accepted frame left, none of the failed frame's writes.
@Suite struct NativeSwiftRunActionFailedFrameTests {
  typealias RunActionSpec = NativeSwiftRunActionSpecTests

  /// The text a failing run action overwrites, its start, and the text it copies there.
  static let overwrittenTextID = 480
  static let overwritingTextID = 481
  static let textBeforeTheRunAction = "a"
  static let textTheRunActionWrites = "x"
  /// A label's font size at a good value, the expression a run action writes to it to refuse the
  /// frame, and the label's text and component.
  static let runActionFontSizeID = 482
  static let zeroingFontSizeID = 485
  static let runActionLabelTextID = 486
  static let runActionLabelID = 487
  static let goodFontSize: Float = 12
  static let zeroFontSize: Float = 0

  /// A canvas whose run action copies `overwritingTextID` into `overwrittenTextID` and sets the
  /// label's font size to zero, then the label after the canvas; a particle system the host can
  /// step.
  static let runActionOverwritingATextThenZeroingAFontSizeDocument =
    SizeAnimationPaintSpec.document(
      values: { document in
        document.floatConstant(runActionFontSizeID, goodFontSize)
        document.floatExpression(zeroingFontSizeID, [.literal(zeroFontSize)])
        document.text(id: overwrittenTextID, textBeforeTheRunAction)
        document.text(id: overwritingTextID, textTheRunActionWrites)
        document.text(id: runActionLabelTextID, textBeforeTheRunAction)
        RunActionSpec.steppableParticles(document)
      },
      canvas: { canvas in
        canvas.runAction { actions in
          actions.setText(into: overwrittenTextID, fromTextAt: overwritingTextID)
          actions.setFloat(runActionFontSizeID, toExpression: zeroingFontSizeID)
        }
        canvas.drawText(overwrittenTextID)
      },
      besideTheCanvas: { root in
        root.textLayout(
          id: runActionLabelID, textID: runActionLabelTextID,
          color: ResolutionTestDocument.opaqueBlack,
          sizeWord: Writer.nanReference(runActionFontSizeID))
      })

  /// A particle snapshot after a failed frame runs no run action and reads the text unwritten.
  @Test func aParticleSnapshotAfterAFailedFrameReadsTheTextBeforeTheRunAction() throws {
    let session = try NativeSwiftDocumentSession.open(
      data: Self.runActionOverwritingATextThenZeroingAFontSizeDocument)
    #expect(throws: (any Error).self) {
      try RunActionSpec.frame(session, boxWidth: SizeAnimationPaintSpec.laidOutWidth)
    }

    let particles = try session.particleSnapshot(id: RunActionSpec.particleSystemID, timeSeconds: 0)

    #expect(particles != nil)
    let values = session.currentValues()
    #expect(values.floats[Self.runActionFontSizeID] == Self.goodFontSize)
    #expect(values.texts[Self.overwrittenTextID] == Self.textBeforeTheRunAction)
  }
}
