#if canImport(UIKit)
  import Foundation
  import RcNativePlayerTestDocuments

  @_spi(RemoteComposeController) @testable import RcNativePlayerCore

  /// A document whose one text fills the upper half.
  struct TextAlphaDocument {
    static let textFrame = CGRect(x: 0, y: 0, width: 200, height: 100)
    /// Where the bitmap of a leaving text is drawn.
    static let bitmapFrame = textFrame.offsetBy(dx: 0, dy: textFrame.height)
    static let size = textFrame.union(bitmapFrame).size
    static let halfLayerAlpha: Float = 0.5
    static let hostTextName = "label"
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
    private static let wireTrue = 1
    private static let noFamily = -1
    /// `RcProfiles.PROFILE_ANDROIDX`: AndroidX refuses `CoreText`, `TextStyle`, `ColorTheme` and
    /// `DrawToBitmap` in a document without it (Operations.java:489-508).
    private static let androidXProfile = 0x200

    let operation: AlphaTextOperation
    let source: AlphaColorSource
    /// The colour of the text, or nil to write none.
    var color: WireColor?
    /// The colour a theme pair holds for the mode `source` does not name.
    var otherThemeColor = WireColor.opaqueBlack
    var content = TextContent.letters
    var surroundings = TextSurroundings.nothing

    /// Where the text is seen.
    var drawnTextFrame: CGRect {
      surroundings == .offscreenTargetWhileLeaving ? Self.bitmapFrame : Self.textFrame
    }

    var encoded: Data {
      typealias Op = NativeSwiftWireOpcode
      let wire = NativeTestWire()
      writeHeader(wire)
      wire.u8(Op.dataText).int(Self.stringID).utf8(content.text)
        .named(Self.stringID, NativeTestWire.NamedType.string, Self.hostTextName)
      if let color { writeColorDefinition(wire, color) }
      if surroundings == .offscreenTargetWhileLeaving { writeLeavingFunction(wire) }
      if operation == .styledCoreText {
        let styleParameters = colorParameters
        wire.u8(Op.textStyle).u16(styleParameters.count + 1)
        wire.u8(NativeSwiftTextProperty.componentID).int(Self.styleID)
        for write in styleParameters { write(wire) }
      }
      wire.beginRoot()
      writeText(wire)
      for opcode in [Op.modifierWidth, Op.modifierHeight] {
        let side = opcode == Op.modifierWidth ? Self.textFrame.width : Self.textFrame.height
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
      let intByteCount = 4
      let properties = [
        (key: NativeSwiftHeaderKey.documentWidth, setting: Int(Self.size.width)),
        (key: NativeSwiftHeaderKey.documentHeight, setting: Int(Self.size.height)),
        (key: NativeSwiftHeaderKey.profiles, setting: Self.androidXProfile),
      ]
      wire.u8(NativeSwiftWireOpcode.header).int(nativeSwiftHeaderMagic | major).int(minor)
        .int(patch).int(properties.count)
      for property in properties {
        wire.u16(property.key).u16(intByteCount).int(property.setting)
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

    private typealias ParameterWriter = (NativeTestWire) -> Void

    private func writeText(_ wire: NativeTestWire) {
      switch operation {
      case .textLayout:
        writeTextLayout(wire)
      case .coreText:
        writeCoreText(wire, colorParameters)
      case .styledCoreText:
        writeCoreText(
          wire, [{ $0.u8(NativeSwiftTextProperty.textStyleID).int(Self.styleID) }])
      case .autosizeCoreText:
        writeCoreText(
          wire,
          colorParameters + [
            { $0.u8(NativeSwiftTextProperty.autosize).u8(Self.wireTrue) },
            { $0.u8(NativeSwiftTextProperty.minFontSize).float(Self.minimumAutosizeFontSize) },
            { $0.u8(NativeSwiftTextProperty.maxFontSize).float(Self.fontSize) },
          ])
      }
    }

    private func writeTextLayout(_ wire: NativeTestWire) {
      let flags = source == .literal ? 0 : Int(NativeSwiftTextLayoutFlag.dynamicColor)
      wire.u8(NativeSwiftWireOpcode.layoutText).int(Self.textID)
        .int(NativeTestWire.noAnimationID).int(Self.stringID)
        .int(source == .literal ? (color ?? .opaqueBlack).wireWord : Self.colorID)
        .float(Self.fontSize).int(NativeSwiftFontStyle.normal)
        .float(NativeSwiftTextSnapshot.normalWeight).int(Self.noFamily)
        .int(flags << NativeSwiftTextAlignment.flagsShift | NativeSwiftTextAlignment.left.rawValue)
        .int(NativeSwiftTextOverflow.clip).int(Self.oneLine)
    }

    private func writeCoreText(_ wire: NativeTestWire, _ otherParameters: [ParameterWriter]) {
      let parameters: [ParameterWriter] =
        [
          { $0.u8(NativeSwiftTextProperty.componentID).int(Self.textID) },
          { $0.u8(NativeSwiftTextProperty.fontSize).float(Self.fontSize) },
        ] + otherParameters
      wire.u8(NativeSwiftWireOpcode.coreText).int(Self.stringID).u16(parameters.count)
      for write in parameters { write(wire) }
    }

    /// The colour of a `CoreText` or a `TextStyle`, if the document writes one.
    private var colorParameters: [ParameterWriter] {
      guard let color else { return [] }

      return [
        source == .literal
          ? { $0.u8(NativeSwiftTextProperty.color).int(color.wireWord) }
          : { $0.u8(NativeSwiftTextProperty.colorID).int(Self.colorID) }
      ]
    }

    private func writeSurroundings(_ wire: NativeTestWire) {
      typealias Op = NativeSwiftWireOpcode
      switch surroundings {
      case .nothing:
        break
      case .halfAlphaLayer:
        let attributeCount = 1
        // `GraphicsLayerModifierOperation`: an attribute's id with its type from this bit up.
        let typeShift = 10
        let floatType = 1
        wire.u8(Op.modifierGraphicsLayer).int(attributeCount)
          .int(NativeSwiftGraphicsLayerAttribute.alpha | floatType << typeShift)
          .float(Self.halfLayerAlpha)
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
    /// text into the buffer and the buffer below the text.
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
      let bitmapFrame = Self.bitmapFrame
      for edge in [bitmapFrame.minX, bitmapFrame.minY, bitmapFrame.maxX, bitmapFrame.maxY] {
        wire.float(Float(edge))
      }
      wire.int(NativeTestWire.noContentDescriptionID)
      wire.end()
    }
  }
#endif
