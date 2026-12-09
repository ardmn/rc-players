import Foundation

/// A paint gradient held as it arrived on the wire, so its colours and coordinates resolve at the
/// same point as every other draw value. Colour words are literal ARGB unless its bit is set in
/// `colorRegister`, in which case they are colour IDs to look up.
struct ParsedGradient {
  /// How many colour words the register can mark as colour ids: its low sixteen bits.
  static let maximumColorIDs = 16

  var kind: Int
  var colorWords: [Int]
  var colorRegister: Int
  var stopWords: [UInt32]
  var coordinateWords: [UInt32]
  var tileMode: Int
}

/// Command types in a `PAINT_DATA` bundle, which are separate from document operation opcodes.
enum NativeSwiftPaintCommand {
  static let textSize = 1
  static let color = 4
  static let strokeWidth = 5
  static let strokeMiter = 6
  static let strokeCap = 7
  static let style = 8
  static let shader = 9
  static let imageFilterQuality = 10
  static let gradient = 11
  static let alpha = 12
  static let colorFilter = 13
  static let antiAlias = 14
  static let strokeJoin = 15
  static let typeface = 16
  static let filterBitmap = 17
  static let blendMode = 18
  static let colorID = 19
  static let colorFilterID = 20
  static let clearColorFilter = 21
  static let shaderMatrix = 22
  static let fontAxis = 23
  static let texture = 24
  static let pathEffect = 25
  static let fallbackTypeface = 26
}

enum NativeSwiftPaintStyle {
  static let fill = 0
  static let stroke = 1
  static let fillAndStroke = 2
}

enum NativeSwiftPaintGradientKind {
  static let linear = 0
  static let radial = 1
  static let sweep = 2
}

enum NativeSwiftPaintFilterQuality {
  static let none = 0
  static let low = 1
  static let medium = 2
  static let high = 3
}

struct ParsedPaint {
  var colorARGB: UInt32 = 0xff00_0000
  var colorID: Int?
  var colorFilterARGB: UInt32?
  var colorFilterID: Int?
  var colorFilterMode: NativeSwiftPaintBlendMode?
  /// Byte offset of the bundle that installed the filter, for deferred draw diagnostics.
  var colorFilterOffset = 0
  var gradient: ParsedGradient?
  /// The paint's alpha word: a literal, or a reference resolved — and clamped to 0…1 — when a
  /// command resolves, so a function can fade by one of its arguments.
  var alpha: UInt32 = Float(1).bitPattern
  var strokeWidth: UInt32 = Float(1).bitPattern
  var isStroke = false
  var strokeCap = NativeSwiftStrokeCap.butt
  var strokeJoin = NativeSwiftStrokeJoin.miter
  var blendMode = NativeSwiftPaintBlendMode.sourceOver
  var textureImageID: Int?
  var textureTileModeX = 0
  var textureTileModeY = 0
  /// The `MatrixAccess` id a `SHADER_MATRIX` field named, or nil when the field was cleared or
  /// never set. Applies to whichever shader the paint currently carries.
  var shaderMatrixID: Int?
  /// The shader matrix a `PaintData` step fixed `shaderMatrixID` to, as the View and Kotlin
  /// players read it at the PaintData (AndroidPaintContext.java:1081-1089, RcComposePlayer.kt:8405).
  var fixedShaderMatrix: [Float]?
  /// How an image or texture is sampled: 0 none, 1 low, 2 medium, 3 high. Nil when the paint never
  /// said, which leaves the renderer's default in place.
  var filterQuality: Int?
  var textSize: UInt32 = Float(16).bitPattern
}

extension ParsedPaint {
  /// The paint with each reference handed to `float`, `color` or `shaderMatrix`, which return the
  /// literal to fix it to, or nil to keep it. The one list of paint fields that hold references.
  func mapReferences(
    float: (_ id: Int) -> Float?, color: (_ id: Int) -> UInt32?,
    shaderMatrix: (_ id: Int) -> [Float]?
  ) -> ParsedPaint {
    func fixed(_ word: UInt32) -> UInt32 {
      NativeSwiftFloatExpression.referenceID(word).flatMap(float)?.bitPattern ?? word
    }
    var mapped = self
    mapped.textSize = fixed(textSize)
    mapped.strokeWidth = fixed(strokeWidth)
    mapped.alpha = fixed(alpha)
    if let colorID, let literal = color(colorID) {
      (mapped.colorARGB, mapped.colorID) = (literal, nil)
    }
    if let colorFilterID, let literal = color(colorFilterID) {
      (mapped.colorFilterARGB, mapped.colorFilterID) = (literal, nil)
    }
    if var gradient {
      gradient.stopWords = gradient.stopWords.map(fixed)
      gradient.coordinateWords = gradient.coordinateWords.map(fixed)
      for index in gradient.colorWords.indices
      where index < ParsedGradient.maximumColorIDs && gradient.colorRegister & (1 << index) != 0 {
        guard let literal = color(gradient.colorWords[index]) else { continue }
        gradient.colorWords[index] = Int(Int32(bitPattern: literal))
        gradient.colorRegister &= ~(1 << index)
      }
      mapped.gradient = gradient
    }
    if let shaderMatrixID, let matrix = shaderMatrix(shaderMatrixID) {
      (mapped.fixedShaderMatrix, mapped.shaderMatrixID) = (matrix, nil)
    }
    return mapped
  }

  /// A visitor over the value ids the paint's fields read, its shader matrix's operands included.
  func forEachReference(matrices: [Int: ParsedMatrixExpression], _ body: (Int) -> Void) {
    _ = mapReferences(
      float: { id in
        body(id)
        return nil
      },
      color: { id in
        body(id)
        return nil
      },
      shaderMatrix: { id in
        for word in matrices[id]?.words ?? [] {
          if let inputID = NativeSwiftFloatExpression.referenceID(word) { body(inputID) }
        }
        return nil
      })
  }

  /// The paint with each reference replaced by its value now, as AndroidX
  /// `PaintBundle.updateVariables` fixes a bundle (eea249910d72 PaintBundle.java:1521-1546). A NaN
  /// stays a reference: as a literal its bits would read as one.
  func fixed(
    values: [Int: Float], colors: [Int: UInt32], matrices: [Int: ParsedMatrixExpression]
  ) -> ParsedPaint {
    mapReferences(
      float: { id in
        let value = values[id] ?? 0
        return value.isNaN ? nil : value
      },
      color: { colors[$0] },
      shaderMatrix: { id in
        matrices[id].flatMap { NativeSwiftMatrixExpression.evaluate($0, values: values) }
      })
  }
}

/// A `PaintData` outside a function body as a resolution step: AndroidX `PaintBundle`'s
/// `updateVariables` then `apply` (eea249910d72 PaintBundle.java:1521-1546 and :198-204), so each
/// field it sets keeps the value its references had here.
struct ParsedPaintDataStep {
  /// Its index in the session's `positionedPaints`.
  let ordinal: Int
  /// The bundle's words, applied over the paint `previous` fixed.
  let words: [Int]
  /// The bundle's byte offset, for errors.
  let offset: Int
  /// The ordinal of the `PaintData` step before it; nil over the default paint.
  let previous: Int?
  /// The bundle applied to the default paint: the fields it sets, and so the ids it reads.
  let paint: ParsedPaint
}

/// A draw outside a function body as a resolution step: AndroidX applies it after the operations
/// before it in wire order (eea249910d72 CanvasLayout.java:214-229).
struct ParsedCanvasDraw {
  /// Its index in the session's `positionedDraws`.
  let ordinal: Int
  let node: ParsedNode
  /// Its index in `node.commands`.
  let command: Int
  /// The ordinal of the `PaintData` step whose paint it draws with; nil for the default paint.
  let paintData: Int?
}

/// Where a draw command reads values, so a reference added to a command is found in one place.
enum ParsedPaintInputSlot: CaseIterable {
  case geometry, paintScalars, paintColors, gradient, shaderMatrix, path, image, imageDescription
  case text, offscreenTarget
}

extension ParsedDrawCommand {
  /// A visitor over the value ids the command reads when it resolves, its paint's included.
  func forEachPaintInput(matrices: [Int: ParsedMatrixExpression], _ body: (Int) -> Void) {
    forEachDrawInput(body)
    paint.forEachReference(matrices: matrices, body)
  }

  /// A visitor over the value ids the command reads outside its paint, slot by slot.
  func forEachDrawInput(_ body: (Int) -> Void) {
    func words(_ floatWords: [UInt32]) {
      for floatWord in floatWords {
        if let inputID = NativeSwiftFloatExpression.referenceID(floatWord) { body(inputID) }
      }
    }
    func visit(_ match: Int) -> Bool {
      body(match)
      return false
    }
    for slot in ParsedPaintInputSlot.allCases {
      switch slot {
      case .geometry: words(self.words)
      case .paintScalars: if let alphaWord { words([alphaWord]) }
      // The paint's own references: `ParsedPaint.forEachReference`.
      case .paintColors, .gradient, .shaderMatrix: break
      case .path: _ = path?.references(where: visit)
      case .image:
        if let image { words(image.source + image.destination + [image.scaleFactor]) }
      case .imageDescription:
        if let image, image.contentDescriptionID != 0 { body(image.contentDescriptionID) }
      case .text: if let textID { body(textID) }
      case .offscreenTarget:
        guard let target = offscreenTarget else { continue }
        if target.bufferComponentID != NativeSwiftComponentOffscreenBuffer.activeComponent {
          body(target.bufferComponentID)
        }
        if let capturedID = target.capturedComponentID, capturedID > 0 { body(capturedID) }
      }
    }
  }
}
