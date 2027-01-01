import Foundation
import RcNativePlayerTestDocuments

@testable import RcNativePlayerCore

/// A box as wide as a number animated towards a target, and a button whose tap sets the target.
struct InputAnimationDocument {
  private typealias Op = NativeSwiftWireOpcode

  enum Animation: CaseIterable {
    case tween, spring
  }

  /// What the document shows as a number beside the animation.
  enum Neighbour {
    case none
    /// The time of the document, an endless motion.
    case clock
    /// How often the document's `RUN_ACTION` ran.
    case stepCounter
    /// The seconds from the document's load, of `InputTimeReadoutDocument`.
    case secondsFromLoad
  }

  /// What a rect of the document adds to the other number for its width.
  enum LimitedRect {
    case animatedNumber
    /// A write of the target is refused at once, before the animation shows a step.
    case target
  }

  /// The float a host writes to set the target.
  static let targetName = "target"
  static let start: Float = 0
  static let target: Float = 100
  static let tweenSeconds: Float = 1
  private static let framesPerSecond: TimeInterval = 60
  /// The time between two frames of a display.
  static let frameSeconds = 1 / framesPerSecond
  static let side = 200
  static let animatedBoxID = 20
  /// A box that is always `target` wide: the animated box is measured against it.
  static let rulerBoxID = 21
  static let neighbourTextID = 22
  /// A float only a host writes, which no animation reads.
  static let otherName = "other"
  /// The largest coordinate of a player that shows a document with a limited rect.
  static let largestCoordinate: Float = 1000

  /// Critically damped: the damping is twice the square root of the stiffness.
  static let springStiffness: Float = 100
  private static let springDamping: Float = 20
  private static let springStopThreshold: Float = 0.01

  static let targetID = 58
  static let animatedID = 59
  private static let neighbourStringID = 60
  private static let otherID = 61
  private static let limitedEdgeID = 62
  private static let targetDeclaredLaterID = 63
  static let buttonID = 10
  private static let otherBoxID = 23
  private static let limitedCanvasID = 24
  private static let hapticType = 1
  private static let boxHeight: Float = 50
  /// A wire word with two counts holds the first in its high half.
  private static let highHalfShift = 16
  private static let digitsBeforePoint = 4
  private static let digitsAfterPoint = 3

  let encoded: Data

  /// - Parameter limitedRect: a rect as wide as this number plus the other one, so that what would
  ///   draw it past `largestCoordinate` is refused.
  /// - Parameter readsTargetLate: the animation follows a value that is worked out after it, so
  ///   each resolution shows it the target of the one before.
  /// - Parameter hasAppearingBox: a box that is gone while the target is 0 and visible while it is
  ///   1, with an animation of its own in between.
  init(
    _ animation: Animation, beside neighbour: Neighbour = .none, playsHaptics: Bool = false,
    limitedRect: LimitedRect? = nil, readsTargetLate: Bool = false, hasAppearingBox: Bool = false
  ) {
    let wire = NativeTestWire()
    wire.header(width: Self.side, height: Self.side)
    if hasAppearingBox { Self.writeAppearance(in: wire) }
    if readsTargetLate {
      Self.writeAnimation(animation, of: Self.targetDeclaredLaterID, in: wire)
      InputTimeReadoutDocument.writeSum(
        Self.targetDeclaredLaterID, of: NativeTestWire.reference(Self.targetID),
        and: Self.word(0), in: wire)
    } else {
      Self.writeAnimation(animation, in: wire)
    }
    wire.u8(Op.dataFloat).int(Self.otherID).float(0)
    wire.named(Self.otherID, NativeTestWire.NamedType.float, Self.otherName)
    if let limitedRect {
      let numberID =
        switch limitedRect {
        case .animatedNumber: Self.animatedID
        case .target: Self.targetID
        }
      InputTimeReadoutDocument.writeSum(
        Self.limitedEdgeID, of: NativeTestWire.reference(numberID),
        and: NativeTestWire.reference(Self.otherID), in: wire)
    }
    switch neighbour {
    case .none: break
    case .clock:
      Self.writeNeighbourString(of: NativeSwiftSystemVariables.animationTime, in: wire)
    case .stepCounter:
      InputTimeReadoutDocument.writeStepCounter(in: wire)
      Self.writeNeighbourString(of: InputTimeReadoutDocument.stepsID, in: wire)
    case .secondsFromLoad:
      InputTimeReadoutDocument.writeSecondsFromLoad(in: wire)
      Self.writeNeighbourString(of: InputTimeReadoutDocument.secondsFromLoadID, in: wire)
    }

    wire.beginRoot()
    Self.writeButton(in: wire)
    Self.writeBox(
      Self.animatedBoxID, width: NativeTestWire.reference(Self.animatedID), in: wire)
    Self.writeBox(Self.rulerBoxID, width: Self.word(Self.target), in: wire)
    if neighbour == .stepCounter { InputTimeReadoutDocument.writeRunAction(in: wire) }
    if neighbour != .none {
      wire.text(id: Self.neighbourTextID, reading: Self.neighbourStringID)
    }
    if hasAppearingBox { Self.writeAppearingBox(in: wire) }
    if playsHaptics { wire.u8(Op.hapticFeedback).int(Self.hapticType) }
    if limitedRect != nil {
      Self.writeLimitedRect(in: wire)
    } else {
      Self.writeBox(Self.otherBoxID, width: NativeTestWire.reference(Self.otherID), in: wire)
    }
    wire.end()
    encoded = wire.data
  }

  /// The value AndroidX shows `elapsed` seconds after a target change moves `origin` to `target`.
  ///
  /// Tween: `FloatAnimation.java:424`, with the linear curve. Spring: the exact solution of
  /// the motion that `SpringStopEngine.java:237` integrates.
  static func value(
    of animation: Animation, after elapsed: TimeInterval, from origin: Float = start,
    to target: Float = target
  ) -> Double {
    let progress: Double
    switch animation {
    case .tween: progress = min(elapsed / Double(tweenSeconds), 1)
    case .spring:
      let phase = Double(springStiffness).squareRoot() * elapsed
      progress = 1 - (1 + phase) * exp(-phase)
    }
    return Double(origin) + progress * Double(target - origin)
  }

  /// The target, which a host may write, and the number animated towards it.
  ///
  /// - Parameter followedID: the number that the animation follows.
  static func writeAnimation(
    _ animation: Animation, of followedID: Int = targetID, in wire: NativeTestWire
  ) {
    wire.u8(Op.dataFloat).int(targetID).float(start)
    wire.named(targetID, NativeTestWire.NamedType.float, targetName)
    writeAnimatedFloat(animation, of: followedID, in: wire)
  }

  private static func writeAnimatedFloat(
    _ animation: Animation, of followedID: Int, in wire: NativeTestWire
  ) {
    let valueWords = 1
    let animationWords: [Int]
    switch animation {
    case .tween:
      animationWords = [word(tweenSeconds), Int(NativeSwiftFloatEasingType.cubicLinear.rawValue)]
    case .spring:
      animationWords = [
        word(NativeSwiftFloatAnimationMetadata.springMarker), word(springStiffness),
        word(springDamping), word(springStopThreshold),
        NativeSwiftSpringBoundaryMode.none.rawValue,
      ]
    }
    wire.u8(Op.animatedFloat).int(animatedID)
      .int((animationWords.count << highHalfShift) | valueWords)
      .int(NativeTestWire.reference(followedID))
    for animationWord in animationWords { wire.int(animationWord) }
  }

  private static func word(_ number: Float) -> Int { Int(Int32(bitPattern: number.bitPattern)) }

  private static func writeNeighbourString(of numberID: Int, in wire: NativeTestWire) {
    let noFlags = 0
    wire.u8(Op.textFromFloat).int(neighbourStringID)
      .int(NativeTestWire.reference(numberID))
      .int((digitsBeforePoint << highHalfShift) | digitsAfterPoint)
      .int(noFlags)
  }

  private static func writeLimitedRect(in wire: NativeTestWire) {
    let containers = 2
    wire.u8(Op.layoutCanvas).int(limitedCanvasID).int(NativeTestWire.noAnimationID)
    wire.u8(Op.layoutCanvasContent).int(limitedCanvasID + NativeTestWire.contentIDOffset)
    wire.u8(Op.drawRect).float(0).float(0).int(NativeTestWire.reference(limitedEdgeID))
      .float(boxHeight)
    wire.end(containers)
  }

  private static func writeBox(_ id: Int, width: Int, in wire: NativeTestWire) {
    beginBox(id, width: width, in: wire)
    endBox(id, in: wire)
  }

  private static func writeButton(in wire: NativeTestWire) {
    let none = 0
    beginBox(buttonID, width: word(boxHeight), in: wire)
    // Content description, role, text, state description, mode, enabled, clickable.
    wire.u8(Op.accessibilitySemantics).int(none).u8(NativeSwiftAccessibilityRole.button)
      .int(none).int(none).u8(NativeSwiftAccessibilityMode.set).u8(1).u8(1)
    wire.u8(Op.modifierClick).u8(Op.valueFloatChangeAction).int(targetID).float(target)
    wire.end()
    endBox(buttonID, in: wire)
  }

  private static func beginBox(_ id: Int, width: Int, in wire: NativeTestWire) {
    wire.u8(Op.layoutBox).int(id).int(NativeTestWire.noAnimationID)
      .int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.top)
    wire.u8(Op.modifierWidth).int(NativeSwiftDimensionType.exact).int(width)
    wire.u8(Op.modifierHeight).int(NativeSwiftDimensionType.exact).float(boxHeight)
  }

  private static func endBox(_ id: Int, in wire: NativeTestWire) {
    wire.u8(Op.layoutContent).int(id + NativeTestWire.contentIDOffset)
    wire.end(2)
  }
}
