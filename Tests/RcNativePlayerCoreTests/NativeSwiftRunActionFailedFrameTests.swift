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

  // MARK: A run refused in the settle walk

  /// A counter the canvas draws before and after the run action that steps it, so the settle
  /// walk runs the action; the host's font size the action then writes to the label.
  static let settledCounterID = 488
  static let settledCounterPlusOneID = 489
  static let settledCounterStart: Float = 0
  static let hostFontSizeID = 490
  static let hostFontSizeCopyID = 491
  static let hostFontSizeName = "fontSize"

  /// `draw counter; RUN_ACTION { counter += 1; fontSize = host }; draw counter`, then a label
  /// at that font size after the canvas: a host font size of zero refuses the frame.
  static let settledRunRefusedByTheHostsFontSizeDocument = SizeAnimationPaintSpec.document(
    values: { document in
      document.floatConstant(settledCounterID, settledCounterStart)
      document.floatExpression(
        settledCounterPlusOneID, [.variable(settledCounterID), .literal(1), .add])
      document.floatConstant(hostFontSizeID, goodFontSize)
      document.namedVariable(
        id: hostFontSizeID, type: NativeSwiftNamedVariableType.float, name: hostFontSizeName)
      document.floatExpression(hostFontSizeCopyID, [.variable(hostFontSizeID)])
      document.floatConstant(runActionFontSizeID, goodFontSize)
      document.text(id: runActionLabelTextID, textBeforeTheRunAction)
    },
    canvas: { canvas in
      canvas.drawRect(widthFrom: settledCounterID)
      canvas.runAction { actions in
        actions.setFloat(settledCounterID, toExpression: settledCounterPlusOneID)
        actions.setFloat(runActionFontSizeID, toExpression: hostFontSizeCopyID)
      }
      canvas.drawRect(widthFrom: settledCounterID)
    },
    besideTheCanvas: { root in
      root.textLayout(
        id: runActionLabelID, textID: runActionLabelTextID,
        color: ResolutionTestDocument.opaqueBlack,
        sizeWord: Writer.nanReference(runActionFontSizeID))
    })

  /// The refused frame after the first, and the two accepted frames after it, a frame apart.
  static let refusedFrameSeconds = RunActionSpec.frameSeconds
  static let acceptedFramesAfterTheRefusalSeconds = [
    refusedFrameSeconds + RunActionSpec.frameSeconds,
    refusedFrameSeconds + 2 * RunActionSpec.frameSeconds,
  ]

  /// A frame refused after its settle walk's run stepped the counter keeps no step: the next
  /// accepted frames step it once each, from the value before the refused frame.
  // No AndroidX analogue: refusing a frame is Swift's own.
  @Test func aRunRefusedInTheSettleWalkLeavesTheNextFramesOneStepEach() throws {
    typealias Spec = SizeAnimationPaintSpec
    let frames = try Spec.HostFrames(
      session: NativeSwiftDocumentSession.open(
        data: Self.settledRunRefusedByTheHostsFontSizeDocument))
    let session = frames.session
    #expect(session.setFloat(Self.zeroFontSize, for: Self.hostFontSizeName))

    #expect(throws: (any Error).self) { try frames.layOut(timeSeconds: Self.refusedFrameSeconds) }
    let afterTheRefusal = session.currentValues().floats
    #expect(session.setFloat(Self.goodFontSize, for: Self.hostFontSizeName))
    let perAcceptedFrame = try Self.acceptedFramesAfterTheRefusalSeconds.map { seconds in
      let drawn = Spec.rectRightEdges(try frames.layOut(timeSeconds: seconds))
      return (drawn: drawn, counter: session.currentValues().floats[Self.settledCounterID])
    }

    let steppedOnce = Self.settledCounterStart + 1
    let steppedOncePerAcceptedFrame = [steppedOnce + 1, steppedOnce + 2]
    #expect(afterTheRefusal[Self.settledCounterID] == steppedOnce)
    #expect(afterTheRefusal[Self.runActionFontSizeID] == Self.goodFontSize)
    #expect(perAcceptedFrame.map(\.counter) == steppedOncePerAcceptedFrame)
    #expect(perAcceptedFrame.map(\.drawn) == steppedOncePerAcceptedFrame.map { [$0, $0] })
  }
}
