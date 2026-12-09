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
    /// `PaintData` whose stroke width reads `register`, and nothing else.
    case paintStrokeWidth(register: Int)
    /// The shader matrix = a translation by the shader input register, by a `MatrixExpression`.
    case computeShaderMatrix
    /// `PaintData` setting a gradient shader whose local matrix is the shader matrix.
    case paintWithShaderMatrix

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
      case .paintStrokeWidth(let register): "paint stroke r\(register)"
      case .computeShaderMatrix: "m=translate(shader input)"
      case .paintWithShaderMatrix: "paint shader m"
      }
    }

    /// Whether the step draws something the comparison observes.
    var draws: Bool {
      switch self {
      case .read, .drawTextRegister, .drawSelectedPath: true
      default: false
      }
    }

    /// Whether the step is a `PaintData`.
    var paints: Bool {
      switch self {
      case .paintWithColorRegister, .paintStrokeWidth, .paintWithShaderMatrix: true
      default: false
      }
    }
  }

  /// One observed draw: a rect's right edge and each paint field the program sets (its colour,
  /// stroke width, shader matrix x translation); a text; or the farthest coordinate a path reaches.
  enum Drawn: Equatable, CustomStringConvertible {
    case rect(
      rightEdge: Float, color: UInt32?, strokeWidth: Float? = nil, shaderTranslationX: Float? = nil)
    case text(String)
    case path(farthestCoordinate: Float)

    var description: String {
      switch self {
      case .rect(let rightEdge, let color, let strokeWidth, let shaderTranslationX):
        let paintFields = [
          color.map { "#\(String($0, radix: 16))" }, strokeWidth.map { "stroke \($0)" },
          shaderTranslationX.map { "shader dx \($0)" },
        ]
        return (["rect \(rightEdge)"] + paintFields.compactMap { $0 }).joined(separator: " ")
      case .text(let text): return "text \(text)"
      case .path(let farthestCoordinate): return "path to \(farthestCoordinate)"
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

  /// The matrix a shader paint uses, a translation by `shaderInputRegisterID` along x, and the
  /// gradient it sets: a sweep of the palette around the origin.
  private static let shaderMatrixID = 345
  private static let shaderInputRegisterID = registerIDs[1]
  private static let shaderTranslationY: Float = 0
  private static let gradientCenter: Float = 0
  /// Android's `Matrix.MTRANS_X`: the x translation's index in the 3x3 matrix AndroidX's View
  /// player gives the shader (AndroidPaintContext.java:1086-1088@eea249910d72).
  private static let shaderTranslationXIndex = 2
  /// The longest program over the paint alphabets: a field set, its source rewritten, another
  /// `PaintData`, then a draw.
  private static let longestPaintProgram = 5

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

  /// The steps paint-field programs are made of: a float and a colour, each written two ways,
  /// a `PaintData` reading each, and a draw reading the float.
  private static let paintFieldAlphabet: [Step] = [
    .writeFromWidth(register: registerIDs[0], scale: doubleScale, offset: offsets[0]),
    .writeConstant(register: registerIDs[0], constant: constants[0]),
    .read(register: registerIDs[0]),
    .writeColor(paletteIndex: 0),
    .writeColor(paletteIndex: 1),
    .paintWithColorRegister,
    .paintStrokeWidth(register: registerIDs[0]),
  ]

  /// The steps shader programs are made of: the shader input written two ways, the shader matrix
  /// computed from it, a shader paint and a draw reading the same input.
  private static let shaderAlphabet: [Step] = [
    .writeFromWidth(register: shaderInputRegisterID, scale: 1, offset: offsets[1]),
    .writeConstant(register: shaderInputRegisterID, constant: constants[0]),
    .computeShaderMatrix,
    .paintWithShaderMatrix,
    .read(register: shaderInputRegisterID),
  ]

  /// Whether `program` draws something, reads a register through another only after that one
  /// was written in the same paint, computes the shader matrix before a shader paint, and runs
  /// each of its `PaintData` before every rect: so a steady shown width gives steady values.
  static func isSteady(_ program: [Step]) -> Bool {
    let paintSteps = program.filter(\.paints)
    var written: Set<Int> = []
    var applied: [Step] = []
    var computedShaderMatrix = false
    for step in program {
      switch step {
      case .writeFromRegister(let register, let source, _):
        guard written.contains(source) else { return false }
        written.insert(register)
      case .writeFromWidth(let register, _, _), .writeConstant(let register, _):
        written.insert(register)
      case .computeShaderMatrix: computedShaderMatrix = true
      case .paintWithShaderMatrix:
        guard computedShaderMatrix else { return false }
        applied.append(step)
      case .paintWithColorRegister, .paintStrokeWidth: applied.append(step)
      case .read: guard paintSteps.allSatisfy(applied.contains) else { return false }
      default: continue
      }
    }
    return program.contains(where: \.draws)
  }

  /// Every steady program of 1 to `longest` steps over `alphabet`.
  static func programs(over alphabet: [Step], longest: Int = longestProgram) -> [[Step]] {
    (1...longest).flatMap { length in
      (1..<length).reduce(alphabet.map { [$0] }) { prefixes, _ in
        prefixes.flatMap { prefix in alphabet.map { prefix + [$0] } }
      }
    }.filter(isSteady)
  }

  static let floatPrograms = programs(over: floatAlphabet)
  static let mixedPrograms = programs(over: mixedAlphabet)
  static let paintFieldPrograms = programs(over: paintFieldAlphabet, longest: longestPaintProgram)
  static let shaderPrograms = programs(over: shaderAlphabet, longest: longestPaintProgram)

  /// What the variables hold between steps, as AndroidX's `RemoteComposeState` keeps them.
  struct Variables {
    var floats = Dictionary(uniqueKeysWithValues: zip(registerIDs, initialRegisterValues))
    var color = initialColor
    var text = initialText
    var pathIndex = initialPathIndex
    /// The colour the last `PaintData` set; nil before a program paints.
    var paintColor: UInt32?
    /// The x translation the shader matrix holds; nil before a program computes it.
    var shaderMatrixTranslationX: Float?
    /// The stroke width and shader matrix x translation the last `PaintData` setting each set.
    var paintStrokeWidth: Float?
    var paintShaderTranslationX: Float?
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
          .rect(
            rightEdge: variables.floats[register, default: 0], color: variables.paintColor,
            strokeWidth: variables.paintStrokeWidth,
            shaderTranslationX: variables.paintShaderTranslationX))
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
      case .paintStrokeWidth(let register):
        variables.paintStrokeWidth = variables.floats[register, default: 0]
      case .computeShaderMatrix:
        variables.shaderMatrixTranslationX = variables.floats[shaderInputRegisterID, default: 0]
      case .paintWithShaderMatrix:
        variables.paintShaderTranslationX = variables.shaderMatrixTranslationX
      }
    }
    return drawn
  }

  /// What AndroidX draws on a frame showing `width`: the layout pass at the laid-out width runs the
  /// canvas first (remote-core run at eea249910d72: a read before its writer draws laid-out w + 0.5
  /// on every animated frame), then the frame's paint at `width`.
  static func steadyAndroidXPaint(_ program: [Step], width: Float) -> [Drawn] {
    var variables = Variables()
    _ = androidXPaint(program, width: Spec.laidOutWidth, variables: &variables)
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
    case .paintStrokeWidth(let register):
      canvas.paintValues([
        NativeSwiftPaintCommand.strokeWidth, FloatWord.variable(register).wireWord,
      ])
    case .computeShaderMatrix:
      canvas.matrixTranslate(
        shaderMatrixID, x: .variable(shaderInputRegisterID), y: .literal(shaderTranslationY))
    case .paintWithShaderMatrix: canvas.paintValues(shaderPaintWords)
    }
  }

  /// `PaintData` of a sweep gradient over the palette, then the shader matrix
  /// (PaintBundle.java:940-960 and 1251-1255@eea249910d72).
  private static let shaderPaintWords: [Int] = {
    let highHalfShift = 16
    let (noColorIDs, noStops) = (0, 0)
    let sweepGradient =
      NativeSwiftPaintCommand.gradient | NativeSwiftPaintGradientKind.sweep << highHalfShift
    return [sweepGradient, noColorIDs << highHalfShift | palette.count] + palette.map(argbWord)
      + [noStops, Writer.literal(gradientCenter), Writer.literal(gradientCenter)]
      + [NativeSwiftPaintCommand.shaderMatrix, Writer.nanReference(shaderMatrixID)]
  }()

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

  /// The draws of `commands` the programs observe; a rect's paint fields only those `program`
  /// sets.
  static func observedDraws(
    _ commands: [NativeSwiftDrawCommandSnapshot], of program: [Step]
  ) -> [Drawn] {
    let rightEdge = 2
    let setsColor = program.contains(.paintWithColorRegister)
    let setsStrokeWidth = program.contains {
      if case .paintStrokeWidth = $0 { true } else { false }
    }
    let setsShader = program.contains(.paintWithShaderMatrix)
    return commands.compactMap { command in
      switch command.kind {
      case NativeSwiftDrawKind.rect:
        .rect(
          rightEdge: command.values[rightEdge], color: setsColor ? command.colorARGB : nil,
          strokeWidth: setsStrokeWidth ? command.strokeWidth : nil,
          shaderTranslationX: setsShader
            ? command.shaderMatrix?.dropFirst(shaderTranslationXIndex).first : nil)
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

  @Test func paintFieldsKeepTheValueOfThePaintDataThatSetThemAtTheShownWidth() throws {
    let found = try Self.mismatches(
      Self.paintFieldPrograms, width: Spec.shownWidth, paint: Self.paintedMidMotion)

    #expect(
      found.isEmpty, "\(found.count) of \(Self.paintFieldPrograms.count): \(found.prefix(3))")
  }

  @Test func paintFieldsKeepTheValueOfThePaintDataThatSetThemAtRest() throws {
    let found = try Self.mismatches(
      Self.paintFieldPrograms, width: Spec.laidOutWidth, paint: Self.paintedAtRest)

    #expect(
      found.isEmpty, "\(found.count) of \(Self.paintFieldPrograms.count): \(found.prefix(3))")
  }

  @Test func aShaderKeepsTheMatrixAsAtItsPaintDataAtTheShownWidth() throws {
    let found = try Self.mismatches(
      Self.shaderPrograms, width: Spec.shownWidth, paint: Self.paintedMidMotion)

    #expect(found.isEmpty, "\(found.count) of \(Self.shaderPrograms.count): \(found.prefix(3))")
  }

  @Test func aShaderKeepsTheMatrixAsAtItsPaintDataAtRest() throws {
    let found = try Self.mismatches(
      Self.shaderPrograms, width: Spec.laidOutWidth, paint: Self.paintedAtRest)

    #expect(found.isEmpty, "\(found.count) of \(Self.shaderPrograms.count): \(found.prefix(3))")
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
    // Values stay in RemoteComposeState between passes (RemoteComposeState.java:415-421), so a draw
    // whose value no earlier op writes reads what the layout pass's later writer left.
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
    // A PaintData resolves its fields where it stands and sets only those
    // (PaintBundle.java:1530-1546, 198-204@eea249910d72).
    OrderingCase(
      name: "a colour set by one paint, its source rewritten, then a paint of the stroke width",
      program: [
        .writeFromWidth(register: register, scale: unitScale, offset: noOffset),
        .writeColor(paletteIndex: 0), .paintWithColorRegister, .writeColor(paletteIndex: 1),
        .paintStrokeWidth(register: register), .read(register: register),
      ]),
    OrderingCase(
      name: "a register read as the stroke width, rewritten, then read as the rect's edge",
      program: [
        .writeFromWidth(register: register, scale: doubleScale, offset: noOffset),
        .paintStrokeWidth(register: register),
        .writeConstant(register: register, constant: independentConstant),
        .read(register: register),
      ]),
    // The View player applies the shader matrix when PaintData applies
    // (AndroidPaintContext.java:1081-1089@eea249910d72).
    OrderingCase(
      name: "a shader matrix recomputed between its paint and the draw",
      program: [
        .writeFromWidth(register: otherRegister, scale: unitScale, offset: offsets[1]),
        .computeShaderMatrix, .paintWithShaderMatrix,
        .writeConstant(register: otherRegister, constant: independentConstant),
        .computeShaderMatrix, .read(register: otherRegister),
      ]),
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
