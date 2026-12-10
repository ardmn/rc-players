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
  /// Applies one `PaintData` bundle's words, read at byte `offset`, to `paint`.
  static func apply(bundle words: [Int], to paint: inout ParsedPaint, offset: Int) throws {
    var index = 0
    while index < words.count {
      let command = words[index]
      index += 1
      let encodedCommand = UInt32(bitPattern: Int32(command))
      let type = Int(encodedCommand & 0xffff)
      let highBits = Int(encodedCommand >> 16)
      let argumentCount: Int
      if type == NativeSwiftPaintCommand.gradient {
        guard index < words.count else {
          throw NativeSwiftCoreError.malformed(offset: offset, reason: "Truncated paint gradient")
        }
        let colorCount = words[index] & 0xff
        guard (1...255).contains(colorCount), index + 1 + colorCount < words.count else {
          throw NativeSwiftCoreError.malformed(offset: offset, reason: "Invalid paint gradient")
        }
        let stopCount = words[index + 1 + colorCount]
        guard stopCount == 0 || stopCount == colorCount else {
          throw NativeSwiftCoreError.malformed(
            offset: offset, reason: "Invalid paint gradient stops")
        }
        argumentCount =
          1 + colorCount + 1 + stopCount
          + (highBits == NativeSwiftPaintGradientKind.linear
            ? 5
            : (highBits == NativeSwiftPaintGradientKind.radial ? 4 : 2))
      } else {
        switch type {
        case NativeSwiftPaintCommand.textSize, NativeSwiftPaintCommand.color,
          NativeSwiftPaintCommand.strokeWidth, NativeSwiftPaintCommand.shader,
          NativeSwiftPaintCommand.alpha, NativeSwiftPaintCommand.colorFilter,
          NativeSwiftPaintCommand.typeface, NativeSwiftPaintCommand.colorID,
          NativeSwiftPaintCommand.colorFilterID, NativeSwiftPaintCommand.shaderMatrix,
          NativeSwiftPaintCommand.strokeMiter, NativeSwiftPaintCommand.fallbackTypeface:
          argumentCount = 1
        case NativeSwiftPaintCommand.texture: argumentCount = 3
        case NativeSwiftPaintCommand.strokeCap, NativeSwiftPaintCommand.style,
          NativeSwiftPaintCommand.imageFilterQuality, NativeSwiftPaintCommand.antiAlias,
          NativeSwiftPaintCommand.strokeJoin, NativeSwiftPaintCommand.filterBitmap,
          NativeSwiftPaintCommand.blendMode, NativeSwiftPaintCommand.clearColorFilter:
          argumentCount = 0
        case NativeSwiftPaintCommand.fontAxis: argumentCount = highBits * 2
        case NativeSwiftPaintCommand.pathEffect: argumentCount = highBits
        default:
          throw NativeSwiftCoreError.unsupported(
            opcode: NativeSwiftWireOpcode.paintValues, offset: offset,
            reason: "paint command \(type)")
        }
      }
      guard index + argumentCount <= words.count else {
        throw NativeSwiftCoreError.malformed(offset: offset, reason: "Truncated paint")
      }
      switch type {
      case NativeSwiftPaintCommand.textSize:
        paint.textSize = UInt32(bitPattern: Int32(words[index]))
      case NativeSwiftPaintCommand.color:
        paint.colorARGB = UInt32(bitPattern: Int32(words[index]))
        paint.colorID = nil
      case NativeSwiftPaintCommand.strokeWidth:
        paint.strokeWidth = UInt32(bitPattern: Int32(words[index]))
      case NativeSwiftPaintCommand.strokeCap:
        paint.strokeCap = NativeSwiftStrokeCap(wireValue: highBits)
      case NativeSwiftPaintCommand.style:
        paint.isStroke = highBits == NativeSwiftPaintStyle.stroke
      case NativeSwiftPaintCommand.alpha:
        paint.alpha = UInt32(bitPattern: Int32(words[index]))
      case NativeSwiftPaintCommand.strokeJoin:
        paint.strokeJoin = NativeSwiftStrokeJoin(wireValue: highBits)
      case NativeSwiftPaintCommand.blendMode:
        paint.blendMode = NativeSwiftPaintBlendMode(wireValue: highBits)
      case NativeSwiftPaintCommand.imageFilterQuality:
        // Image filter quality: 0 none, 1 low, 2 medium, 3 high. Anything else is the reference's
        // low fallback.
        paint.filterQuality =
          (NativeSwiftPaintFilterQuality.none...NativeSwiftPaintFilterQuality.high).contains(
            highBits)
          ? highBits : NativeSwiftPaintFilterQuality.low
      case NativeSwiftPaintCommand.filterBitmap:
        // The legacy filter-bitmap flag: non-zero asks for filtering, which is low quality.
        paint.filterQuality =
          highBits != 0 ? NativeSwiftPaintFilterQuality.low : NativeSwiftPaintFilterQuality.none
      case NativeSwiftPaintCommand.colorID:
        paint.colorID = words[index]
      case NativeSwiftPaintCommand.colorFilter:
        paint.colorFilterARGB = UInt32(bitPattern: Int32(words[index]))
        paint.colorFilterID = nil
        paint.colorFilterMode = NativeSwiftPaintBlendMode(wireValue: highBits)
        paint.colorFilterOffset = offset
      case NativeSwiftPaintCommand.colorFilterID:
        paint.colorFilterID = words[index]
        paint.colorFilterARGB = nil
        paint.colorFilterMode = NativeSwiftPaintBlendMode(wireValue: highBits)
        paint.colorFilterOffset = offset
      case NativeSwiftPaintCommand.clearColorFilter:
        paint.colorFilterARGB = nil
        paint.colorFilterID = nil
        paint.colorFilterMode = nil
      case NativeSwiftPaintCommand.texture:
        // A texture shader replaces whatever shader the paint carried, exactly as setting a
        // gradient does; both fields used to persist together, and the renderer's texture branch
        // then drew the texture a second time where the document asked for a gradient scrim.
        paint.textureImageID = words[index]
        paint.textureTileModeX = words[index + 1] & 0xf
        paint.textureTileModeY = (words[index + 1] >> 16) & 0xf
        paint.gradient = nil
      case NativeSwiftPaintCommand.shaderMatrix:
        // The local matrix of the shader currently installed: a NaN-encoded MatrixAccess id, or 0
        // to clear it.
        paint.shaderMatrixID = NativeSwiftMatrixExpression.referenceID(
          word: UInt32(bitPattern: Int32(words[index])))
        paint.fixedShaderMatrix = nil
      case NativeSwiftPaintCommand.gradient:
        // Layout, matching the reference player: a meta word carrying the colour count and the
        // colour-ID register, that many colour words, a stop count, that many stop words, and then
        // the coordinates the gradient kind calls for — linear four and a tile mode, radial three
        // and a tile mode, sweep two and none. The bounds were checked when `argumentCount` was
        // computed above.
        let meta = words[index]
        let colorCount = meta & 0xff
        let stopCount = words[index + 1 + colorCount]
        let coordinateStart = index + 2 + colorCount + stopCount
        let coordinateCount =
          highBits == NativeSwiftPaintGradientKind.linear
          ? 4
          : (highBits == NativeSwiftPaintGradientKind.radial ? 3 : 2)
        let floatWord = { (position: Int) in UInt32(bitPattern: Int32(words[position])) }
        paint.gradient = ParsedGradient(
          kind: highBits,
          colorWords: Array(words[(index + 1)..<(index + 1 + colorCount)]),
          colorRegister: (meta >> 16) & 0xffff,
          stopWords: (0..<stopCount).map { floatWord(index + 2 + colorCount + $0) },
          coordinateWords: (0..<coordinateCount).map { floatWord(coordinateStart + $0) },
          // Only linear and radial reserve a tile-mode word in `argumentCount`; an unknown kind is
          // sized like a sweep, so reading one past its coordinates would index past the words.
          tileMode:
            highBits == NativeSwiftPaintGradientKind.linear
            || highBits == NativeSwiftPaintGradientKind.radial
            ? words[coordinateStart + coordinateCount] : 0)
        paint.textureImageID = nil
        paint.textureTileModeX = 0
        paint.textureTileModeY = 0
      default: break
      }
      index += argumentCount
    }
  }

  /// The paint with each reference handed to `float`, `color` or `shaderMatrix`, which return the
  /// literal to fix it to, or nil to keep it. The one list of paint fields that hold references.
  func mapReferences(
    float: (_ id: Int) -> Float?, color: (_ id: Int) -> UInt32?,
    shaderMatrix: (_ id: Int) -> [Float]?
  ) -> ParsedPaint {
    func fixed(_ floatWord: UInt32) -> UInt32 {
      NativeSwiftFloatExpression.referenceID(floatWord).flatMap(float)?.bitPattern ?? floatWord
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

  /// A visitor over the value ids the paint's fields read; a shader matrix is its own id.
  func forEachReference(_ body: (Int) -> Void) {
    _ = mapReferences(
      float: { valueID in
        body(valueID)
        return nil
      },
      color: { colorID in
        body(colorID)
        return nil
      },
      shaderMatrix: { matrixID in
        body(matrixID)
        return nil
      })
  }

  /// The paint with each reference replaced by its value now, as AndroidX
  /// `PaintBundle.updateVariables` fixes a bundle (eea249910d72 PaintBundle.java:1521-1546). A NaN
  /// stays a reference: as a literal its bits would read as one. `matrices` holds 4x4 values.
  func fixed(
    values: [Int: Float], colors: [Int: UInt32], matrices: [Int: [Float]]
  ) -> ParsedPaint {
    mapReferences(
      float: { valueID in
        let floatValue = values[valueID] ?? 0
        return floatValue.isNaN ? nil : floatValue
      },
      color: { colors[$0] },
      shaderMatrix: { matrices[$0].map(NativeSwiftMatrixExpression.collapsedTo3x3) })
  }
}

/// Where a draw command reads values, so a reference added to a command is found in one place.
enum ParsedPaintInputSlot: CaseIterable {
  case geometry, paintScalars, paintColors, gradient, shaderMatrix, path, image, imageDescription
  case text, offscreenTarget
}

extension ParsedDrawCommand {
  /// A visitor over the value ids the command reads when it resolves, its paint's included.
  func forEachPaintInput(_ body: (Int) -> Void) {
    forEachDrawInput(body)
    paint.forEachReference(body)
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
