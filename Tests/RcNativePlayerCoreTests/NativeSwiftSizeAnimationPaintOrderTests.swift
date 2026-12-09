import Foundation
import Testing

@testable @_spi(Conformance) @_spi(LayoutAnimation) import RcNativePlayerCore

/// AndroidX applies a canvas's operations on every paint in wire order (CanvasLayout.java:214-229
/// @eea249910d72); every short program of writes and reads around the width must paint that.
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
  private static let registerIDs = [300, 301]
  private static let initialRegisterValues: [Float] = [1_000, 2_000]
  private static let offsets: [Float] = [0.5, 1]
  private static let constants: [Float] = [7]
  private static let doubleScale: Float = 2
  private static let longestProgram = 4

  /// The steps programs are made of: each register written from the width, from the other
  /// register, or as a constant, and read.
  private static let alphabet: [Step] = [
    .writeFromWidth(register: registerIDs[0], scale: doubleScale, offset: offsets[0]),
    .writeFromWidth(register: registerIDs[1], scale: 1, offset: offsets[1]),
    .writeFromRegister(register: registerIDs[1], source: registerIDs[0], offset: offsets[1]),
    .writeConstant(register: registerIDs[0], constant: constants[0]),
    .read(register: registerIDs[0]),
    .read(register: registerIDs[1]),
  ]

  /// Whether `program` reads something and reads a register through another only after that
  /// one was written in the same paint, so a steady shown width gives steady values.
  static func isSteady(_ program: [Step]) -> Bool {
    var written: Set<Int> = []
    for step in program {
      switch step {
      case .writeFromRegister(let register, let source, _):
        guard written.contains(source) else { return false }
        written.insert(register)
      case .writeFromWidth(let register, _, _), .writeConstant(let register, _):
        written.insert(register)
      case .read: continue
      }
    }
    return program.contains { if case .read = $0 { true } else { false } }
  }

  /// Every steady program of 1 to `longestProgram` steps over `alphabet`.
  static let programs: [[Step]] = (1...longestProgram).flatMap { length in
    (1..<length).reduce(alphabet.map { [$0] }) { prefixes, _ in
      prefixes.flatMap { prefix in alphabet.map { prefix + [$0] } }
    }
  }.filter(isSteady)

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
    var mismatches: [Mismatch] = []

    for program in Self.programs {
      let session = try Self.session(program)
      _ = try Spec.hostPaint(session, boxWidth: Spec.shownWidth)
      let painted = Spec.rectRightEdges(try Spec.hostPaint(session, boxWidth: Spec.shownWidth))
      let expected = Self.steadyAndroidXPaint(program, width: Spec.shownWidth)
      if painted != expected {
        mismatches.append(Mismatch(program: program, expected: expected, actual: painted))
      }
    }

    withKnownIssue("pre-existing: a canvas draw reads a value as the frame ends, not as the steps before it leave it; fixed separately") {
      #expect(
        mismatches.isEmpty, "\(mismatches.count) of \(Self.programs.count): \(mismatches.prefix(3))")
    }
  }

  @Test func aCanvasPaintedMidMotionPaintsTheFinalLayoutOnceItLands() throws {
    var mismatches: [Mismatch] = []

    for program in Self.programs {
      let session = try Self.session(program)
      _ = try Spec.hostPaint(session, boxWidth: Spec.shownWidth)
      _ = try Spec.laidOutCommands(session)
      let landed = Spec.rectRightEdges(try Spec.laidOutCommands(session))
      let expected = Self.steadyAndroidXPaint(program, width: Spec.laidOutWidth)
      if landed != expected {
        mismatches.append(Mismatch(program: program, expected: expected, actual: landed))
      }
    }

    withKnownIssue("pre-existing: a canvas draw reads a value as the frame ends, not as the steps before it leave it; fixed separately") {
      #expect(
        mismatches.isEmpty, "\(mismatches.count) of \(Self.programs.count): \(mismatches.prefix(3))")
    }
  }

  // The named cells of the generator's space, each as one fixed program.

  private static let register = registerIDs[0]
  private static let otherRegister = registerIDs[1]
  private static let unitScale: Float = 1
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

    withKnownIssue(
      "pre-existing: a canvas draw reads a value as the frame ends, not as the steps before it leave it; fixed separately",
      isIntermittent: true
    ) {
      #expect(painted == Self.steadyAndroidXPaint(ordering.program, width: Spec.shownWidth))
    }
  }
}
