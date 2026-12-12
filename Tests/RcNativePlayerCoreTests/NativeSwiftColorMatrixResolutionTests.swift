import Foundation
import Testing

@testable @_spi(Conformance) @_spi(RemoteComposeController) import RcNativePlayerCore

/// Kotlin and AndroidX colour, matrix and canvas-scope tests ported to the one-pass session.
@Suite struct NativeSwiftColorMatrixResolutionTests {
  private typealias Mode = NativeSwiftColorExpressionMode
  private typealias Channel = NativeSwiftColorAttributeType

  private static let opaqueBlack: UInt32 = 0xFF00_0000
  private static let opaqueWhite: UInt32 = 0xFFFF_FFFF
  /// A colour channel's full value, which AndroidX normalises by.
  private static let channelMaximum: Float = 255
  /// The colour ids the interpolation tests blend from and to.
  private static let (fromColorID, toColorID) = (7, 8)

  private static func hex(_ color: UInt32?) -> String {
    color.map { String($0, radix: 16) } ?? "nil"
  }

  /// `RcPlayerStateTest.colorExpressionsCoverInterpolationHsvArgbAndDynamicAlpha`.
  @Test func colourExpressionsInterpolateAndBuildFromChannels() throws {
    let alphaID = 20
    let (blendID, hsvID, argbID, argbByIDID) = (30, 31, 32, 33)
    /// HSV alpha is out of 255 and ARGB alpha out of 1024 (AndroidX `ColorExpression.java:453-475`).
    let (halfHSVAlpha, halfARGBAlpha) = (128, 512)
    /// The alpha F20 gives `idARGB`: 0x40 of 0xFF.
    let quarterAlpha: Float = 0.25
    /// `RcPlayerStateTest`'s channel inputs: HSV cyan, and an ARGB blue-violet.
    let (hue, saturation, brightness): (Float, Float, Float) = (0.5, 1, 1)
    let (red, green, blue): (Float, Float, Float) = (0.25, 0.5, 0.75)
    /// `RcPlayerStateTest`'s expected colours.
    let expected: [(colorID: Int, color: UInt32)] = [
      (blendID, 0xFFBA_BABA), (hsvID, 0x8000_FFFF), (argbID, 0x8040_80BF),
      (argbByIDID, 0x40FF_0000),
    ]
    let colors = try ResolutionTestDocument.dataOnlySession { document in
      document.colorConstant(Self.fromColorID, Self.opaqueBlack)
      document.colorConstant(Self.toColorID, Self.opaqueWhite)
      document.floatConstant(alphaID, quarterAlpha)
      document.colorInterpolation(
        into: blendID, from: Self.fromColorID, to: Self.toColorID, at: 0.5)
      document.colorFromChannels(
        hsvID, mode: Mode.hsv, alphaField: halfHSVAlpha, hue, saturation, brightness)
      document.colorFromChannels(
        argbID, mode: Mode.argb, alphaField: halfARGBAlpha, red, green, blue)
      document.colorFromChannels(argbByIDID, mode: Mode.idARGB, alphaField: alphaID, 1, 0, 0)
    }.probeValues(timeSeconds: 0).colors

    for (colorID, color) in expected {
      #expect(colors[colorID] == color, "C\(colorID): \(Self.hex(colors[colorID]))")
    }
  }

  /// AndroidX `Utils.interpolateColor` truncates each channel (`RcValueOrderReferenceTest`):
  /// half-alpha black to white at 0.25 is 0x9F878787.
  @Test func aColourInterpolationTruncatesEachChannel() throws {
    let blendID = 30
    let halfAlphaBlack: UInt32 = 0x8000_0000
    /// `RcValueOrderReferenceTest`'s expected colour.
    let truncatedBlend: UInt32 = 0x9F87_8787
    let colors = try ResolutionTestDocument.dataOnlySession { document in
      document.colorConstant(Self.fromColorID, halfAlphaBlack)
      document.colorConstant(Self.toColorID, Self.opaqueWhite)
      document.colorInterpolation(
        into: blendID, from: Self.fromColorID, to: Self.toColorID, at: 0.25)
    }.probeValues(timeSeconds: 0).colors

    #expect(colors[blendID] == truncatedBlend, "\(Self.hex(colors[blendID]))")
  }

  /// `RcPlayerStateTest.colorAttributesMatchAndroidXNormalizedComponents`: every channel of
  /// 0x804080C0, normalised.
  @Test func colourAttributesReadEveryNormalisedChannel() throws {
    let colorID = 7
    let firstAttributeID = 20
    let (alpha, red, green, blue): (Float, Float, Float, Float) = (0x80, 0x40, 0x80, 0xC0)
    let color: UInt32 = 0x8040_80C0
    /// `RcPlayerStateTest`'s hue: blue is the largest channel, so 4 + (red - green) / range, sixths.
    let kotlinHue: Float = 7 / 12
    let tolerance: Float = 0.000_001
    let expected: [(type: Int, normalised: Float)] = [
      (Channel.hue, kotlinHue), (Channel.saturation, (blue - red) / blue),
      (Channel.brightness, blue / Self.channelMaximum), (Channel.red, red / Self.channelMaximum),
      (Channel.green, green / Self.channelMaximum), (Channel.blue, blue / Self.channelMaximum),
      (Channel.alpha, alpha / Self.channelMaximum),
    ]
    let values = try ResolutionTestDocument.dataOnlySession { document in
      document.colorConstant(colorID, color)
      for (type, _) in expected {
        document.colorAttribute(firstAttributeID + type, of: colorID, type)
      }
    }.probeValues(timeSeconds: 0)

    for (type, normalised) in expected {
      let resolved = values.floats[firstAttributeID + type] ?? .nan
      #expect(
        abs(resolved - normalised) <= tolerance,
        "type \(type): Kotlin \(normalised); Swift \(resolved)")
    }
  }

  /// `RcPlayerStateTest.replaysColorAttributesAfterTheColorExpressionsTheyRead`: C30 interpolates
  /// black and white at 0.5, F31 is its brightness.
  @Test func aColourAttributeReadsTheColourExpressionBeforeIt() throws {
    let (blendID, brightnessID) = (30, 31)
    /// C30 is 0xFFBABABA, as `colourExpressionsInterpolateAndBuildFromChannels` pins.
    let blendChannel: Float = 0xBA
    let values = try ResolutionTestDocument.dataOnlySession { document in
      document.colorConstant(Self.fromColorID, Self.opaqueBlack)
      document.colorConstant(Self.toColorID, Self.opaqueWhite)
      document.colorInterpolation(
        into: blendID, from: Self.fromColorID, to: Self.toColorID, at: 0.5)
      document.colorAttribute(brightnessID, of: blendID, Channel.brightness)
    }.probeValues(timeSeconds: 0)

    let brightness = values.floats[brightnessID]
    #expect(brightness == blendChannel / Self.channelMaximum, "\(brightness as Any)")
  }

  /// `RcPlayerStateTest.replaysTheValuesACanvasOperationsBlockPublishesForItsLaterSiblings`: C7's
  /// alpha, read inside the block, reaches a later canvas.
  @Test func aCanvasOperationsBlockPublishesValuesForLaterSiblings() throws {
    let (colorID, alphaID, alphaCopyID) = (7, 30, 31)
    let (outerContentID, canvasID, canvasContentID) = (2, 3, 4)
    let alphaByte: Float = 0x80
    let halfAlphaWhite: UInt32 = 0x80FF_FFFF
    let session = try ResolutionTestDocument.session { document in
      document.colorConstant(colorID, halfAlphaWhite)
      document.root { root in
        root.content(componentID: outerContentID) { content in
          content.canvasOperations { $0.colorAttribute(alphaID, of: colorID, Channel.alpha) }
          content.floatExpression(alphaCopyID, [.variable(alphaID)])
          content.canvas(componentID: canvasID) { canvas in
            canvas.content(componentID: canvasContentID) { $0.drawRect(widthFrom: alphaCopyID) }
          }
        }
      }
    }

    let widths = try session.snapshot(timeSeconds: 0).drawnWidths
    #expect(widths == [alphaByte / Self.channelMaximum], "\(widths)")
  }

  /// `RcPlayerStateTest.evaluatesAndroidXMatrixVectorMath`: translate (2, 3) applied to (4, 5).
  @Test func matrixVectorMathTransformsItsInputs() throws {
    let (matrixID, outputIDs) = (20, [30, 31])
    let (translation, input): ([Float], [Float]) = ([2, 3], [4, 5])
    let translate: [Float] = [
      1, 0, 0, translation[0],
      0, 1, 0, translation[1],
      0, 0, 1, 0,
      0, 0, 0, 1,
    ]
    let values = try ResolutionTestDocument.sessionWithEmptyRoot { document in
      document.matrixConstant(matrixID, translate)
      document.multiply(matrixID, by: input, into: outputIDs)
    }.probeValues(timeSeconds: 0)

    let output = outputIDs.map { values.floats[$0] ?? .nan }
    #expect(output == zip(input, translation).map { $0 + $1 }, "\(output)")
  }

  /// `RcPlayerStateTest.matrixExpressionResolvesVariablesBeforeVectorMath`: a translate by
  /// ([12] = 6, 7), then (1, 2) through it.
  @Test func aMatrixExpressionReadsVariablesBeforeVectorMath() throws {
    let (translateXID, matrixID, outputIDs) = (12, 20, [30, 31])
    let (translation, input): ([Float], [Float]) = ([6, 7], [1, 2])
    let values = try ResolutionTestDocument.sessionWithEmptyRoot { document in
      document.floatConstant(translateXID, translation[0])
      document.matrixTranslate(matrixID, x: .variable(translateXID), y: .literal(translation[1]))
      document.multiply(matrixID, by: input, into: outputIDs)
    }.probeValues(timeSeconds: 0)

    let output = outputIDs.map { values.floats[$0] ?? .nan }
    #expect(output == zip(input, translation).map { $0 + $1 }, "\(output)")
  }

  /// A still document settles even when a value read before its write holds a NaN: the identity
  /// times (inf), padded with zeros, gives 0 * inf = NaN in its second row (IEEE 754), and a NaN
  /// that stays put has not moved, so the frame is reused.
  @Test func aNaNReadBeforeItsWriteLetsAStillDocumentReuseItsFrame() throws {
    let matrixID = 20
    let firstOutputID = matrixID + 1
    let secondOutputID = matrixID + 2
    let readerID = secondOutputID + 1
    let identity: [Float] = [
      1, 0, 0, 0,
      0, 1, 0, 0,
      0, 0, 1, 0,
      0, 0, 0, 1,
    ]
    let session = try ResolutionTestDocument.sessionWithEmptyRoot { document in
      document.floatExpression(readerID, [.variable(secondOutputID)])
      document.matrixConstant(matrixID, identity)
      document.multiply(matrixID, by: [.infinity], into: [firstOutputID, secondOutputID])
    }
    let instants: [TimeInterval] = [0, 1, 2]

    for seconds in instants { _ = try session.snapshot(timeSeconds: seconds) }

    #expect(session.currentValues().floats[secondOutputID]?.isNaN == true)
    let nextInstant = try #require(instants.last) + 1
    #expect(session.canReuseStaticSnapshot(timeSeconds: nextInstant, wallClock: nil))
  }
}

extension Writer {
  /// `ColorExpression` from three channels, `alphaField` in the mode word's high half.
  fileprivate func colorFromChannels(
    _ outputID: Int, mode: Int, alphaField: Int, _ first: Float, _ second: Float, _ third: Float
  ) {
    u8(NativeSwiftWireOpcode.colorExpressions).int(outputID).int((alphaField << 16) | mode)
      .float(first).float(second).float(third)
  }

  /// `ColorAttribute`: channel `type` (`NativeSwiftColorAttributeType`) of the colour at `colorID`.
  func colorAttribute(_ outputID: Int, of colorID: Int, _ type: Int) {
    u8(NativeSwiftWireOpcode.attributeColor).int(outputID).int(colorID).u16(type)
  }

  /// A 4x4 `MatrixConstant`, row major.
  fileprivate func matrixConstant(_ matrixID: Int, _ entries: [Float]) {
    let matrixType = 0
    u8(NativeSwiftWireOpcode.matrixConstant).int(matrixID).int(matrixType).int(entries.count)
    for entry in entries { float(entry) }
  }

  /// A `MatrixExpression` translating by (`x`, `y`).
  func matrixTranslate(_ matrixID: Int, x: FloatWord, y: FloatWord) {
    let matrixType = 0
    let words = [
      x.wireWord, y.wireWord, Writer.matrixOperator(NativeSwiftMatrixOperator.translate2),
    ]
    u8(NativeSwiftWireOpcode.matrixExpression).int(matrixID).int(matrixType).int(words.count)
    for channelWord in words { int(channelWord) }
  }

  /// `MatrixVectorMath` multiply: type, matrix, the outputs, then the inputs, each counted
  /// (AndroidX `MatrixVectorMath.java:156-173`).
  func multiply(_ matrixID: Int, by input: [Float], into outputIDs: [Int]) {
    u8(NativeSwiftWireOpcode.matrixVectorMath).u16(NativeSwiftMatrixVectorMathType.multiply)
      .int(matrixID).int(outputIDs.count)
    for outputID in outputIDs { int(outputID) }
    int(input.count)
    for component in input { float(component) }
  }
}
