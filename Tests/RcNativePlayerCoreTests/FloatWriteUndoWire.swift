import Foundation

@testable import RcNativePlayerCore

/// The operations of `FloatWriteUndoDocument` that no other suite shares.
extension Writer {
  private typealias Op = NativeSwiftWireOpcode

  /// Seconds from the load to an instant shortly after it.
  func writeSecondsFromLoad(_ outputID: Int, instantID: Int) {
    let instantMillis: Int64 = 1_700_000_010_000
    let argumentCount = 0
    u8(Op.dataLong).int(instantID).int64(instantMillis)
    u8(Op.attributeTime).int(outputID).int(instantID)
      .u16(NativeSwiftTimeAttributeType.fromLoadSeconds).u16(argumentCount)
  }

  /// A linear tween of a second to `[targetID]`.
  func tween(_ outputID: Int, to targetID: Int) {
    let seconds: Float = 1
    animated(
      outputID, to: targetID,
      by: [Writer.literal(seconds), Int(NativeSwiftFloatEasingType.cubicLinear.rawValue)])
  }

  /// A critically damped spring to `[targetID]`.
  func spring(_ outputID: Int, to targetID: Int) {
    let (stiffness, damping, stopThreshold): (Float, Float, Float) = (100, 20, 0.01)
    animated(
      outputID, to: targetID,
      by: [
        Writer.literal(NativeSwiftFloatAnimationMetadata.springMarker), Writer.literal(stiffness),
        Writer.literal(damping), Writer.literal(stopThreshold),
        NativeSwiftSpringBoundaryMode.none.rawValue,
      ])
  }

  /// The count of the animation's words is the high half of the count field.
  private func animated(_ outputID: Int, to targetID: Int, by animationWords: [Int]) {
    let (expressionWordCount, halfWordBits) = (1, 16)
    u8(Op.animatedFloat).int(outputID)
      .int(animationWords.count << halfWordBits | expressionWordCount)
      .int(Writer.nanReference(targetID))
    for animationWord in animationWords { int(animationWord) }
  }

  /// A function that draws a rect as wide as its progress, then the component.
  func progressFunction(_ functionID: Int, progressID: Int) {
    floatFunction(functionID, argumentID: progressID) { body in
      body.drawRect(widthFrom: progressID)
      body.u8(Op.drawContent)
    }
  }

  func visibilityAnimation(
    _ animation: FloatWriteUndoDocument.VisibilityAnimation, functionID: Int
  ) {
    let (specID, millis, linear) = (
      1, Float(300), Int(NativeSwiftFloatEasingType.cubicLinear.rawValue)
    )
    func spec(enter: Int, exit: Int) {
      u8(Op.animationSpec).int(specID).float(millis).int(linear).float(millis).int(linear)
        .int(enter).int(exit)
    }
    switch animation {
    case .none: break
    case .fade:
      spec(enter: NativeSwiftLayoutAnimation.fadeIn, exit: NativeSwiftLayoutAnimation.fadeOut)
    case .custom:
      spec(enter: NativeSwiftLayoutAnimation.custom, exit: NativeSwiftLayoutAnimation.custom)
      int(functionID).int(functionID)
    }
  }

  /// A state layout of three empty boxes that shows the one `[indexID]` names.
  func threeStates(index indexID: Int) {
    let layoutID = 20
    container(
      { states in
        for stateBoxID in layoutID + 1...layoutID + 3 { states.box(componentID: stateBoxID) }
      },
      opening: {
        $0.u8(Op.layoutState).int(layoutID).int(ResolutionTestDocument.noLayoutAnimation)
          .int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.top).int(indexID)
      })
  }

  /// `PaintBundle.COLOR_ID`: the colour at an id.
  func paintColor(_ colorID: Int) {
    let colorIDTag = 19
    paintValues([colorIDTag, colorID])
  }

  /// A row that scrolls and settles on the nearest of `pageCount` pages
  /// (`TouchExpression.java`, `STOP_NOTCHES_EVEN`).
  func pagedRow(
    _ componentID: Int, positionID: Int, maximumID: Int, contentID: Int, pageCount: Float
  ) {
    let (spacing, contentComponentID) = (Float(0), 30)
    container(
      { row in
        row.container(
          { scroll in
            scroll.pagedDrag(positionID: positionID, maximumID: maximumID, pageCount: pageCount)
          },
          opening: {
            $0.u8(Op.modifierScroll).int(NativeSwiftScrollDirection.horizontal.rawValue)
              .int(Writer.nanReference(positionID)).int(Writer.nanReference(maximumID))
              .int(Writer.nanReference(contentID))
          })
        row.content(componentID: contentComponentID) { _ in }
      },
      opening: {
        $0.u8(Op.layoutRow).int(componentID).int(ResolutionTestDocument.noLayoutAnimation)
          .int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.top).float(spacing)
      })
  }

  private func pagedDrag(positionID: Int, maximumID: Int, pageCount: Float) {
    let (start, minimum, velocity, touchEffects) = (Float(0), Float(0), Float(0), 0)
    let dragWords: [FloatWord] = [
      .variable(NativeSwiftSystemVariables.touchX), .literal(-1), .multiply,
    ]
    let (stopWordCount, easingWordCount, halfWordBits) = (1, 0, 16)
    u8(Op.touchExpression).int(positionID).float(start).float(minimum)
      .int(Writer.nanReference(maximumID)).float(velocity).int(touchEffects).int(dragWords.count)
    for dragWord in dragWords { int(dragWord.wireWord) }
    int(NativeSwiftTouchStopMode.notchesEven << halfWordBits | stopWordCount).float(pageCount)
    int(easingWordCount)
  }

  /// A marquee without an end or a delay.
  func marquee() {
    let (iterations, immediate) = (Int(Int32.max), 0)
    let (repeatDelay, initialDelay, spacing, velocity): (Float, Float, Float, Float) = (
      0, 0, 10, 60
    )
    u8(Op.modifierMarquee).int(iterations).int(immediate).float(repeatDelay).float(initialDelay)
      .float(spacing).float(velocity)
  }
}
