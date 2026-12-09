import Foundation
import Testing

@testable @_spi(Conformance) @_spi(LayoutAnimation) import RcNativePlayerCore

/// AndroidX applies a canvas's operations on every paint in wire order, each dirty one re-reading
/// its variables first (CanvasLayout.java:214-229, CanvasOperations.java:111-120 @eea249910d72);
/// every short program of writes and draws must paint that, for every kind of value.
@Suite struct NativeSwiftSizeAnimationPaintOrderTests {
  typealias Spec = SizeAnimationPaintSpec

  /// The text a `writeText` step merges into the text register.
  enum MergeOrder: Equatable {
    case letterThenDigit, digitThenLetter
  }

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
    /// The colour register = `palette[paletteIndex]`, by a `ColorExpression`.
    case writeColor(paletteIndex: Int)
    /// `PaintData` whose colour reads the colour register.
    case paintWithColorRegister
    /// The text register = the two source texts merged in `order`, by a `TextMerge`.
    case writeText(MergeOrder)
    /// A `DrawTextRun` of the text register.
    case drawTextRegister
    /// The path selector = `pathIDs[pathIndex]`, by an `IntegerExpression`.
    case selectPath(pathIndex: Int)
    /// A `DrawPath` of the path whose id the path selector holds.
    case drawSelectedPath
    /// `MatrixVectorMath` writing both float registers at once.
    case writeBothRegistersFromMatrix

    var description: String {
      switch self {
      case .writeFromWidth(let register, let scale, let offset):
        "r\(register)=w*\(scale)+\(offset)"
      case .writeFromRegister(let register, let source, let offset):
        "r\(register)=r\(source)+\(offset)"
      case .writeConstant(let register, let constant): "r\(register)=\(constant)"
      case .read(let register): "draw r\(register)"
      case .writeColor(let paletteIndex): "c=palette\(paletteIndex)"
      case .paintWithColorRegister: "paint c"
      case .writeText(let order): "t=\(order)"
      case .drawTextRegister: "draw t"
      case .selectPath(let pathIndex): "i=path\(pathIndex)"
      case .drawSelectedPath: "draw path[i]"
      case .writeBothRegistersFromMatrix: "(r0,r1)=matrix*v"
      }
    }

    /// Whether the step draws something the comparison observes.
    var draws: Bool {
      switch self {
      case .read, .drawTextRegister, .drawSelectedPath: true
      default: false
      }
    }
  }

  /// One observed draw: a rect's right edge and, once a program paints, its colour; a text; or
  /// the farthest coordinate a path reaches.
  enum Drawn: Equatable, CustomStringConvertible {
    case rect(rightEdge: Float, color: UInt32?)
    case text(String)
    case path(farthestCoordinate: Float)

    var description: String {
      switch self {
      case .rect(let rightEdge, nil): "rect \(rightEdge)"
      case .rect(let rightEdge, let color?): "rect \(rightEdge) #\(String(color, radix: 16))"
      case .text(let text): "text \(text)"
      case .path(let farthestCoordinate): "path to \(farthestCoordinate)"
      }
    }
  }

  /// The float registers a program uses, and each one's value before any canvas writes it.
  private static let registerIDs = [300, 301]
  private static let initialRegisterValues: [Float] = [1_000, 2_000]
  private static let offsets: [Float] = [0.5, 1]
  private static let constants: [Float] = [7]
  private static let doubleScale: Float = 2
  private static let longestProgram = 4

  /// The colour register, its value before any canvas writes it, and the colours written to it.
  private static let colorRegisterID = 310
  private static let initialColor: UInt32 = 0xff11_2233
  private static let paletteIDs = [311, 312]
  private static let palette: [UInt32] = [0xff33_6699, 0xff99_6633]
  /// The fraction at which `ColorExpression` loads its first colour unchanged
  /// (ColorExpression.java:296-300@eea249910d72).
  private static let firstColorFraction: Float = 0

  /// The text register, its text before any canvas writes it, and the two texts merged into it.
  private static let textRegisterID = 320
  private static let initialText = "-"
  private static let letterTextID = 321
  private static let letterText = "A"
  private static let digitTextID = 322
  private static let digitText = "1"

  /// The integer naming the path `DrawPath` dereferences, and the paths it can name: each a line
  /// from the origin to (`pathEnds[i]`, `pathEnds[i]`).
  private static let pathSelectorID = 330
  private static let pathIDs = [331, 332]
  private static let pathEnds: [Float] = [10, 20]
  private static let initialPathIndex = 0

  /// The translate matrix `writeBothRegistersFromMatrix` multiplies `matrixInput` by: AndroidX's
  /// multiply adds the translation (RcPlayerStateTest.evaluatesAndroidXMatrixVectorMath).
  private static let matrixID = 340
  private static let matrixTranslation: [Float] = [2, 3]
  private static let matrixInput: [Float] = [4, 5]

  /// The steps float programs are made of: each register written from the width, from the other
  /// register, or as a constant, and read.
  private static let floatAlphabet: [Step] = [
    .writeFromWidth(register: registerIDs[0], scale: doubleScale, offset: offsets[0]),
    .writeFromWidth(register: registerIDs[1], scale: 1, offset: offsets[1]),
    .writeFromRegister(register: registerIDs[1], source: registerIDs[0], offset: offsets[1]),
    .writeConstant(register: registerIDs[0], constant: constants[0]),
    .read(register: registerIDs[0]),
    .read(register: registerIDs[1]),
  ]

  /// The steps mixed programs are made of: a float, a colour and a text each written two ways
  /// and drawn.
  private static let mixedAlphabet: [Step] = [
    .writeFromWidth(register: registerIDs[0], scale: doubleScale, offset: offsets[0]),
    .writeConstant(register: registerIDs[0], constant: constants[0]),
    .read(register: registerIDs[0]),
    .writeColor(paletteIndex: 0),
    .writeColor(paletteIndex: 1),
    .paintWithColorRegister,
    .writeText(.letterThenDigit),
    .writeText(.digitThenLetter),
    .drawTextRegister,
  ]

  /// Whether `program` draws something, reads a register through another only after that one
  /// was written in the same paint, and, if it paints, paints before every rect: so a steady
  /// shown width gives steady values.
  static func isSteady(_ program: [Step]) -> Bool {
    let paints = program.contains(.paintWithColorRegister)
    var written: Set<Int> = []
    var painted = false
    for step in program {
      switch step {
      case .writeFromRegister(let register, let source, _):
        guard written.contains(source) else { return false }
        written.insert(register)
      case .writeFromWidth(let register, _, _), .writeConstant(let register, _):
        written.insert(register)
      case .paintWithColorRegister: painted = true
      case .read: if paints && !painted { return false }
      default: continue
      }
    }
    return program.contains(where: \.draws)
  }

  /// Every steady program of 1 to `longestProgram` steps over `alphabet`.
  static func programs(over alphabet: [Step]) -> [[Step]] {
    (1...longestProgram).flatMap { length in
      (1..<length).reduce(alphabet.map { [$0] }) { prefixes, _ in
        prefixes.flatMap { prefix in alphabet.map { prefix + [$0] } }
      }
    }.filter(isSteady)
  }

  static let floatPrograms = programs(over: floatAlphabet)
  static let mixedPrograms = programs(over: mixedAlphabet)

  /// What the variables hold between steps, as AndroidX's `RemoteComposeState` keeps them.
  struct Variables {
    var floats = Dictionary(uniqueKeysWithValues: zip(registerIDs, initialRegisterValues))
    var color = initialColor
    var text = initialText
    var pathIndex = initialPathIndex
    /// The colour the last `PaintData` set; nil before a program paints.
    var paintColor: UInt32?
  }

  /// The reference: AndroidX's paint of `program` over `variables`, applying each step in wire
  /// order at `width`; returns what each draw drew.
  static func androidXPaint(
    _ program: [Step], width: Float, variables: inout Variables
  ) -> [Drawn] {
    var drawn: [Drawn] = []
    for step in program {
      switch step {
      case .writeFromWidth(let register, let scale, let offset):
        variables.floats[register] = width * scale + offset
      case .writeFromRegister(let register, let source, let offset):
        variables.floats[register] = variables.floats[source, default: 0] + offset
      case .writeConstant(let register, let constant): variables.floats[register] = constant
      case .read(let register):
        drawn.append(
          .rect(rightEdge: variables.floats[register, default: 0], color: variables.paintColor))
      case .writeColor(let paletteIndex): variables.color = palette[paletteIndex]
      case .paintWithColorRegister: variables.paintColor = variables.color
      case .writeText(let order): variables.text = mergedText(order)
      case .drawTextRegister: drawn.append(.text(variables.text))
      case .selectPath(let pathIndex): variables.pathIndex = pathIndex
      case .drawSelectedPath: drawn.append(.path(farthestCoordinate: pathEnds[variables.pathIndex]))
      case .writeBothRegistersFromMatrix:
        for (register, component) in zip(registerIDs, zip(matrixInput, matrixTranslation)) {
          variables.floats[register] = component.0 + component.1
        }
      }
    }
    return drawn
  }

  /// What AndroidX draws on a frame that shows `width` again: one paint at it, then the frame's.
  static func steadyAndroidXPaint(_ program: [Step], width: Float) -> [Drawn] {
    var variables = Variables()
    _ = androidXPaint(program, width: width, variables: &variables)
    return androidXPaint(program, width: width, variables: &variables)
  }

  static func mergedText(_ order: MergeOrder) -> String {
    switch order {
    case .letterThenDigit: letterText + digitText
    case .digitThenLetter: digitText + letterText
    }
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
    case .writeColor(let paletteIndex):
      canvas.colorInterpolation(
        into: colorRegisterID, from: paletteIDs[paletteIndex],
        to: paletteIDs[(paletteIndex + 1) % paletteIDs.count], at: firstColorFraction)
    case .paintWithColorRegister:
      canvas.paintValues([NativeSwiftPaintCommand.colorID, colorRegisterID])
    case .writeText(.letterThenDigit):
      canvas.textMerge(into: textRegisterID, letterTextID, digitTextID)
    case .writeText(.digitThenLetter):
      canvas.textMerge(into: textRegisterID, digitTextID, letterTextID)
    case .drawTextRegister: canvas.drawText(textRegisterID)
    case .selectPath(let pathIndex):
      canvas.integerExpression(pathSelectorID, [.literal(pathIDs[pathIndex])])
    case .drawSelectedPath: canvas.drawPath(selectedBy: pathSelectorID)
    case .writeBothRegistersFromMatrix:
      canvas.multiply(matrixID, by: matrixInput, into: registerIDs)
    }
  }

  private static func session(_ program: [Step]) throws -> NativeSwiftDocumentSession {
    try Spec.laidOutSession(
      values: { document in
        for (registerID, initial) in zip(registerIDs, initialRegisterValues) {
          document.floatConstant(registerID, initial)
        }
        for (paletteID, color) in zip(paletteIDs, palette) {
          document.colorConstant(paletteID, color)
        }
        document.colorConstant(colorRegisterID, initialColor)
        document.text(id: letterTextID, letterText)
        document.text(id: digitTextID, digitText)
        document.text(id: textRegisterID, initialText)
        for (pathID, end) in zip(pathIDs, pathEnds) { document.pathData(pathID, lineTo: end) }
        document.integerConstant(pathSelectorID, pathIDs[initialPathIndex])
        document.matrixTranslate(
          matrixID, x: .literal(matrixTranslation[0]), y: .literal(matrixTranslation[1]))
      },
      canvas: { canvas in
        for step in program { write(step, into: canvas) }
      })
  }

  /// The draws of `commands` the programs observe; rect colours only when `program` paints.
  static func observedDraws(
    _ commands: [NativeSwiftDrawCommandSnapshot], of program: [Step]
  ) -> [Drawn] {
    let rightEdge = 2
    let paints = program.contains(.paintWithColorRegister)
    return commands.compactMap { command in
      switch command.kind {
      case NativeSwiftDrawKind.rect:
        .rect(rightEdge: command.values[rightEdge], color: paints ? command.colorARGB : nil)
      case NativeSwiftDrawKind.text: .text(command.text ?? "")
      case NativeSwiftDrawKind.path:
        .path(farthestCoordinate: command.path.flatMap(\.values).max() ?? 0)
      default: nil
      }
    }
  }

  /// What a frame showing the box `shownWidth` wide draws, after one frame at that width.
  static func paintedMidMotion(_ program: [Step]) throws -> [Drawn] {
    let session = try session(program)
    _ = try Spec.hostPaint(session, boxWidth: Spec.shownWidth)
    return observedDraws(try Spec.hostPaint(session, boxWidth: Spec.shownWidth), of: program)
  }

  /// What a laid-out frame draws once the motion lands, after a frame mid-motion and one at rest.
  static func paintedAtRest(_ program: [Step]) throws -> [Drawn] {
    let session = try session(program)
    _ = try Spec.hostPaint(session, boxWidth: Spec.shownWidth)
    _ = try Spec.laidOutCommands(session)
    return observedDraws(try Spec.laidOutCommands(session), of: program)
  }

  /// A mismatch: the program, the reference's draws and the player's.
  struct Mismatch: CustomStringConvertible {
    let program: [Step]
    let expected: [Drawn]
    let actual: [Drawn]

    var description: String { "\(program): expected \(expected), drew \(actual)" }
  }

  /// The programs whose `paint` differs from AndroidX's steady paint at `width`.
  static func mismatches(
    _ programs: [[Step]], width: Float, paint: ([Step]) throws -> [Drawn]
  ) throws -> [Mismatch] {
    try programs.compactMap { program in
      let painted = try paint(program)
      let expected = steadyAndroidXPaint(program, width: width)
      return painted == expected
        ? nil : Mismatch(program: program, expected: expected, actual: painted)
    }
  }

  @Test func aCanvasPaintsItsStepsInWireOrderAtTheShownWidth() throws {
    let found = try Self.mismatches(
      Self.floatPrograms, width: Spec.shownWidth, paint: Self.paintedMidMotion)

    #expect(found.isEmpty, "\(found.count) of \(Self.floatPrograms.count): \(found.prefix(3))")
  }

  @Test func aCanvasPaintedMidMotionPaintsTheFinalLayoutOnceItLands() throws {
    let found = try Self.mismatches(
      Self.floatPrograms, width: Spec.laidOutWidth, paint: Self.paintedAtRest)

    #expect(found.isEmpty, "\(found.count) of \(Self.floatPrograms.count): \(found.prefix(3))")
  }

  @Test func floatsColoursAndTextsPaintInWireOrderAtTheShownWidth() throws {
    let found = try Self.mismatches(
      Self.mixedPrograms, width: Spec.shownWidth, paint: Self.paintedMidMotion)

    #expect(found.isEmpty, "\(found.count) of \(Self.mixedPrograms.count): \(found.prefix(3))")
  }

  @Test func floatsColoursAndTextsPaintInWireOrderAtRest() throws {
    let found = try Self.mismatches(
      Self.mixedPrograms, width: Spec.laidOutWidth, paint: Self.paintedAtRest)

    #expect(found.isEmpty, "\(found.count) of \(Self.mixedPrograms.count): \(found.prefix(3))")
  }

  // The named cells of the generators' space, each as one fixed program.

  private static let register = registerIDs[0]
  private static let otherRegister = registerIDs[1]
  private static let unitScale: Float = 1
  private static let noOffset: Float = 0
  private static let independentConstant = constants[0]

  /// One ordering of writes and draws.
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
    OrderingCase(
      name: "a paint colour written before and after the draw",
      program: [
        .writeColor(paletteIndex: 0), .paintWithColorRegister,
        .writeFromWidth(register: register, scale: unitScale, offset: noOffset),
        .read(register: register), .writeColor(paletteIndex: 1),
      ]),
    // PaintData reads its colour where it stands (PaintBundle.java:1541-1542, 202-204).
    OrderingCase(
      name: "a colour written between the paint and the draw",
      program: [
        .writeColor(paletteIndex: 0), .paintWithColorRegister, .writeColor(paletteIndex: 1),
        .read(register: register),
      ]),
    OrderingCase(
      name: "a text merged before and after the draw",
      program: [.writeText(.letterThenDigit), .drawTextRegister, .writeText(.digitThenLetter)]),
    OrderingCase(
      name: "a path selector written before and after the draw",
      program: [.selectPath(pathIndex: 0), .drawSelectedPath, .selectPath(pathIndex: 1)]),
    OrderingCase(
      name: "a register written before the draw and by a matrix after it",
      program: [
        .writeFromWidth(register: otherRegister, scale: unitScale, offset: offsets[1]),
        .read(register: otherRegister), .writeBothRegistersFromMatrix,
      ]),
    // Values stay in RemoteComposeState between paints (RemoteComposeState.java:415-421), so a draw
    // whose value no earlier op writes reads what the previous paint's later writer left.
    OrderingCase(
      name: "a paint colour written only after the draw",
      program: [
        .paintWithColorRegister, .read(register: register), .writeColor(paletteIndex: 1),
      ]),
    OrderingCase(
      name: "a text merged only after the draw",
      program: [.drawTextRegister, .writeText(.digitThenLetter)]),
    OrderingCase(
      name: "a path selector written only after the draw",
      program: [.drawSelectedPath, .selectPath(pathIndex: 1)]),
    OrderingCase(
      name: "a register written only by a matrix after the draw",
      program: [.read(register: otherRegister), .writeBothRegistersFromMatrix]),
  ]

  @Test(arguments: orderingCases)
  func anOrderingPaintsAsAndroidXAtTheShownWidth(_ ordering: OrderingCase) throws {
    let painted = try Self.paintedMidMotion(ordering.program)

    #expect(painted == Self.steadyAndroidXPaint(ordering.program, width: Spec.shownWidth))
  }

  @Test(arguments: orderingCases)
  func anOrderingPaintsAsAndroidXAtRest(_ ordering: OrderingCase) throws {
    let painted = try Self.paintedAtRest(ordering.program)

    #expect(painted == Self.steadyAndroidXPaint(ordering.program, width: Spec.laidOutWidth))
  }
}
