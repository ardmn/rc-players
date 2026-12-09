import Foundation
import Testing

@testable @_spi(Conformance) @_spi(LayoutAnimation) import RcNativePlayerCore

/// AndroidX applies every operation of a canvas on every paint, in wire order
/// (CanvasLayout.java:214-229, CanvasOperations.java:111-120@eea249910d72), over registers that
/// keep their values between paints (RemoteComposeState.java:294-306). Random short programs of
/// writes and reads around the box's width must paint what that rule gives at the shown width.
@Suite struct NativeSwiftSizeAnimationPaintOrderTests {
  typealias Spec = SizeAnimationPaintSpec

  /// One canvas operation of a generated program.
  enum Step: Equatable, CustomStringConvertible {
    /// register = width * scale + offset
    case writeFromWidth(register: Int, scale: Float, offset: Float)
    /// register = source + offset, where `source` was written earlier in the same paint.
    case writeFromRegister(register: Int, source: Int, offset: Float)
    /// register = constant: a writer independent of the size.
    case writeConstant(register: Int, constant: Float)
    /// A rect whose right edge reads `register`.
    case read(register: Int)

    var description: String {
      switch self {
      case .writeFromWidth(let register, let scale, let offset):
        "r\(register)=w*\(scale)+\(offset)"
      case .writeFromRegister(let register, let source, let offset):
        "r\(register)=r\(source)+\(offset)"
      case .writeConstant(let register, let constant): "r\(register)=\(constant)"
      case .read(let register): "draw r\(register)"
      }
    }
  }

  /// The registers a program uses, and each one's value before any canvas writes it.
  private static let registerIDs = [300, 301, 302]
  private static let initialRegisterValues: [Float] = [1_000, 2_000, 3_000]
  private static let scales: [Float] = [1, 2]
  private static let offsets: [Float] = [0.5, 1, 3]
  private static let constants: [Float] = [7, 11]
  private static let programLengths = 3...8
  private static let programCount = 200
  private static let seed: UInt64 = 0x5EED_0F51_2E00

  /// One of `choices`, which is never empty.
  private static func pick<Choice>(_ choices: [Choice], _ generator: inout SeededGenerator) -> Choice
  {
    choices[Int.random(in: choices.indices, using: &generator)]
  }

  /// A program whose register sources are written earlier in the same paint, so a steady shown
  /// width gives steady values.
  static func program(using generator: inout SeededGenerator) -> [Step] {
    var writtenThisPaint: [Int] = []
    return (0..<Int.random(in: programLengths, using: &generator)).map { _ in
      let register = pick(registerIDs, &generator)
      let step: Step
      switch Int.random(in: 0..<4, using: &generator) {
      case 0:
        step = .writeFromWidth(
          register: register, scale: pick(scales, &generator),
          offset: pick(offsets, &generator))
      case 1 where !writtenThisPaint.isEmpty:
        step = .writeFromRegister(
          register: register, source: pick(writtenThisPaint, &generator),
          offset: pick(offsets, &generator))
      case 2:
        step = .writeConstant(
          register: register, constant: pick(constants, &generator))
      default:
        step = .read(register: register)
      }
      if case .read = step {} else { writtenThisPaint.append(register) }
      return step
    }
  }

  /// The reference: AndroidX's paint of `program` over `registers`, applying each step in wire
  /// order at `width`; returns what each read drew.
  static func androidXPaint(
    _ program: [Step], width: Float, registers: inout [Int: Float]
  ) -> [Float] {
    var drawn: [Float] = []
    for step in program {
      switch step {
      case .writeFromWidth(let register, let scale, let offset):
        registers[register] = width * scale + offset
      case .writeFromRegister(let register, let source, let offset):
        registers[register] = registers[source, default: 0] + offset
      case .writeConstant(let register, let constant): registers[register] = constant
      case .read(let register): drawn.append(registers[register, default: 0])
      }
    }
    return drawn
  }

  /// What AndroidX draws on a frame that shows `width` again: one paint at it, then the frame's.
  static func steadyAndroidXPaint(_ program: [Step], width: Float) -> [Float] {
    var registers = Dictionary(uniqueKeysWithValues: zip(registerIDs, initialRegisterValues))
    _ = androidXPaint(program, width: width, registers: &registers)
    return androidXPaint(program, width: width, registers: &registers)
  }

  private static func write(_ step: Step, into canvas: Writer) {
    switch step {
    case .writeFromWidth(let register, let scale, let offset):
      canvas.floatExpression(
        register,
        [.variable(Spec.widthID), .literal(scale), .multiply, .literal(offset), .add])
    case .writeFromRegister(let register, let source, let offset):
      canvas.floatExpression(register, [.variable(source), .literal(offset), .add])
    case .writeConstant(let register, let constant):
      canvas.floatExpression(register, [.literal(constant)])
    case .read(let register): canvas.drawRect(widthFrom: register)
    }
  }

  private static func session(_ program: [Step]) throws -> NativeSwiftDocumentSession {
    try Spec.laidOutSession(
      values: { document in
        for (registerID, initial) in zip(registerIDs, initialRegisterValues) {
          document.floatConstant(registerID, initial)
        }
      },
      canvas: { canvas in
        for step in program { write(step, into: canvas) }
      })
  }

  /// A mismatch: the program, the reference's draws and the player's.
  struct Mismatch: CustomStringConvertible {
    let program: [Step]
    let expected: [Float]
    let actual: [Float]

    var description: String { "\(program): expected \(expected), drew \(actual)" }
  }

  @Test func aCanvasPaintsItsStepsInWireOrderAtTheShownWidth() throws {
    var generator = SeededGenerator(seed: Self.seed)
    var mismatches: [Mismatch] = []

    for _ in 0..<Self.programCount {
      let program = Self.program(using: &generator)
      let session = try Self.session(program)
      _ = try Spec.hostPaint(session, boxWidth: Spec.shownWidth)
      let painted = Spec.rectRightEdges(try Spec.hostPaint(session, boxWidth: Spec.shownWidth))
      let expected = Self.steadyAndroidXPaint(program, width: Spec.shownWidth)
      if painted != expected {
        mismatches.append(Mismatch(program: program, expected: expected, actual: painted))
      }
    }

    #expect(mismatches.isEmpty, "\(mismatches.count) of \(Self.programCount): \(mismatches.prefix(3))")
  }

  @Test func aCanvasPaintedMidMotionPaintsTheFinalLayoutOnceItLands() throws {
    var generator = SeededGenerator(seed: Self.seed)
    var mismatches: [Mismatch] = []

    for _ in 0..<Self.programCount {
      let program = Self.program(using: &generator)
      let session = try Self.session(program)
      _ = try Spec.hostPaint(session, boxWidth: Spec.shownWidth)
      _ = try Spec.laidOutCommands(session)
      let landed = Spec.rectRightEdges(try Spec.laidOutCommands(session))
      let expected = Self.steadyAndroidXPaint(program, width: Spec.laidOutWidth)
      if landed != expected {
        mismatches.append(Mismatch(program: program, expected: expected, actual: landed))
      }
    }

    #expect(mismatches.isEmpty, "\(mismatches.count) of \(Self.programCount): \(mismatches.prefix(3))")
  }

  // The named cells of the generator's space, each as one fixed program.

  private static let register = registerIDs[0]
  private static let otherRegister = registerIDs[1]
  private static let unitScale: Float = 1
  private static let doubleScale: Float = 2
  private static let noOffset: Float = 0
  private static let independentConstant = constants[0]

  /// One ordering of writes and reads around the width.
  struct OrderingCase: CustomTestStringConvertible, Sendable {
    let name: String
    let program: [Step]

    var testDescription: String { name }
  }

  static let orderingCases: [OrderingCase] = [
    OrderingCase(
      name: "a read after the write",
      program: [
        .writeFromWidth(register: register, scale: doubleScale, offset: noOffset),
        .read(register: register),
      ]),
    OrderingCase(
      name: "a read before the write",
      program: [
        .read(register: register),
        .writeFromWidth(register: register, scale: doubleScale, offset: noOffset),
      ]),
    OrderingCase(
      name: "two writers, a read after each",
      program: [
        .writeFromWidth(register: register, scale: doubleScale, offset: noOffset),
        .read(register: register),
        .writeConstant(register: register, constant: independentConstant),
        .read(register: register),
      ]),
    OrderingCase(
      name: "a writer independent of the size between two reads",
      program: [
        .writeFromWidth(register: register, scale: unitScale, offset: noOffset),
        .read(register: register),
        .writeConstant(register: otherRegister, constant: independentConstant),
        .read(register: register),
      ]),
    OrderingCase(
      name: "a chain through a second register",
      program: [
        .writeFromWidth(register: register, scale: unitScale, offset: noOffset),
        .writeFromRegister(register: otherRegister, source: register, offset: offsets[0]),
        .read(register: otherRegister),
      ]),
  ]

  @Test(arguments: orderingCases)
  func anOrderingPaintsAsAndroidXAtTheShownWidth(_ ordering: OrderingCase) throws {
    let session = try Self.session(ordering.program)
    _ = try Spec.hostPaint(session, boxWidth: Spec.shownWidth)

    let painted = Spec.rectRightEdges(try Spec.hostPaint(session, boxWidth: Spec.shownWidth))

    #expect(painted == Self.steadyAndroidXPaint(ordering.program, width: Spec.shownWidth))
  }
}
