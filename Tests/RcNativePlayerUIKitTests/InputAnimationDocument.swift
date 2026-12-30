import Foundation
import RcNativePlayerTestDocuments

@testable import RcNativePlayerCore

/// A box as wide as a number animated towards a target, and a button whose tap sets the target.
struct InputAnimationDocument {
  private typealias Op = NativeSwiftWireOpcode

  enum Animation: CaseIterable {
    case tween, spring
  }

  /// The endless motion beside the animation.
  enum Neighbour {
    case none, clock
  }

  /// The float a host writes to set the target.
  static let targetName = "target"
  static let start: Float = 0
  static let target: Float = 100
  static let tweenSeconds: Float = 1
  static let side = 200
  static let animatedBoxID = 20
  /// A box that is always `target` wide: the animated box is measured against it.
  static let rulerBoxID = 21
  static let clockTextID = 22
  /// The float a host writes when it hears a haptic; it is the width of a box.
  static let answerName = "answer"

  /// Critically damped: the damping is twice the square root of the stiffness.
  static let springStiffness: Float = 100
  private static let springDamping: Float = 20
  private static let springStopThreshold: Float = 0.01

  private static let targetID = 58
  static let animatedID = 59
  private static let clockStringID = 60
  private static let answerID = 61
  private static let buttonID = 10
  private static let answerBoxID = 23
  private static let hapticType = 1
  private static let boxHeight: Float = 50
  /// A wire word with two counts holds the first in its high half.
  private static let highHalfShift = 16
  private static let clockDigitsBeforePoint = 4
  private static let clockDigitsAfterPoint = 3

  let encoded: Data

  init(_ animation: Animation, beside neighbour: Neighbour = .none, playsHaptics: Bool = false) {
    let wire = NativeTestWire()
    wire.header(width: Self.side, height: Self.side)
    Self.writeAnimation(animation, in: wire)
    if playsHaptics {
      wire.u8(Op.dataFloat).int(Self.answerID).float(0)
      wire.named(Self.answerID, NativeTestWire.NamedType.float, Self.answerName)
    }
    if neighbour == .clock {
      Self.writeClockString(in: wire)
    }

    wire.beginRoot()
    Self.writeButton(in: wire)
    Self.writeBox(
      Self.animatedBoxID, width: NativeTestWire.reference(Self.animatedID), in: wire)
    Self.writeBox(Self.rulerBoxID, width: Self.word(Self.target), in: wire)
    if neighbour == .clock { wire.text(id: Self.clockTextID, reading: Self.clockStringID) }
    if playsHaptics {
      wire.u8(Op.hapticFeedback).int(Self.hapticType)
      Self.writeBox(Self.answerBoxID, width: NativeTestWire.reference(Self.answerID), in: wire)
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
  static func writeAnimation(_ animation: Animation, in wire: NativeTestWire) {
    wire.u8(Op.dataFloat).int(targetID).float(start)
    wire.named(targetID, NativeTestWire.NamedType.float, targetName)
    writeAnimatedFloat(animation, in: wire)
  }

  private static func writeAnimatedFloat(_ animation: Animation, in wire: NativeTestWire) {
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
      .int(NativeTestWire.reference(targetID))
    for animationWord in animationWords { wire.int(animationWord) }
  }

  private static func word(_ number: Float) -> Int { Int(Int32(bitPattern: number.bitPattern)) }

  private static func writeClockString(in wire: NativeTestWire) {
    let noFlags = 0
    wire.u8(Op.textFromFloat).int(clockStringID)
      .int(NativeTestWire.reference(NativeSwiftSystemVariables.animationTime))
      .int((clockDigitsBeforePoint << highHalfShift) | clockDigitsAfterPoint)
      .int(noFlags)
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
