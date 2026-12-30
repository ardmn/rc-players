import Foundation

@testable import RcNativePlayerCore

/// A number animated towards a target, a box whose tap runs an action on it, and one kind of work
/// that a document does once in every frame.
struct InputTimeDocument {
  enum Animation: CaseIterable, Sendable {
    case tween, spring
  }

  enum TapAction: Sendable {
    /// Sets the target to `target`.
    case writes
    /// Sets the target, then copies the animated number.
    case writesThenCopies
    /// Copies the animated number.
    case copies
  }

  enum FrameWork: CaseIterable, Sendable {
    case none
    /// A `RUN_ACTION` that adds 1 to a counter.
    case runAction
    /// A particle that adds 1 to its number.
    case particle
    case haptic
    /// A haptic in the first frame of an impulse that starts at `impulseStartSeconds`.
    case impulse
  }

  /// The numbers the document shows: each is the width of a rect with this left edge.
  enum Readout: Float {
    case animated = 1
    case copied, steps
  }

  /// The float a host writes to set the target.
  static let targetName = "target"
  static let start: Float = 0
  static let target: Float = 100
  /// What the copy holds until a tap writes it: a number the animation never shows.
  static let nothingCopied: Float = -1
  /// Between the third and the fourth frame of 60 in a second.
  static let impulseStartSeconds: Float = 0.055
  static let tapBoxID = ResolutionTestDocument.clickBoxID

  private static let tweenSeconds: Float = 1
  /// The expression is the target alone.
  private static let expressionWordCount = 1
  /// The count of the animation's words is the high half of the count field.
  private static let animationWordCountShift = 16
  /// Critically damped: the damping is twice the square root of the stiffness.
  private static let springStiffness: Float = 100
  private static let springDamping: Float = 20
  private static let springStopThreshold: Float = 0.01
  /// Longer than any test plays.
  private static let impulseSeconds: Float = 60
  private static let hapticType = 1

  private static let targetID = 58
  private static let animatedID = 59
  private static let copyID = 60
  private static let counterID = 61
  private static let incrementedCounterID = 62
  private static let particleNumberID = 63
  private static let particleSystemID = 9

  let animation: Animation
  var tapAction = TapAction.writes
  var frameWork = FrameWork.none

  func session() throws -> NativeSwiftDocumentSession {
    try ResolutionTestDocument.session { document in
      document.floatConstant(Self.targetID, Self.start)
      document.namedVariable(
        id: Self.targetID, type: NativeSwiftNamedVariableType.float, name: Self.targetName)
      document.floatConstant(Self.copyID, Self.nothingCopied)
      writeAnimatedNumber(in: document)
      writeDeclarationsOfFrameWork(in: document)
      document.root { root in
        writeFrameWork(in: root)
        root.clickableBox(componentID: Self.tapBoxID, writeTapAction)
        root.show(.animated, Self.animatedID)
        root.show(.copied, Self.copyID)
      }
    }
  }

  /// The number AndroidX shows `elapsed` seconds after its target moves from `origin` to `target`.
  ///
  /// Tween: `FloatExpression.java:130, :202` with a linear curve. Spring: the exact solution of the
  /// motion that `SpringStopEngine.java` integrates.
  func value(
    after elapsed: Double, from origin: Float = start, to target: Float = target
  ) -> Double {
    let progress: Double
    switch animation {
    case .tween: progress = min(elapsed / Double(Self.tweenSeconds), 1)
    case .spring:
      progress = NativeSwiftAnimationResolutionTests.exactPosition(
        at: elapsed, frequency: Double(Self.springStiffness).squareRoot(), dampingRatio: 1)
    }
    return Double(origin) + progress * Double(target - origin)
  }

  private func writeAnimatedNumber(in document: Writer) {
    let animationWords: [Int]
    switch animation {
    case .tween:
      animationWords = [
        Writer.literal(Self.tweenSeconds), Int(NativeSwiftFloatEasingType.cubicLinear.rawValue),
      ]
    case .spring:
      animationWords = [
        Writer.literal(NativeSwiftFloatAnimationMetadata.springMarker),
        Writer.literal(Self.springStiffness), Writer.literal(Self.springDamping),
        Writer.literal(Self.springStopThreshold), NativeSwiftSpringBoundaryMode.none.rawValue,
      ]
    }
    document.u8(NativeSwiftWireOpcode.animatedFloat).int(Self.animatedID)
      .int((animationWords.count << Self.animationWordCountShift) | Self.expressionWordCount)
      .int(Writer.nanReference(Self.targetID))
    for animationWord in animationWords { document.int(animationWord) }
  }

  private func writeTapAction(in actions: Writer) {
    switch tapAction {
    case .writes: actions.setFloat(Self.targetID, to: Self.target)
    case .writesThenCopies:
      actions.setFloat(Self.targetID, to: Self.target)
      actions.setFloat(Self.copyID, toExpression: Self.animatedID)
    case .copies: actions.setFloat(Self.copyID, toExpression: Self.animatedID)
    }
  }

  private func writeDeclarationsOfFrameWork(in document: Writer) {
    switch frameWork {
    case .none, .haptic, .impulse: break
    case .runAction:
      document.floatConstant(Self.counterID, 0)
      document.floatExpression(
        Self.incrementedCounterID, [.variable(Self.counterID), .literal(1), .add])
    case .particle:
      document.oneParticle(
        Self.particleSystemID, numberID: Self.particleNumberID,
        update: [.variable(Self.particleNumberID), .literal(1), .add])
      document.show(.steps, Self.particleNumberID)
    }
  }

  private func writeFrameWork(in root: Writer) {
    switch frameWork {
    case .none, .particle: break
    case .runAction:
      root.runAction { $0.setFloat(Self.counterID, toExpression: Self.incrementedCounterID) }
      root.show(.steps, Self.counterID)
    case .haptic: root.haptic(Self.hapticType)
    case .impulse:
      root.u8(NativeSwiftWireOpcode.impulseStart).float(Self.impulseSeconds)
        .float(Self.impulseStartSeconds)
      root.haptic(Self.hapticType)
      root.closeContainer()
    }
  }
}

extension NativeSwiftDocumentSnapshot {
  func shown(_ readout: InputTimeDocument.Readout) -> Float? {
    let (leftEdge, rightEdge) = (0, 2)
    return allDrawCommands.first {
      $0.kind == NativeSwiftDrawKind.rect && $0.values[leftEdge] == readout.rawValue
    }?.values[rightEdge]
  }
}

extension Writer {
  fileprivate func show(_ readout: InputTimeDocument.Readout, _ valueID: Int) {
    drawRect(left: .literal(readout.rawValue), top: .literal(0), right: .variable(valueID))
  }

  fileprivate func haptic(_ type: Int) {
    u8(NativeSwiftWireOpcode.hapticFeedback).int(type)
  }

  /// One particle that never restarts, with one number that starts at 0 and takes `update` in every
  /// frame.
  fileprivate func oneParticle(_ systemID: Int, numberID: Int, update: [FloatWord]) {
    let (particles, numbers) = (1, 1)
    let zero = [FloatWord.literal(0)]
    u8(NativeSwiftWireOpcode.particleDefine).int(systemID).int(particles).int(numbers)
      .int(numberID)
    expression(zero)
    u8(NativeSwiftWireOpcode.particleLoop).int(systemID)
    expression(zero)
    int(numbers)
    expression(update)
  }

  private func expression(_ words: [FloatWord]) {
    int(words.count)
    for expressionToken in words { int(expressionToken.wireWord) }
  }
}
