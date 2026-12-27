#if canImport(UIKit)
  import Foundation
  import RcNativePlayerTestDocuments
  import Testing
  import UIKit

  @_spi(RemoteComposeController) @testable import RcNativePlayerCore
  @_spi(RemoteComposeController) @testable import RcNativePlayerUIKit

  // AndroidX at 81a15b38f0c7 sets a text's whole colour, alpha included, on the paint:
  // CoreText.java:530, TextLayout.java:343, AndroidPaintContext.java:1253.

  // MARK: - Input space

  /// The operations that show a text.
  enum AlphaTextOperation: CaseIterable, CustomTestStringConvertible {
    case textLayout, coreText, styledCoreText, autosizeCoreText

    var testDescription: String {
      switch self {
      case .textLayout: "TextLayout"
      case .coreText: "CoreText"
      case .styledCoreText: "CoreText coloured by its TextStyle"
      case .autosizeCoreText: "CoreText autosize"
      }
    }
  }

  /// Where a text's colour comes from.
  enum AlphaColorSource: CaseIterable, CustomTestStringConvertible {
    case literal, constantID, lightThemeID, darkThemeID, expressionID, hostNamedID

    var testDescription: String {
      switch self {
      case .literal: "a literal"
      case .constantID: "a constant's id"
      case .lightThemeID: "a theme pair's id, in light"
      case .darkThemeID: "a theme pair's id, in dark"
      case .expressionID: "an expression's id"
      case .hostNamedID: "the id of a colour the host sets"
      }
    }
  }

  /// A 32-bit ARGB colour as the wire holds it.
  struct WireColor: Hashable, CustomTestStringConvertible {
    let argb: UInt32

    static let opaqueBlack = WireColor(argb: 0xFF00_0000)
    /// The bit each channel of `0xAARRGGBB` starts at.
    private static let blueShift = 0
    private static let greenShift = blueShift + UInt8.bitWidth
    private static let redShift = greenShift + UInt8.bitWidth
    private static let alphaShift = redShift + UInt8.bitWidth
    private static let withoutAlpha: UInt32 = (1 << alphaShift) - 1
    /// Three different channels, so a swapped or lost one shows.
    static let opaqueSlateBlue = WireColor(argb: 0xFF33_6699)

    /// Nothing, the smallest step, 30 %, half and full.
    static let testedAlphas: [UInt8] = [0x00, 0x01, 0x4D, 0x80, 0xFF]
    /// Every tested alpha of one colour, `00RRGGBB` included, and the all-zero word.
    static let tested =
      testedAlphas.map { opaqueSlateBlue.withAlpha($0) } + [opaqueBlack.withAlpha(0)]

    /// Red, green, blue and alpha, in 0...1.
    var channels: [CGFloat] {
      [Self.redShift, Self.greenShift, Self.blueShift, Self.alphaShift].map { shift in
        CGFloat(UInt8(truncatingIfNeeded: argb >> shift)) / CGFloat(UInt8.max)
      }
    }
    var wireWord: Int { Int(Int32(bitPattern: argb)) }
    var testDescription: String {
      let digits = String(argb, radix: 16, uppercase: true)
      return String(repeating: "0", count: 8 - digits.count) + digits
    }

    func withAlpha(_ alpha: UInt8) -> WireColor {
      WireColor(argb: argb & Self.withoutAlpha | UInt32(alpha) << Self.alphaShift)
    }
  }

  /// One text operation, colour source and colour.
  struct TextAlphaCell: CustomTestStringConvertible {
    let operation: AlphaTextOperation
    let source: AlphaColorSource
    let color: WireColor

    static let all = AlphaTextOperation.allCases.flatMap { operation in
      AlphaColorSource.allCases.flatMap { source in
        WireColor.tested.map { TextAlphaCell(operation: operation, source: source, color: $0) }
      }
    }

    var testDescription: String {
      "\(color.testDescription) from \(source.testDescription), \(operation.testDescription)"
    }
  }

  // MARK: - Documents

  /// What surrounds the text.
  private enum TextSurroundings {
    case nothing
    case graphicsLayer(alpha: Float)
    /// Opaque yellow behind the text.
    case yellowBackground
    /// The text leaves through a function that draws it into a bitmap, then draws the bitmap.
    case offscreenTargetWhileLeaving
  }

  /// A document that holds one text, as large as the document.
  private struct TextAlphaDocument {
    static let size = CGSize(width: 200, height: 100)
    static let sample = "HI"
    static let hostColorName = "tint"
    static let hostAlphaName = "opacity"
    static let hostVisibilityName = "shown"
    static let leavingDuration: TimeInterval = 0.3
    private static let millisecondsPerSecond: TimeInterval = 1_000

    private static let textID = 20
    private static let stringID = 60
    private static let styleID = 61
    private static let colorID = 62
    private static let alphaID = 63
    private static let visibilityID = 64
    private static let bitmapID = 65
    private static let functionID = 66
    private static let functionArgumentIDs = 500...505
    private static let animationSpecID = 1
    /// Large enough that a stem of the sample covers whole pixels at one pixel per point.
    static let fontSize: Float = 60
    private static let minimumAutosizeFontSize: Float = 10
    private static let oneLine = 1
    private static let noFamily = -1
    /// `TextLayout.FLAG_IS_DYNAMIC_COLOR` (TextLayout.java:65).
    private static let colorIsAnIDFlag = 1

    /// `TextStyle` parameters (TextStyle.java:50-51, 69, 72-73).
    private enum StyleParameter {
      static let color = 3
      static let colorID = 4
      static let autosize = 22
      static let minimumFontSize = 25
      static let maximumFontSize = 26
    }

    let operation: AlphaTextOperation
    let source: AlphaColorSource
    /// The colour of the text, or nil to write none.
    var color: WireColor?
    /// The colour a theme pair holds for the mode `source` does not name.
    var otherThemeColor = WireColor.opaqueBlack
    var surroundings = TextSurroundings.nothing

    var encoded: Data {
      typealias Op = NativeSwiftWireOpcode
      let wire = NativeTestWire()
      writeHeader(wire)
      wire.u8(Op.dataText).int(Self.stringID).utf8(Self.sample)
      if let color { writeColorDefinition(wire, color) }
      if case .offscreenTargetWhileLeaving = surroundings { writeLeavingFunction(wire) }
      if operation == .styledCoreText {
        let styleParameters = colorParameters
        wire.u8(Op.textStyle).u16(styleParameters.count + 1)
        wire.u8(NativeSwiftTextProperty.componentID).int(Self.styleID)
        for write in styleParameters { write(wire) }
      }
      wire.beginRoot()
      writeText(wire)
      for opcode in [Op.modifierWidth, Op.modifierHeight] {
        let side = opcode == Op.modifierWidth ? Self.size.width : Self.size.height
        wire.u8(opcode).int(NativeSwiftDimensionType.exact).float(Float(side))
      }
      writeSurroundings(wire)
      // Closes the text and the root.
      wire.end(2)
      return wire.data
    }

    /// Version 1.1.0: `TextLayout` reads a colour id from that version on (TextLayout.java:133).
    private func writeHeader(_ wire: NativeTestWire) {
      let (major, minor, patch) = (1, 1, 0)
      let noCapabilities = [0, 0]
      wire.u8(NativeSwiftWireOpcode.header)
      for headerWord in [major, minor, patch, Int(Self.size.width), Int(Self.size.height)]
        + noCapabilities
      {
        wire.int(headerWord)
      }
    }

    private func writeColorDefinition(_ wire: NativeTestWire, _ color: WireColor) {
      typealias Op = NativeSwiftWireOpcode
      switch source {
      case .literal:
        break
      case .constantID:
        wire.u8(Op.colorConstant).int(Self.colorID).int(color.wireWord)
      case .hostNamedID:
        wire.u8(Op.colorConstant).int(Self.colorID).int(color.wireWord)
          .named(Self.colorID, NativeTestWire.NamedType.color, Self.hostColorName)
      case .lightThemeID, .darkThemeID:
        let isLight = source == .lightThemeID
        let (noGroup, noIndex) = (0, 0)
        wire.u8(Op.colorTheme).int(Self.colorID).int(noGroup).u16(noIndex).u16(noIndex)
          .int((isLight ? color : otherThemeColor).wireWord)
          .int((isLight ? otherThemeColor : color).wireWord)
      case .expressionID:
        let channels = color.channels.map { Float($0) }
        wire.u8(Op.dataFloat).int(Self.alphaID).float(channels[3])
          .named(Self.alphaID, NativeTestWire.NamedType.float, Self.hostAlphaName)
        wire.u8(Op.colorExpressions).int(Self.colorID)
          .int(Self.alphaID << NativeTestWire.highHalfShift | NativeSwiftColorExpressionMode.idARGB)
        for channel in channels.prefix(3) { wire.float(channel) }
      }
    }

    private func writeText(_ wire: NativeTestWire) {
      if operation == .textLayout {
        let flags = source == .literal ? 0 : Self.colorIsAnIDFlag
        wire.u8(NativeSwiftWireOpcode.layoutText).int(Self.textID)
          .int(NativeTestWire.noAnimationID).int(Self.stringID)
          .int(source == .literal ? (color ?? .opaqueBlack).wireWord : Self.colorID)
          .float(Self.fontSize).int(NativeSwiftFontStyle.normal)
          .float(NativeSwiftTextSnapshot.normalWeight).int(Self.noFamily)
          .int(
            flags << NativeSwiftTextAlignment.flagsShift | NativeSwiftTextAlignment.left.rawValue
          )
          .int(NativeSwiftTextOverflow.clip).int(Self.oneLine)
      } else {
        let parameters = coreTextParameters
        wire.u8(NativeSwiftWireOpcode.coreText).int(Self.stringID).u16(parameters.count)
        for write in parameters { write(wire) }
      }
    }

    private typealias ParameterWriter = (NativeTestWire) -> Void

    private var coreTextParameters: [ParameterWriter] {
      let identityAndSize: [ParameterWriter] = [
        { $0.u8(NativeSwiftTextProperty.componentID).int(Self.textID) },
        { $0.u8(NativeSwiftTextProperty.fontSize).float(Self.fontSize) },
      ]
      let isTrue = 1
      switch operation {
      case .textLayout, .coreText:
        return identityAndSize + colorParameters
      case .styledCoreText:
        return identityAndSize + [
          { $0.u8(NativeSwiftTextProperty.textStyleID).int(Self.styleID) }
        ]
      case .autosizeCoreText:
        return identityAndSize + colorParameters + [
          { $0.u8(StyleParameter.autosize).u8(isTrue) },
          { $0.u8(StyleParameter.minimumFontSize).float(Self.minimumAutosizeFontSize) },
          { $0.u8(StyleParameter.maximumFontSize).float(Self.fontSize) },
        ]
      }
    }

    /// The colour of a `CoreText` or a `TextStyle`; empty when the document writes none.
    private var colorParameters: [ParameterWriter] {
      guard let color else { return [] }
      return source == .literal
        ? [{ $0.u8(StyleParameter.color).int(color.wireWord) }]
        : [{ $0.u8(StyleParameter.colorID).int(Self.colorID) }]
    }

    private func writeSurroundings(_ wire: NativeTestWire) {
      typealias Op = NativeSwiftWireOpcode
      switch surroundings {
      case .nothing:
        break
      case .graphicsLayer(let alpha):
        let attributeCount = 1
        // `GraphicsLayerModifierOperation`: an attribute's id with its type from this bit up.
        let typeShift = 10
        let floatType = 1
        wire.u8(Op.modifierGraphicsLayer).int(attributeCount)
          .int(NativeSwiftGraphicsLayerAttribute.alpha | floatType << typeShift).float(alpha)
      case .yellowBackground:
        // Flags, colour id and two reserved words, then red, green, blue and alpha.
        wire.u8(Op.modifierBackground)
        for unusedWord in [0, 0, 0, 0] { wire.int(unusedWord) }
        for channel: Float in [1, 1, 0, 1] { wire.float(channel) }
        wire.int(NativeSwiftBackgroundShape.rectangle)
      case .offscreenTargetWhileLeaving:
        let easing = Int(NativeSwiftFloatEasingType.cubicLinear.rawValue)
        let milliseconds = Float(Self.leavingDuration * Self.millisecondsPerSecond)
        wire.u8(Op.modifierVisibility).int(Self.visibilityID)
        wire.u8(Op.animationSpec).int(Self.animationSpecID)
        // The motion, then the visibility change.
        for _ in 0..<2 { wire.float(milliseconds).int(easing) }
        // Entering and leaving: the kind of each, then the function of each.
        for _ in 0..<2 { wire.int(NativeSwiftLayoutAnimation.custom) }
        for _ in 0..<2 { wire.int(Self.functionID) }
      }
    }

    /// The visibility the host sets, a component buffer, and the function that draws the leaving
    /// text into the buffer and the buffer where the text is.
    private func writeLeavingFunction(_ wire: NativeTestWire) {
      typealias Op = NativeSwiftWireOpcode
      let (placeholderSide, emptyPayload, transparent) = (1, 0, 0)
      let (theCanvas, eraseMode) = (0, 0)
      wire.u8(Op.dataInt).int(Self.visibilityID).int(NativeSwiftVisibility.visible)
        .named(Self.visibilityID, NativeTestWire.NamedType.int, Self.hostVisibilityName)
      wire.u8(Op.dataBitmap).int(Self.bitmapID)
        .int(NativeSwiftBitmapType.raw8888 << NativeTestWire.highHalfShift | placeholderSide)
        .int(
          NativeSwiftBitmapEncoding.componentOffscreenBuffer << NativeTestWire.highHalfShift
            | placeholderSide
        )
        .int(emptyPayload)
      wire.u8(Op.functionDefine).int(Self.functionID).int(Self.functionArgumentIDs.count)
      for argumentID in Self.functionArgumentIDs { wire.int(argumentID) }
      wire.u8(Op.drawToBitmap).int(Self.bitmapID).int(eraseMode).int(transparent)
      wire.u8(Op.drawContent)
      wire.u8(Op.drawToBitmap).int(theCanvas).int(eraseMode).int(transparent)
      wire.u8(Op.drawBitmap).int(Self.bitmapID)
      for edge in [0, 0, Self.size.width, Self.size.height] { wire.float(Float(edge)) }
      wire.int(NativeTestWire.noContentDescriptionID)
      wire.end()
    }
  }

  // MARK: - Player

  extension UIView {
    fileprivate var selfAndDescendants: [UIView] {
      [self] + subviews.flatMap(\.selfAndDescendants)
    }

    /// The label that shows the sample text.
    fileprivate func sampleLabel() throws -> UILabel {
      try #require(
        selfAndDescendants.lazy.compactMap { $0 as? UILabel }
          .first { $0.text == TextAlphaDocument.sample },
        "no label shows the text")
    }
  }

  /// A document in the UIKit component views; the test sets its values, theme and time.
  @MainActor private final class TextAlphaPlayer {
    private static let openingTime: TimeInterval = 1

    let view: NativeComponentView
    private let session: NativeSwiftDocumentSession

    init(_ document: TextAlphaDocument) throws {
      session = try NativeSwiftDocumentSession.open(data: document.encoded)
      if document.source == .lightThemeID { session.setRequestedTheme(NativeSwiftTheme.light) }
      if document.source == .darkThemeID { session.setRequestedTheme(NativeSwiftTheme.dark) }
      let snapshot = try session.snapshot(timeSeconds: Self.openingTime)
      view = NativeComponentView(
        node: NativeNode(swiftSnapshot: snapshot.root, densityBehavior: snapshot.densityBehavior),
        images: [:], fontNames: [:], offscreenTargets: NativeOffscreenTargets(),
        customComponents: RemoteComposeNativeCustomComponentRegistry(),
        onGesture: { _, _, _ in }, onCustomReturn: { _, _, _ in })
      view.frame = CGRect(origin: .zero, size: TextAlphaDocument.size)
      view.layoutIfNeeded()
    }

    /// Changes the colour through the value `source` lets the host write.
    func setColor(_ color: WireColor, through source: AlphaColorSource) throws {
      if source == .expressionID {
        let alpha = Float(color.channels[3])
        try #require(session.setFloat(alpha, for: TextAlphaDocument.hostAlphaName))
      } else {
        try #require(session.setColor(color.argb, for: TextAlphaDocument.hostColorName))
      }
      try showFrame()
    }

    func setTheme(_ theme: Int) throws {
      session.setRequestedTheme(theme)
      try showFrame()
    }

    /// Hides the text and stops halfway through its exit.
    func leaveHalfway() throws {
      try #require(
        session.setInteger(
          NativeSwiftVisibility.gone, for: TextAlphaDocument.hostVisibilityName))
      try showFrame()
      try showFrame(after: TextAlphaDocument.leavingDuration / 2)
    }

    private func showFrame(after elapsed: TimeInterval = 0) throws {
      let snapshot = try session.snapshot(timeSeconds: Self.openingTime + elapsed)
      let node = NativeNode(
        swiftSnapshot: snapshot.root, densityBehavior: snapshot.densityBehavior)
      try #require(view.update(node: node, images: [:], fontNames: [:]))
      view.layoutIfNeeded()
    }

    func pixelsOnWhite() throws -> DrawnPixels { try DrawnPixels(onWhite: view) }
  }

  /// The colour channels of an opaque image.
  private struct DrawnPixels {
    private static let channelCount = 4
    private let reds: [UInt8]
    private let blues: [UInt8]

    /// The view on white, one pixel per point.
    @MainActor init(onWhite view: UIView) throws {
      let format = UIGraphicsImageRendererFormat()
      format.scale = 1
      format.preferredRange = .standard
      let image = UIGraphicsImageRenderer(bounds: view.bounds, format: format).image { context in
        UIColor.white.setFill()
        context.fill(view.bounds)
        view.layer.render(in: context.cgContext)
      }
      try self.init(try #require(image.cgImage))
    }

    private init(_ image: CGImage) throws {
      var bytes = [UInt8](repeating: 0, count: image.width * image.height * Self.channelCount)
      try bytes.withUnsafeMutableBytes { buffer in
        let context = try #require(
          CGContext(
            data: buffer.baseAddress, width: image.width, height: image.height,
            bitsPerComponent: UInt8.bitWidth, bytesPerRow: image.width * Self.channelCount,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
      }
      let (redOffset, blueOffset) = (0, 2)
      let pixelStarts = stride(from: 0, to: bytes.count, by: Self.channelCount)
      reds = pixelStarts.map { bytes[$0 + redOffset] }
      blues = pixelStarts.map { bytes[$0 + blueOffset] }
    }

    /// How far the text's stems darken the full red behind them, in 0...255. Black at alpha A
    /// over 255 leaves 255 - A.
    var strongestInk: Int { Int(UInt8.max) - Int(reds.min() ?? .max) }
    var strongestBlue: Int { Int(blues.max() ?? 0) }
  }

  // MARK: - Tests

  @MainActor @Suite(.serialized) struct TextColorAlphaSpaceTests {
    /// The wire's alpha is one of 256 steps, so half a step tells neighbours apart.
    private static let halfAColorStep: CGFloat = 0.5 / CGFloat(UInt8.max)
    /// One 8-bit rounding when the ink is multiplied by its alpha, one when it is blended.
    private static let inkTolerance = 2
    private static let halfLayerAlpha: Float = 0.5
    /// Down to nothing and back twice; only the alpha changes.
    private static let alphasDuringPlay: [UInt8] = [0xFF, 0x80, 0x00, 0xFF, 0x00]

    private func expectChannels(
      of drawn: UIColor?, are expected: WireColor, _ what: String, sourceLocation: SourceLocation
    ) throws {
      var (red, green, blue, alpha): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
      let color = try #require(drawn, "\(what) has no colour", sourceLocation: sourceLocation)
      let hasChannels = color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
      try #require(hasChannels, sourceLocation: sourceLocation)

      let channels = [red, green, blue, alpha]
      let isExpected = zip(channels, expected.channels).allSatisfy {
        abs($0 - $1) <= Self.halfAColorStep
      }
      #expect(
        isExpected, "\(what) is \(channels), not \(expected.channels)",
        sourceLocation: sourceLocation)
    }

    /// Checks the label's own colour and that of every run of its attributed string.
    private func expectText(
      in view: UIView, isDrawnIn expected: WireColor,
      sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
      let label = try view.sampleLabel()
      try expectChannels(
        of: label.textColor, are: expected, "the label", sourceLocation: sourceLocation)

      let text = try #require(label.attributedText, sourceLocation: sourceLocation)
      var runColors: [UIColor?] = []
      text.enumerateAttribute(
        .foregroundColor, in: NSRange(location: 0, length: text.length)
      ) { color, _, _ in runColors.append(color as? UIColor) }
      for runColor in runColors {
        try expectChannels(
          of: runColor, are: expected, "a run of the string", sourceLocation: sourceLocation)
      }
    }

    /// The ink of a plain `UILabel` in black at `alpha`. UIKit draws a translucent label up to
    /// 7 % stronger than its colour, 137 for 128, so this is the strongest right ink.
    private func plainLabelInk(alpha: UInt8) throws -> Int {
      let label = UILabel(frame: CGRect(origin: .zero, size: TextAlphaDocument.size))
      label.font = .systemFont(ofSize: CGFloat(TextAlphaDocument.fontSize))
      label.text = TextAlphaDocument.sample
      label.textColor = UIColor.black.withAlphaComponent(CGFloat(alpha) / CGFloat(UInt8.max))
      return try DrawnPixels(onWhite: label).strongestInk
    }

    /// Checks that the ink is as strong as the alpha, or as a plain label draws that alpha.
    private func expectInk(
      _ drawn: DrawnPixels, isAlpha alpha: UInt8, underLayerAlpha layerAlpha: Float = 1,
      sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
      let weakest = Int((Float(alpha) * layerAlpha).rounded())
      let strongest = Int((Float(try plainLabelInk(alpha: alpha)) * layerAlpha).rounded())
      let rightInk = weakest - Self.inkTolerance...strongest + Self.inkTolerance
      #expect(
        rightInk.contains(drawn.strongestInk), "ink \(drawn.strongestInk), expected \(rightInk)",
        sourceLocation: sourceLocation)
    }

    private func blackText(
      _ operation: AlphaTextOperation, alpha: UInt8, _ surroundings: TextSurroundings = .nothing
    ) -> TextAlphaDocument {
      TextAlphaDocument(
        operation: operation, source: .literal, color: .opaqueBlack.withAlpha(alpha),
        surroundings: surroundings)
    }

    // MARK: Colour sources

    @Test(arguments: TextAlphaCell.all)
    func aTextIsDrawnInItsWholeColour(cell: TextAlphaCell) throws {
      let player = try TextAlphaPlayer(
        TextAlphaDocument(operation: cell.operation, source: cell.source, color: cell.color))

      try expectText(in: player.view, isDrawnIn: cell.color)
    }

    /// AndroidX's default is `0xFF000000` (CoreText.java:1192). A `TextLayout` always writes its
    /// colour word (TextLayout.java:746), so it has no such case.
    @Test(arguments: AlphaTextOperation.allCases.filter { $0 != .textLayout })
    func aTextWithoutAColourIsOpaqueBlack(operation: AlphaTextOperation) throws {
      let player = try TextAlphaPlayer(
        TextAlphaDocument(operation: operation, source: .literal, color: nil))

      try expectText(in: player.view, isDrawnIn: .opaqueBlack)
      try expectInk(try player.pixelsOnWhite(), isAlpha: .max)
    }

    // MARK: Pixels

    @Test(arguments: AlphaTextOperation.allCases, WireColor.testedAlphas)
    func aTextsInkIsAsStrongAsItsAlpha(operation: AlphaTextOperation, alpha: UInt8) throws {
      let player = try TextAlphaPlayer(blackText(operation, alpha: alpha))

      try expectInk(try player.pixelsOnWhite(), isAlpha: alpha)
    }

    @Test(arguments: AlphaTextOperation.allCases, WireColor.testedAlphas)
    func aGraphicsLayersAlphaMultipliesTheTexts(
      operation: AlphaTextOperation, alpha: UInt8
    ) throws {
      let player = try TextAlphaPlayer(
        blackText(operation, alpha: alpha, .graphicsLayer(alpha: Self.halfLayerAlpha)))

      try expectInk(
        try player.pixelsOnWhite(), isAlpha: alpha, underLayerAlpha: Self.halfLayerAlpha)
    }

    @Test(arguments: AlphaTextOperation.allCases, WireColor.testedAlphas)
    func aBackgroundShowsThroughTheTextAndKeepsItsOwnAlpha(
      operation: AlphaTextOperation, alpha: UInt8
    ) throws {
      let player = try TextAlphaPlayer(blackText(operation, alpha: alpha, .yellowBackground))

      let drawn = try player.pixelsOnWhite()
      try expectInk(drawn, isAlpha: alpha)
      #expect(drawn.strongestBlue <= Self.inkTolerance, "white shows through the yellow")
    }

    @Test(arguments: AlphaTextOperation.allCases, WireColor.testedAlphas)
    func aTextDrawnThroughAnOffscreenTargetKeepsItsAlpha(
      operation: AlphaTextOperation, alpha: UInt8
    ) throws {
      let player = try TextAlphaPlayer(
        blackText(operation, alpha: alpha, .offscreenTargetWhileLeaving))

      try player.leaveHalfway()

      try expectInk(try player.pixelsOnWhite(), isAlpha: alpha)
    }

    // MARK: During play

    @Test(
      arguments: AlphaTextOperation.allCases, [AlphaColorSource.hostNamedID, .expressionID])
    func aTextFollowsItsColoursAlphaDuringPlay(
      operation: AlphaTextOperation, source: AlphaColorSource
    ) throws {
      let player = try TextAlphaPlayer(
        TextAlphaDocument(operation: operation, source: source, color: .opaqueBlack))

      for alpha in Self.alphasDuringPlay {
        let color = WireColor.opaqueBlack.withAlpha(alpha)
        try player.setColor(color, through: source)

        try expectText(in: player.view, isDrawnIn: color)
        try expectInk(try player.pixelsOnWhite(), isAlpha: alpha)
      }
    }

    @Test(arguments: AlphaTextOperation.allCases, WireColor.testedAlphas)
    func aTextTakesTheAlphaOfTheThemeThatIsOn(
      operation: AlphaTextOperation, darkAlpha: UInt8
    ) throws {
      let light = WireColor.opaqueSlateBlue
      let dark = light.withAlpha(darkAlpha)
      let player = try TextAlphaPlayer(
        TextAlphaDocument(
          operation: operation, source: .lightThemeID, color: light, otherThemeColor: dark))
      try expectText(in: player.view, isDrawnIn: light)

      try player.setTheme(NativeSwiftTheme.dark)
      try expectText(in: player.view, isDrawnIn: dark)

      try player.setTheme(NativeSwiftTheme.light)
      try expectText(in: player.view, isDrawnIn: light)
    }

    /// The same change through the player view an app shows.
    @Test(arguments: AlphaTextOperation.allCases)
    func aHostThatWritesOnlyTheAlphaChangesTheTextOfThePlayerView(
      operation: AlphaTextOperation
    ) async throws {
      let document = TextAlphaDocument(
        operation: operation, source: .hostNamedID, color: .opaqueSlateBlue)
      let view = RemoteComposeNativePlayerView(
        data: document.encoded, resourceResolver: nil, onError: { Issue.record("\($0)") })
      view.frame = CGRect(origin: .zero, size: TextAlphaDocument.size)
      try await waitUntil("the document opens") { !view.isOpeningDocument && !view.isBusy }

      for alpha in Self.alphasDuringPlay {
        let color = WireColor.opaqueSlateBlue.withAlpha(alpha)
        let outcome = await view.submit(.color(color.argb), for: TextAlphaDocument.hostColorName)
        try #require(outcome == .accepted)
        try await waitUntil("the write is drawn") { !view.isBusy }
        view.layoutIfNeeded()

        try expectText(in: view, isDrawnIn: color)
      }
    }

    // MARK: Accessibility

    /// What VoiceOver can reach: UIKit leaves out hidden views and views whose own alpha is 0.
    /// A `UILabel` with no label of its own speaks its text, which UIKit fills in only in an app.
    private func accessibleLabels(in view: UIView) -> [String?] {
      guard !view.isHidden, view.alpha > 0, !view.accessibilityElementsHidden else { return [] }
      if view.isAccessibilityElement {
        return [view.accessibilityLabel ?? (view as? UILabel)?.text]
      }
      return view.subviews.flatMap { accessibleLabels(in: $0) }
    }

    @Test(arguments: AlphaTextOperation.allCases, WireColor.testedAlphas)
    func aTextIsAnAccessibleElementAtEveryAlpha(
      operation: AlphaTextOperation, alpha: UInt8
    ) throws {
      let player = try TextAlphaPlayer(blackText(operation, alpha: alpha))

      #expect(accessibleLabels(in: player.view) == [TextAlphaDocument.sample])
    }
  }
#endif
