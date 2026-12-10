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
    /// register = source + offset; `source` may be written later in the canvas: a forward chain.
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
    /// The width matrix = a translation by the width along x, by a `MatrixExpression`.
    case computeWidthMatrix
    /// `MatrixVectorMath`: the width matrix times `matrixInput`, into both float registers.
    case multiplyByWidthMatrix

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
      case .computeWidthMatrix: "mw=translate(w)"
      case .multiplyByWidthMatrix: "(r0,r1)=mw*v"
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
  /// A third float register, so a chain of forward writes can be three long, and every float
  /// register with its value before any canvas writes it.
  private static let chainRegisterID = 302
  private static let initialChainValue: Float = 3_000
  private static let initialFloats = Array(
    zip(registerIDs + [chainRegisterID], initialRegisterValues + [initialChainValue]))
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

  /// The matrix `computeWidthMatrix` writes and its x translation before any canvas writes it.
  private static let widthMatrixID = 346
  private static let initialWidthMatrixTranslation: Float = 0
  private static let noTranslationY: Float = 0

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

  /// The steps chain programs are made of: a read of the first register, each register written
  /// from the next, the last from the width, and a write closing a cycle.
  private static let chainAlphabet: [Step] = [
    .read(register: registerIDs[0]),
    .writeFromRegister(register: registerIDs[0], source: registerIDs[1], offset: offsets[0]),
    .writeFromRegister(register: registerIDs[1], source: chainRegisterID, offset: offsets[1]),
    .writeFromWidth(register: chainRegisterID, scale: 1, offset: offsets[0]),
    .writeFromWidth(register: registerIDs[1], scale: doubleScale, offset: offsets[1]),
    .writeFromRegister(register: registerIDs[1], source: registerIDs[0], offset: offsets[1]),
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

  /// The steps matrix-order programs are made of: a product of the width matrix, the matrix
  /// computed from the width, and a draw of the product's register, which two writers overwrite.
  private static let matrixOrderAlphabet: [Step] = [
    .multiplyByWidthMatrix,
    .computeWidthMatrix,
    .read(register: registerIDs[0]),
    .writeConstant(register: registerIDs[0], constant: constants[0]),
    .writeFromWidth(register: registerIDs[0], scale: doubleScale, offset: offsets[0]),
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

  /// Whether `program` draws something, settles under repeated layout passes (no cycle of
  /// writes), computes the shader matrix before a shader paint, and runs each of its `PaintData`
  /// before every rect: so a steady shown width gives steady values.
  static func isSteady(_ program: [Step]) -> Bool {
    let paintSteps = program.filter(\.paints)
    var applied: [Step] = []
    var computedShaderMatrix = false
    for step in program {
      switch step {
      case .computeShaderMatrix: computedShaderMatrix = true
      case .paintWithShaderMatrix:
        guard computedShaderMatrix else { return false }
        applied.append(step)
      case .paintWithColorRegister, .paintStrokeWidth: applied.append(step)
      case .read: guard paintSteps.allSatisfy(applied.contains) else { return false }
      default: continue
      }
    }
    return program.contains(where: \.draws) && settledLayoutVariables(program) != nil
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
  static let chainPrograms = programs(over: chainAlphabet)
  static let paintFieldPrograms = programs(over: paintFieldAlphabet, longest: longestPaintProgram)
  static let shaderPrograms = programs(over: shaderAlphabet, longest: longestPaintProgram)
  static let matrixOrderPrograms = programs(over: matrixOrderAlphabet)

  /// What the variables hold between steps, as AndroidX's `RemoteComposeState` keeps them.
  struct Variables: Equatable {
    var floats = Dictionary(uniqueKeysWithValues: initialFloats)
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
    /// The x translation the width matrix holds.
    var widthMatrixTranslationX = initialWidthMatrixTranslation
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
      case .computeWidthMatrix: variables.widthMatrixTranslationX = width
      case .multiplyByWidthMatrix:
        let translation = [variables.widthMatrixTranslationX, noTranslationY]
        for (register, component) in zip(registerIDs, zip(matrixInput, translation)) {
          variables.floats[register] = component.0 + component.1
        }
      }
    }
    return drawn
  }

  /// What a frame showing `width` draws: the layout passes at the laid-out width settle the canvas
  /// first (remote-core run at eea249910d72: a read before its writer draws laid-out w + 0.5 on
  /// every animated frame), then the frame's paint at `width`.
  static func steadyAndroidXPaint(_ program: [Step], width: Float) -> [Drawn] {
    guard var variables = settledLayoutVariables(program) else {
      Issue.record("\(program) never settles")
      return []
    }

    return androidXPaint(program, width: width, variables: &variables)
  }

  /// The variables once layout passes at the laid-out width stop changing them, nil for a cycle.
  /// One pass for a single forward write; a longer chain settles in more, where AndroidX lags a
  /// frame instead: an R40 deviation (scratchpad/axprobe/out-chain-rest.txt, out-chain-resize.txt).
  static func settledLayoutVariables(_ program: [Step]) -> Variables? {
    var variables = Variables()
    for _ in 0...program.count {
      let beforePass = variables
      _ = androidXPaint(program, width: Spec.laidOutWidth, variables: &variables)
      if variables == beforePass { return variables }
    }
    return nil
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
    case .computeWidthMatrix:
      canvas.matrixTranslate(widthMatrixID, x: .variable(Spec.widthID), y: .literal(noTranslationY))
    case .multiplyByWidthMatrix: canvas.multiply(widthMatrixID, by: matrixInput, into: registerIDs)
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
      values: writeValues,
      canvas: { canvas in
        for step in program { write(step, into: canvas) }
      })
  }

  /// `Spec.laidOutSession`'s document not yet laid out, so a test observes the first snapshot.
  private static func sessionBeforeLayout(_ program: [Step]) throws -> NativeSwiftDocumentSession {
    try NativeSwiftDocumentSession.open(
      data: ResolutionTestDocument.data(side: ResolutionTestDocument.largeSide) { document in
        document.componentWidth(of: Spec.boxID, into: Spec.widthID)
        writeValues(document)
        document.root { root in
          root.box(componentID: Spec.boxID)
          root.canvas(componentID: Spec.canvasID) { canvas in
            for step in program { write(step, into: canvas) }
          }
        }
      })
  }

  /// The values every program's document declares before its canvas.
  private static func writeValues(_ document: Writer) {
    for (registerID, initial) in initialFloats {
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
    document.matrixTranslate(
      widthMatrixID, x: .literal(initialWidthMatrixTranslation), y: .literal(noTranslationY))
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

  /// R40 deviation, see `chainCases`.
  @Test func forwardChainsPaintTheirSettledLaidOutValueAtTheShownWidth() throws {
    let found = try Self.mismatches(
      Self.chainPrograms, width: Spec.shownWidth, paint: Self.paintedMidMotion)

    #expect(found.isEmpty, "\(found.count) of \(Self.chainPrograms.count): \(found.prefix(3))")
  }

  /// R40 deviation, see `chainCases`.
  @Test func forwardChainsPaintTheirSettledLaidOutValueAtRest() throws {
    let found = try Self.mismatches(
      Self.chainPrograms, width: Spec.laidOutWidth, paint: Self.paintedAtRest)

    #expect(found.isEmpty, "\(found.count) of \(Self.chainPrograms.count): \(found.prefix(3))")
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

  @Test func matrixProductsPaintInWireOrderAtTheShownWidth() throws {
    let found = try Self.mismatches(
      Self.matrixOrderPrograms, width: Spec.shownWidth, paint: Self.paintedMidMotion)

    #expect(
      found.isEmpty, "\(found.count) of \(Self.matrixOrderPrograms.count): \(found.prefix(3))")
  }

  @Test func matrixProductsPaintInWireOrderAtRest() throws {
    let found = try Self.mismatches(
      Self.matrixOrderPrograms, width: Spec.laidOutWidth, paint: Self.paintedAtRest)

    #expect(
      found.isEmpty, "\(found.count) of \(Self.matrixOrderPrograms.count): \(found.prefix(3))")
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

  static let orderingCases: [OrderingCase] =
    [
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
      OrderingCase(
        name: "a matrix product before the matrix it reads",
        program: [.multiplyByWidthMatrix, .computeWidthMatrix, .read(register: register)]),
      OrderingCase(
        name: "a matrix product after the matrix it reads",
        program: [.computeWidthMatrix, .multiplyByWidthMatrix, .read(register: register)]),
    ] + chainCases

  /// Reads before a chain of forward writes. R40 deviation: AndroidX draws the laid-out value a
  /// paint late and lags at the shown width mid-motion; these expect the settled laid-out value
  /// (scratchpad/axprobe/out-chain-rest.txt, out-chain-resize.txt at eea249910d72).
  static let chainCases: [OrderingCase] = [
    OrderingCase(
      name: "a read before a chain of two forward writes",
      program: [
        .read(register: register),
        .writeFromRegister(register: register, source: otherRegister, offset: offsets[0]),
        .writeFromWidth(register: otherRegister, scale: unitScale, offset: offsets[0]),
      ]),
    OrderingCase(
      name: "a read before a chain of three forward writes",
      program: [
        .read(register: register),
        .writeFromRegister(register: register, source: otherRegister, offset: offsets[0]),
        .writeFromRegister(register: otherRegister, source: chainRegisterID, offset: offsets[1]),
        .writeFromWidth(register: chainRegisterID, scale: unitScale, offset: offsets[0]),
      ]),
  ]

  @Test(arguments: orderingCases)
  func anOrderingPaintsAsAndroidXAtTheShownWidth(_ ordering: OrderingCase) throws {
    let painted = try Self.paintedMidMotion(ordering.program)

    #expect(painted == Self.steadyAndroidXPaint(ordering.program, width: Spec.shownWidth))
  }

  /// R40 deviation, see `chainCases`: the first snapshot already draws the settled value.
  @Test(arguments: chainCases)
  func aChainPaintsItsSettledValueOnTheFirstSnapshot(_ ordering: OrderingCase) throws {
    let session = try Self.sessionBeforeLayout(ordering.program)

    let snapshot = try session.snapshot(measuredComponents: Spec.box(width: Spec.laidOutWidth))
    let canvas = try #require(Spec.node(Spec.canvasID, in: snapshot.root))
    #expect(
      Self.observedDraws(canvas.commands, of: ordering.program)
        == Self.steadyAndroidXPaint(ordering.program, width: Spec.laidOutWidth))
  }

  @Test(arguments: orderingCases)
  func anOrderingPaintsAsAndroidXAtRest(_ ordering: OrderingCase) throws {
    let painted = try Self.paintedAtRest(ordering.program)

    #expect(painted == Self.steadyAndroidXPaint(ordering.program, width: Spec.laidOutWidth))
  }

  // Cells outside the step alphabet: a host write, a clock, a function body, a bitmap.

  /// The named float a host writes, its value before the write and the value it writes.
  private static let hostFloatID = 350
  private static let hostFloatName = "hostFloat"
  private static let initialHostFloat: Float = 3
  private static let hostWrittenFloat: Float = 13

  /// A canvas whose `PaintData` and two rects all read the host float.
  private static func hostFloatSession() throws -> NativeSwiftDocumentSession {
    try Spec.laidOutSession(
      values: { document in
        document.floatConstant(hostFloatID, initialHostFloat)
        document.namedVariable(
          id: hostFloatID, type: NativeSwiftNamedVariableType.float, name: hostFloatName)
      },
      canvas: { canvas in
        for step in hostFloatProgram { write(step, into: canvas) }
      })
  }

  private static let hostFloatProgram: [Step] = [
    .paintStrokeWidth(register: hostFloatID), .read(register: hostFloatID),
    .read(register: hostFloatID),
  ]

  /// AndroidX writes a host value into its one state and every op re-reads it in order on the next
  /// paint (CanvasLayout.java:214-229@eea249910d72): each reader shows the written value.
  private static let hostWrittenDraws = Array(
    repeating: Drawn.rect(
      rightEdge: hostWrittenFloat, color: nil, strokeWidth: hostWrittenFloat),
    count: 2)

  @Test func aHostWriteBetweenSnapshotAndPaintReachesEveryReaderOfThePaint() throws {
    let session = try Self.hostFloatSession()
    _ = try Spec.hostPaint(session, boxWidth: Spec.shownWidth)

    #expect(session.setFloat(Self.hostWrittenFloat, for: Self.hostFloatName))
    let painted = try Spec.hostPaint(session, boxWidth: Spec.shownWidth)

    #expect(Self.observedDraws(painted, of: Self.hostFloatProgram) == Self.hostWrittenDraws)
  }

  @Test func aHostWriteReachesEveryReaderOfTheNextSnapshot() throws {
    let session = try Self.hostFloatSession()

    #expect(session.setFloat(Self.hostWrittenFloat, for: Self.hostFloatName))
    let laidOut = try Spec.laidOutCommands(session)

    #expect(Self.observedDraws(laidOut, of: Self.hostFloatProgram) == Self.hostWrittenDraws)
  }

  /// The matrix a clock drives, and a frame half a second after `KotlinReference.epochMillis`,
  /// where CONTINUOUS_SEC is `KotlinReference.continuousSeconds`.
  private static let timedMatrixID = 347
  private static let frameIntervalSeconds: TimeInterval = 0.5
  private static let millisecondsPerSecond: Double = 1_000
  private static let firstFrameClock = NativeSwiftWallClock(
    epochMillis: KotlinReference.epochMillis)
  private static let secondFrameClock = NativeSwiftWallClock(
    epochMillis: KotlinReference.epochMillis + Int64(frameIntervalSeconds * millisecondsPerSecond))

  /// A canvas multiplying the clock-driven matrix before the `MatrixExpression` that computes it,
  /// then drawing the product's x, after a frame at `firstFrameClock`.
  private static func timedMatrixSession() throws -> NativeSwiftDocumentSession {
    let session = try Spec.laidOutSession(
      values: { document in
        writeValues(document)
        document.matrixTranslate(
          timedMatrixID, x: .literal(initialWidthMatrixTranslation), y: .literal(noTranslationY))
      },
      canvas: { canvas in
        canvas.multiply(timedMatrixID, by: matrixInput, into: registerIDs)
        canvas.matrixTranslate(
          timedMatrixID, x: .variable(NativeSwiftSystemVariables.continuousSeconds),
          y: .literal(noTranslationY))
        canvas.drawRect(widthFrom: register)
      })
    _ = try session.snapshot(
      timeSeconds: 0, wallClock: firstFrameClock,
      measuredComponents: Spec.box(width: Spec.laidOutWidth))
    return session
  }

  /// The product's x on the second frame: the matrix of that frame, as the layout pass runs the
  /// canvas at the frame's time before its paint (forward-read probe, out-resize.txt).
  private static let secondFrameProductX =
    matrixInput[0] + KotlinReference.continuousSeconds + Float(frameIntervalSeconds)

  @Test func aMatrixProductBeforeItsClockDrivenMatrixIsNotAFrameBehindAtRest() throws {
    let session = try Self.timedMatrixSession()

    let snapshot = try session.snapshot(
      timeSeconds: Self.frameIntervalSeconds, wallClock: Self.secondFrameClock,
      measuredComponents: Spec.box(width: Spec.laidOutWidth))

    let canvas = try #require(Spec.node(Spec.canvasID, in: snapshot.root))
    #expect(Spec.rectRightEdges(canvas.commands) == [Self.secondFrameProductX])
  }

  @Test func aMatrixProductBeforeItsClockDrivenMatrixIsNotAFrameBehindMidMotion() throws {
    let session = try Self.timedMatrixSession()
    _ = try session.snapshot(
      timeSeconds: Self.frameIntervalSeconds, wallClock: Self.secondFrameClock,
      measuredComponents: Spec.box(width: Spec.laidOutWidth))

    let painted = try Spec.hostPaint(session, boxWidth: Spec.shownWidth)

    #expect(Spec.rectRightEdges(painted) == [Self.secondFrameProductX])
  }

  /// A `FloatFunctionDefine` whose body computes a matrix from the box width; body ops register
  /// their listeners like top-level ones (CoreDocument.java:1548-1562, MatrixExpression.java:89-93,
  /// MatrixVectorMath.java:76-84@eea249910d72), so the product follows the width.
  private static let widthFunctionID = 360
  private static let widthFunctionArgumentID = 361
  private static let functionMatrixID = 362

  private static func functionMatrixSession() throws -> NativeSwiftDocumentSession {
    try Spec.laidOutSession(
      values: { document in
        writeValues(document)
        document.floatFunction(widthFunctionID, argumentID: widthFunctionArgumentID) { body in
          body.matrixTranslate(
            functionMatrixID, x: .variable(Spec.widthID), y: .literal(noTranslationY))
        }
        document.multiply(functionMatrixID, by: matrixInput, into: registerIDs)
      },
      canvas: { $0.drawRect(widthFrom: register) })
  }

  @Test func aMatrixFromAFunctionBodyFollowsTheShownWidthMidMotion() throws {
    let session = try Self.functionMatrixSession()
    _ = try Spec.hostPaint(session, boxWidth: Spec.shownWidth)

    let painted = try Spec.hostPaint(session, boxWidth: Spec.shownWidth)

    #expect(Spec.rectRightEdges(painted) == [Self.matrixInput[0] + Spec.shownWidth])
  }

  @Test func aMatrixFromAFunctionBodyFollowsTheLaidOutWidthAtRest() throws {
    let session = try Self.functionMatrixSession()
    _ = try Spec.hostPaint(session, boxWidth: Spec.shownWidth)

    let laidOut = try Spec.laidOutCommands(session)

    #expect(Spec.rectRightEdges(laidOut) == [Self.matrixInput[0] + Spec.laidOutWidth])
  }

  /// A bitmap, and one id that a canvas float constant and the bitmap's width attribute both
  /// write. Inside a canvas both run in wire order every paint, so each draw sees the nearest
  /// earlier write (CyclesProbe, review-kit/research/androidx-logs/out-bitmap*-{rest,resize}.txt).
  private static let bitmapID = 370
  private static let bitmapSide = 4
  private static let sharedSizeID = 371

  private static func sizeWritersSession(constantFirst: Bool) throws -> NativeSwiftDocumentSession {
    try Spec.laidOutSession(
      values: { $0.opaqueBitmap(bitmapID, side: bitmapSide) },
      canvas: { canvas in
        let writers: [(Writer) -> Void] = [
          { $0.floatConstant(sharedSizeID, independentConstant) },
          { $0.imageWidth(sharedSizeID, of: bitmapID) },
        ]
        for writer in constantFirst ? writers : writers.reversed() {
          writer(canvas)
          canvas.drawRect(widthFrom: sharedSizeID)
        }
      })
  }

  /// The right edges each order draws: the constant, then the width, or the reverse.
  private static func sizeWriterEdges(constantFirst: Bool) -> [Float] {
    let edges = [independentConstant, Float(bitmapSide)]
    return constantFirst ? edges : edges.reversed()
  }

  @Test(arguments: [true, false])
  func aFloatConstantAndABitmapWidthAtOneIDPaintInWireOrderMidMotion(constantFirst: Bool) throws {
    let session = try Self.sizeWritersSession(constantFirst: constantFirst)
    _ = try Spec.hostPaint(session, boxWidth: Spec.shownWidth)

    let painted = try Spec.hostPaint(session, boxWidth: Spec.shownWidth)

    #expect(Spec.rectRightEdges(painted) == Self.sizeWriterEdges(constantFirst: constantFirst))
  }

  @Test(arguments: [true, false])
  func aFloatConstantAndABitmapWidthAtOneIDPaintInWireOrderAtRest(constantFirst: Bool) throws {
    let session = try Self.sizeWritersSession(constantFirst: constantFirst)
    _ = try Spec.hostPaint(session, boxWidth: Spec.shownWidth)

    let laidOut = try Spec.laidOutCommands(session)

    #expect(Spec.rectRightEdges(laidOut) == Self.sizeWriterEdges(constantFirst: constantFirst))
  }

  /// A counter `c = c + 1` before its draw, then a read before a two-write forward chain.
  /// CyclesProbe (review-kit/research/androidx-logs/out-counter-{rest,resize}.txt): AndroidX adds
  /// one per pass, so one per paint at rest but two per animated frame (layout pass + paint) and
  /// three on a measure frame. Ardmn's rule: no artifact of pass count, one step per frame; the
  /// chain still paints its settled laid-out value (see `chainCases`).
  private static let counterID = 380
  private static let counterStep: Float = 1
  private static let counterProgram: [Step] = [
    .writeFromRegister(register: counterID, source: counterID, offset: counterStep),
    .read(register: counterID),
    .read(register: register),
    .writeFromRegister(register: register, source: otherRegister, offset: offsets[0]),
    .writeFromWidth(register: otherRegister, scale: unitScale, offset: offsets[0]),
  ]

  private static func counterSession() throws -> NativeSwiftDocumentSession {
    try Spec.laidOutSession(
      values: { document in
        writeValues(document)
        document.floatConstant(counterID, 0)
      },
      canvas: { canvas in
        for step in counterProgram { write(step, into: canvas) }
      })
  }

  /// The chain's settled laid-out value, which every frame of `counterProgram` draws.
  private static let settledChainEdge = Spec.laidOutWidth + offsets[0] + offsets[0]

  /// Whether two consecutive frames of `counterProgram` drew the counter one step apart and the
  /// chain at its settled value.
  private static func isOneCounterStep(from earlier: [Float], to later: [Float]) -> Bool {
    later.count == 2 && earlier.count == 2 && later[0] - earlier[0] == counterStep
      && later[1] == settledChainEdge && earlier[1] == settledChainEdge
  }

  /// The right edges the canvas draws on frame `frame`, one `frameIntervalSeconds` apart: laid
  /// out at rest; mid-motion, laid out and then painted at the shown width.
  private static func frameEdges(
    _ session: NativeSwiftDocumentSession, frame: Int, midMotion: Bool
  ) throws -> [Float] {
    let snapshot = try session.snapshot(
      timeSeconds: Double(frame) * frameIntervalSeconds,
      measuredComponents: Spec.box(width: Spec.laidOutWidth))
    guard midMotion else {
      return Spec.rectRightEdges(try #require(Spec.node(Spec.canvasID, in: snapshot.root)).commands)
    }

    return Spec.rectRightEdges(try Spec.hostPaint(session, boxWidth: Spec.shownWidth))
  }

  @Test func aCounterBesideAForwardChainStepsOncePerFrameMidMotion() throws {
    let session = try Self.counterSession()
    let earlier = try Self.frameEdges(session, frame: 1, midMotion: true)

    let later = try Self.frameEdges(session, frame: 2, midMotion: true)

    #expect(Self.isOneCounterStep(from: earlier, to: later), "\(earlier) then \(later)")
  }

  @Test func aCounterBesideAForwardChainStepsOncePerFrameAtRest() throws {
    let session = try Self.counterSession()
    let earlier = try Self.frameEdges(session, frame: 1, midMotion: false)

    let later = try Self.frameEdges(session, frame: 2, midMotion: false)

    #expect(Self.isOneCounterStep(from: earlier, to: later), "\(earlier) then \(later)")
  }

  /// A forward cycle `r = s + 1; s = r + 1` after a draw of `r`. AndroidX has no cycle guard and
  /// runs it once per pass, so r grows by two per paint at rest (CyclesProbe,
  /// review-kit/research/androidx-logs/out-cycle-{rest,resize}.txt); we expect that per frame, never settling.
  private static let cycleProgram: [Step] = [
    .read(register: register),
    .writeFromRegister(register: register, source: otherRegister, offset: offsets[1]),
    .writeFromRegister(register: otherRegister, source: register, offset: offsets[1]),
  ]
  private static let cycleGrowthPerFrame = offsets[1] + offsets[1]

  @Test func aForwardCycleGrowsByOneRoundPerFrameMidMotion() throws {
    let session = try Self.session(Self.cycleProgram)
    let earlier = try Self.frameEdges(session, frame: 1, midMotion: true)

    let later = try Self.frameEdges(session, frame: 2, midMotion: true)

    #expect(zip(earlier, later).map { $1 - $0 } == [Self.cycleGrowthPerFrame])
  }

  @Test func aForwardCycleGrowsByOneRoundPerFrameAtRest() throws {
    let session = try Self.session(Self.cycleProgram)
    let earlier = try Self.frameEdges(session, frame: 1, midMotion: false)

    let later = try Self.frameEdges(session, frame: 2, midMotion: false)

    #expect(zip(earlier, later).map { $1 - $0 } == [Self.cycleGrowthPerFrame])
  }

  /// A document without layout drawing at its root: `x = 10; rect(x); x = 20; rect(x)`. AndroidX
  /// applies top-level constants once at load, last write wins, and repaints only draws
  /// (CoreDocument.java:1620, 2477-2490; review-kit/research/androidx-logs/out-legacy-rest.txt).
  @Test func aDocumentWithoutLayoutDrawsTheLastConstantOnEveryFrame() throws {
    let (firstValue, lastValue): (Float, Float) = (10, 20)
    let documentSide = 100
    let document = Writer()
    document.header(width: documentSide, height: documentSide)
    for value in [firstValue, lastValue] {
      document.floatConstant(Self.register, value)
      document.drawRect(widthFrom: Self.register)
    }
    let session = try NativeSwiftDocumentSession.open(data: document.data)

    let first = Spec.rectRightEdges(try session.snapshot().root.commands)
    let second = Spec.rectRightEdges(try session.snapshot().root.commands)

    #expect(first == [lastValue, lastValue])
    #expect(second == [lastValue, lastValue])
  }
}

extension Writer {
  /// `FloatFunctionDefine` of one argument: `functionID`, `argumentID`, then `body`.
  fileprivate func floatFunction(_ functionID: Int, argumentID: Int, _ body: (Writer) -> Void) {
    let argumentCount = 1
    container(body) {
      $0.u8(NativeSwiftWireOpcode.functionDefine).int(functionID).int(argumentCount)
        .int(argumentID)
    }
  }

  /// `ImageAttribute`: the width of the bitmap at `bitmapID`, with no arguments.
  fileprivate func imageWidth(_ outputID: Int, of bitmapID: Int) {
    let noArguments = 0
    u8(NativeSwiftWireOpcode.attributeImage).int(outputID).int(bitmapID)
      .u16(NativeSwiftImageAttributeType.width).u16(noArguments)
  }
}
