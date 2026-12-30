import Foundation
import RcNativePlayerTestDocuments

@testable import RcNativePlayerCore

/// The animated number of `InputAnimationDocument`, drawn with other numbers of the same frame, so
/// that a frame's snapshot tells them without a view.
struct InputTimeReadoutDocument {
  private typealias Op = NativeSwiftWireOpcode

  /// The numbers the document shows: each is the width of a rect with this left edge.
  enum Readout: Float, CaseIterable {
    case animated = 1
    /// How often the document's `RUN_ACTION` ran.
    case steps
    /// The time of the document.
    case clock
    /// A number only a host writes, to have the document resolved at a time.
    case probe
    /// Seconds from the document's load to `instantMillis`; 0 without a wall clock.
    case secondsFromLoad
  }

  /// The wall clock at the document's load, and the instant it counts to.
  static let loadMillis: Int64 = 1_700_000_000_000
  static let secondsToInstant: Double = 10
  static let millisPerSecond: Double = 1000
  private static let instantMillis = loadMillis + Int64(secondsToInstant * millisPerSecond)
  private static let instantID = 75
  private static let secondsFromLoadID = 76

  static let targetName = InputAnimationDocument.targetName
  static let probeName = "probe"

  static let stepsID = 70
  private static let nextStepID = 71
  private static let probeID = 72
  /// An expression's operators are references above this one.
  private static let firstOperatorID = 0x0031_0000
  private static let rectHeight: Float = 10
  private static let hapticType = 1
  /// The box that `bindsSize` adds, the number holding its width, and its side.
  static let sizedBoxID = 73
  private static let sizedBoxWidthID = 74
  static let sizedBoxSide: Float = 10

  let encoded: Data

  /// - Parameter bindsSize: a number follows the width of a box, so a frame is laid out again.
  init(
    _ animation: InputAnimationDocument.Animation, playsHaptics: Bool = false,
    bindsSize: Bool = false
  ) {
    let wire = NativeTestWire()
    wire.header(width: InputAnimationDocument.side, height: InputAnimationDocument.side)
    InputAnimationDocument.writeAnimation(animation, in: wire)
    wire.u8(Op.dataFloat).int(Self.probeID).float(0)
    wire.named(Self.probeID, NativeTestWire.NamedType.float, Self.probeName)
    Self.writeStepCounter(in: wire)
    Self.writeSecondsFromLoad(in: wire)
    if bindsSize {
      wire.u8(Op.componentValue).int(NativeTestWire.ComponentValueType.width)
        .int(Self.sizedBoxID).int(Self.sizedBoxWidthID)
    }

    wire.beginRoot()
    if bindsSize { wire.box(id: Self.sizedBoxID, size: Self.sizedBoxSide) }
    Self.writeRunAction(in: wire)
    if playsHaptics { wire.u8(Op.hapticFeedback).int(Self.hapticType) }
    for readout in Readout.allCases {
      wire.u8(Op.drawRect).float(readout.rawValue).float(0)
        .int(NativeTestWire.reference(Self.valueID(of: readout))).float(Self.rectHeight)
    }
    wire.end()
    encoded = wire.data
  }

  private static func writeSecondsFromLoad(in wire: NativeTestWire) {
    let highHalf = 32
    let noArguments = 0
    wire.u8(Op.dataLong).int(instantID).int(Int(instantMillis >> highHalf))
      .int(Int(Int32(truncatingIfNeeded: instantMillis)))
    wire.u8(Op.dataFloat).int(secondsFromLoadID).float(0)
    wire.u8(Op.attributeTime).int(secondsFromLoadID).int(instantID)
      .u16(NativeSwiftTimeAttributeType.fromLoadSeconds).u16(noArguments)
  }

  /// The steps so far, and one more than them.
  static func writeStepCounter(in wire: NativeTestWire) {
    wire.u8(Op.dataFloat).int(stepsID).float(0)
    writeSum(
      nextStepID, of: NativeTestWire.reference(stepsID),
      and: NativeTestDocuments.FloatWord.literal(1).bits, in: wire)
  }

  /// The action of every frame, which counts a step.
  static func writeRunAction(in wire: NativeTestWire) {
    wire.u8(Op.runAction).u8(Op.valueFloatExpressionChangeAction).int(stepsID).int(nextStepID)
    wire.end()
  }

  /// A number `id` that is the sum of two wire words.
  static func writeSum(_ id: Int, of first: Int, and second: Int, in wire: NativeTestWire) {
    let expressionWords = [
      first, second, NativeTestWire.reference(firstOperatorID + NativeSwiftFloatOperator.add),
    ]
    wire.u8(Op.animatedFloat).int(id).int(expressionWords.count)
    for expressionWord in expressionWords { wire.int(expressionWord) }
  }

  private static func valueID(of readout: Readout) -> Int {
    switch readout {
    case .animated: InputAnimationDocument.animatedID
    case .steps: stepsID
    case .clock: NativeSwiftSystemVariables.animationTime
    case .probe: probeID
    case .secondsFromLoad: secondsFromLoadID
    }
  }
}

extension NativeSwiftDocumentSnapshot {
  func shown(_ readout: InputTimeReadoutDocument.Readout) -> Double? {
    let (leftEdge, rightEdge) = (0, 2)
    func commands(of node: NativeSwiftNodeSnapshot) -> [NativeSwiftDrawCommandSnapshot] {
      node.commands + node.children.flatMap(commands)
    }
    return commands(of: root).first {
      $0.kind == NativeSwiftDrawKind.rect && $0.values[leftEdge] == readout.rawValue
    }.map { Double($0.values[rightEdge]) }
  }
}
