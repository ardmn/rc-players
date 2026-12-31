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
    spring(outputID, to: targetID, stiffness: 100, damping: 20, boundary: .none)
  }

  func spring(
    _ outputID: Int, to targetID: Int, stiffness: Float, damping: Float,
    boundary: NativeSwiftSpringBoundaryMode
  ) {
    let stopThreshold: Float = 0.01
    animated(
      outputID, to: targetID,
      by: [
        Writer.literal(NativeSwiftFloatAnimationMetadata.springMarker), Writer.literal(stiffness),
        Writer.literal(damping), Writer.literal(stopThreshold),
        boundary.rawValue,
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
    let (specID, linear) = (1, Int(NativeSwiftFloatEasingType.cubicLinear.rawValue))
    let millis: Float
    switch animation {
    case .instantFade, .instantCustom: millis = 0
    case .none, .fade, .custom: millis = 300
    }
    func spec(enter: Int, exit: Int) {
      u8(Op.animationSpec).int(specID).float(millis).int(linear).float(millis).int(linear)
        .int(enter).int(exit)
    }
    switch animation {
    case .none: break
    case .fade, .instantFade:
      spec(enter: NativeSwiftLayoutAnimation.fadeIn, exit: NativeSwiftLayoutAnimation.fadeOut)
    case .custom, .instantCustom:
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
    paintValues([Int(NativeSwiftPaintCommand.colorID), colorID])
  }

  /// A row that scrolls and settles on the nearest of `pageCount` pages
  /// (`TouchExpression.java`, `STOP_NOTCHES_EVEN`).
  func pagedRow(
    _ componentID: Int, positionID: Int, maximumID: Int, contentID: Int, extentID: Int? = nil,
    pageCount: Float
  ) {
    let (spacing, contentComponentID) = (Float(0), 30)
    container(
      { row in
        row.container(
          { scroll in
            scroll.pagedDrag(
              positionID: positionID, maximumID: extentID ?? maximumID, pageCount: pageCount)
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

  /// A data map of one text, `key` to `[textID]`.
  func textMap(into mapID: Int, key: String, textID: Int) {
    let keyBytes = Array(key.utf8)
    let entryCount = 1
    u8(Op.idMap).int(mapID).int(entryCount).int(keyBytes.count).raw(Data(keyBytes))
      .u8(NativeSwiftDataMapType.string).int(textID)
  }

  /// Seconds from the load, seconds from now and the second of an instant, at ids that follow each
  /// other, the first of them added to the wall clock's own seconds.
  func writeWallClockAttributes(firstOutputID: Int, instantID: Int) {
    let firstAttributeID = 80
    let instantMillis: Int64 = 1_700_000_010_000
    let argumentCount = 0
    let types = [
      NativeSwiftTimeAttributeType.fromLoadSeconds, NativeSwiftTimeAttributeType.fromNowSeconds,
      NativeSwiftTimeAttributeType.second,
    ]
    u8(Op.dataLong).int(instantID).int64(instantMillis)
    for (index, type) in types.enumerated() {
      u8(Op.attributeTime).int(firstAttributeID + index).int(instantID).u16(type)
        .u16(argumentCount)
    }
    floatExpression(
      firstOutputID,
      [
        .variable(firstAttributeID), .variable(firstAttributeID + 1), .add,
        .variable(NativeSwiftSystemVariables.timeInSeconds), .add,
      ])
  }

  /// One particle that never restarts, whose number adds up the seconds of the wall clock.
  func clockParticle(_ systemID: Int, numberID: Int) {
    let (particleCount, numberCount) = (1, 1)
    let seconds = FloatWord.variable(NativeSwiftSystemVariables.timeInSeconds)
    func words(_ expression: [FloatWord]) {
      int(expression.count)
      for expressionToken in expression { int(expressionToken.wireWord) }
    }
    u8(Op.particleDefine).int(systemID).int(particleCount).int(numberCount).int(numberID)
    words([seconds])
    u8(Op.particleLoop).int(systemID)
    words([.literal(0)])
    int(numberCount)
    words([.variable(numberID), seconds, .add])
  }
}
