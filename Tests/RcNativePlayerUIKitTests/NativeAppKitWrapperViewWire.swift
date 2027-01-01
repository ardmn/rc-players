#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import Foundation
  import RcNativePlayerTestDocuments

  @testable import RcNativePlayerCore

  private typealias Op = NativeSwiftWireOpcode

  extension PressKind {
    /// `MultiClickModifier.CLICK_TYPE_*`; a tap has an opcode of its own.
    fileprivate var clickType: Int? {
      switch self {
      case .tap: nil
      case .longPress: NativeSwiftMultiClickType.long
      case .doubleTap: NativeSwiftMultiClickType.double
      }
    }
  }

  extension WrapperDocument {
    /// Where a header tag's value type starts, above its key.
    private static let headerTypeShift = 10

    var wireData: Data {
      let wire = NativeTestWire()
      var header = [
        (NativeSwiftHeaderKey.documentWidth, Self.side),
        (NativeSwiftHeaderKey.documentHeight, Self.side),
        (NativeSwiftHeaderKey.featureMeasureVersion, measureVersion),
      ]
      if let dpDensity {
        let floatTag = NativeSwiftHeaderValueType.float << Self.headerTypeShift
        header += [
          (floatTag | NativeSwiftHeaderKey.densityAtGeneration, Int(dpDensity.bitPattern)),
          (NativeSwiftHeaderKey.densityBehavior, NativeSwiftDensityBehavior.dp),
        ]
      }
      wire.u8(Op.header).int(nativeSwiftHeaderMagic | 1).int(0).int(0).int(header.count)
      for (key, value) in header {
        wire.u16(key).u16(MemoryLayout<Int32>.size).int(value)
      }
      wire.u8(Op.dataText).int(WrapperTexts.labelID).utf8(label)
      wire.u8(Op.dataText).int(WrapperTexts.inputID).utf8("")
      wire.u8(Op.dataText).int(WrapperTexts.configID).utf8(NativeSwiftInput.text)
      wire.u8(Op.dataText).int(WrapperTexts.keyID).utf8(WrapperTexts.key)
      wire.inlinePNG(
        id: WrapperBitmap.imageID, WrapperBitmap.png, width: WrapperBitmap.side,
        height: WrapperBitmap.side)
      for (variableID, number) in integers.sorted(by: { $0.key < $1.key }) {
        wire.u8(Op.dataInt).int(variableID).int(number)
      }
      for (variableID, number) in floats.sorted(by: { $0.key < $1.key }) {
        wire.u8(Op.dataFloat).int(variableID).float(number)
      }
      for variableID in [
        WrapperVariables.scrollMaximum, WrapperVariables.scrollNotchMaximum,
      ] {
        wire.u8(Op.dataFloat).int(variableID).float(0)
      }
      let measured = measuredID.map { (componentID: $0, type: measuredValueType) }
      wire.u8(Op.colorConstant).int(WrapperVariables.backgroundColor)
        .int(WrapperColor.red.rawValue)
      wire.beginRoot()
      wire.write(rootModifiers)
      if isMeasuredInAdvance, let measured {
        wire.writeValue(of: measured)
      }
      for item in items { wire.write(item, measured: isMeasuredInAdvance ? nil : measured) }
      wire.end()
      return wire.data
    }
  }

  extension NativeTestWire {
    /// Draws from the time in `variable` on. An impulse draws its own operations in its first
    /// frame, those of its process in the later ones.
    func impulse(from variable: Int, _ writeDrawing: () -> Void) {
      u8(Op.impulseStart).float(HiddenLabelTimes.longerThanAnyTest).int(Self.reference(variable))
      writeDrawing()
      u8(Op.impulseProcess)
      writeDrawing()
      end(2)
    }

    fileprivate func writeValue(of measured: (componentID: Int, type: Int)) {
      u8(Op.componentValue).int(measured.type).int(measured.componentID)
        .int(WrapperVariables.measuredValue)
    }

    /// A value that reads a component stands inside it: a reader finds only one it has opened.
    fileprivate func write(_ item: WrapperItem, measured: (componentID: Int, type: Int)?) {
      func writeValue(of componentID: Int) {
        guard let measured, measured.componentID == componentID else { return }
        self.writeValue(of: measured)
      }
      switch item {
      case .content(let wrapperID, let modifiers, let items):
        u8(Op.layoutContent).int(wrapperID)
        write(modifiers)
        writeValue(of: wrapperID)
        for child in items { write(child, measured: measured) }
        end()
      case .node(let kind, let componentID, let modifiers, let items):
        open(kind, componentID: componentID)
        write(modifiers)
        writeValue(of: componentID)
        if case .canvas(let draws) = kind {
          u8(Op.layoutCanvasContent).int(componentID + Self.contentIDOffset)
          if draws { fill(.green, side: 10) }
          end()
        }
        for child in items { write(child, measured: measured) }
        end()
      }
    }

    private func fill(_ color: WrapperColor, side: Float) {
      paint(color)
      square(side)
    }

    private func paint(_ color: WrapperColor) {
      let colorPairWords = 2
      u8(Op.paintValues).int(colorPairWords).int(PaintKey.color).int(color.rawValue)
    }

    private func square(_ side: Float) {
      u8(Op.drawRect).float(0).float(0).float(side).float(side)
    }

    /// The expression that moves the scroll with a drag, as AndroidX writes it
    /// (`RemoteComposeWriter.java:4297-4309`).
    private func dragScroll(of axis: Int = NativeSwiftSystemVariables.touchX, start: Float = 0) {
      let (minimum, velocity, touchEffects) = (Float(0), Float(0), 3)
      let (expressionWords, noStops, noEasing) = (3, 0, 0)
      let multiply = NativeSwiftFloatExpression.operatorWord(NativeSwiftFloatOperator.mul)
      let stopModeShift = 16
      u8(Op.touchExpression).int(WrapperVariables.scrollPosition).float(start).float(minimum)
        .int(Self.reference(WrapperVariables.scrollMaximum)).float(velocity).int(touchEffects)
        .int(expressionWords).int(Self.reference(axis)).float(-1)
        .int(Int(Int32(bitPattern: multiply)))
        .int(NativeSwiftTouchStopMode.gently << stopModeShift | noStops).int(noEasing)
    }

    private func beginScroll(_ direction: NativeSwiftScrollDirection) {
      u8(Op.modifierScroll).int(direction.rawValue)
      for variable in [
        WrapperVariables.scrollPosition, WrapperVariables.scrollMaximum,
        WrapperVariables.scrollNotchMaximum,
      ] {
        int(Self.reference(variable))
      }
    }

    private func dimension(_ opcode: Int, _ word: Int) {
      u8(opcode).int(NativeSwiftDimensionType.exact).int(word)
    }

    fileprivate func write(_ modifiers: [WrapperModifier]) {
      for modifier in modifiers { write(modifier) }
    }

    private func write(_ modifier: WrapperModifier) {
      func word(_ number: Float) -> Int { Int(Int32(bitPattern: number.bitPattern)) }
      switch modifier {
      case .size(let width, let height):
        dimension(Op.modifierWidth, word(width))
        dimension(Op.modifierHeight, word(height))
      case .boundWidth(let variable, let height):
        dimension(Op.modifierWidth, Self.reference(variable))
        dimension(Op.modifierHeight, word(height))
      case .padding(let inset):
        u8(Op.modifierPadding).float(inset).float(inset).float(inset).float(inset)
      case .unevenPadding(let left, let top, let right, let bottom):
        u8(Op.modifierPadding).float(left).float(top).float(right).float(bottom)
      case .boundPadding(let variable):
        let inset = Self.reference(variable)
        u8(Op.modifierPadding).int(inset).int(inset).int(inset).int(inset)
      case .requiredWidth(let width):
        u8(Op.modifierDimensionConstraints)
          .u8(NativeSwiftDimensionConstraintType.requiredHorizontal).float(width).float(width)
      case .requiredHeight(let height):
        u8(Op.modifierDimensionConstraints)
          .u8(NativeSwiftDimensionConstraintType.requiredVertical).float(height).float(height)
      case .roundedClip(let radius):
        u8(Op.modifierRoundedClipRect).float(radius).float(radius).float(radius).float(radius)
      case .boundRoundedClip(let variable):
        let radius = Self.reference(variable)
        u8(Op.modifierRoundedClipRect).int(radius).int(radius).int(radius).int(radius)
      case .cornerClip(let radii):
        u8(Op.modifierRoundedClipRect)
        for radius in radii { float(radius) }
      case .offset(let x, let y):
        u8(Op.modifierOffset).float(x).float(y)
      case .boundOffsetX(let variable):
        u8(Op.modifierOffset).int(Self.reference(variable)).float(0)
      case .background(let color):
        let literalColorHeader = [0, 0, 0, 0]
        u8(Op.modifierBackground)
        for headerWord in literalColorHeader { int(headerWord) }
        for channel in color.channels { float(channel) }
        float(1).int(NativeSwiftBackgroundShape.rectangle)
      case .visibility(let variable):
        u8(Op.modifierVisibility).int(variable)
      case .click(let action, let write, let kind):
        if let clickType = kind.clickType {
          u8(Op.modifierMultiClick).int(clickType)
        } else {
          u8(Op.modifierClick)
        }
        u8(Op.hostAction).int(action)
        switch write {
        case .integer(let variable, let newValue):
          u8(Op.valueIntegerChangeAction).int(variable).int(newValue)
        case .float(let variable, let newValue):
          u8(Op.valueFloatChangeAction).int(variable).float(newValue)
        case nil: break
        }
        end()
      case .zIndex(let drawingOrder):
        u8(Op.modifierZindex).float(drawingOrder)
      case .semantics(let mode, let clickable):
        let none = 0
        u8(Op.accessibilitySemantics).int(WrapperTexts.labelID)
          .u8(NativeSwiftAccessibilityRole.button).int(none).int(none).u8(mode).u8(1)
          .u8(clickable ? 1 : 0)
      case .marquee(let velocity, let spacing, let delay):
        let (iterations, immediate) = (Int(Int32.max), 0)
        let repeatDelayMillis: Float = 0
        u8(Op.modifierMarquee).int(iterations).int(immediate).float(repeatDelayMillis).float(delay)
          .float(spacing).float(velocity)
      case .draw(let side):
        u8(Op.canvasOperations)
        fill(.gray, side: side)
        end()
      case .drawFrom(let variable, let side):
        u8(Op.canvasOperations)
        paint(.gray)
        impulse(from: variable) { square(side) }
        end()
      case .layoutCompute:
        let boundsWords: Float = 6
        u8(Op.layoutCompute).int(NativeSwiftLayoutComputeType.measure)
          .int(WrapperVariables.measureBounds).u8(0)
        u8(Op.dynamicFloatList).int(WrapperVariables.measureBounds).float(boundsWords)
        end()
      case .backgroundByID(let colorID):
        let unusedChannels: [Float] = [0, 0, 0, 0]
        u8(Op.modifierBackground).int(NativeSwiftModifierColorFlag.colorID).int(colorID)
          .int(0).int(0)
        for channel in unusedChannels { float(channel) }
        int(NativeSwiftBackgroundShape.rectangle)
      case .border(let width):
        self.modifier(
          ModifierChainDocument.Modifier.border(width: width, .green, shape: .rectangle))
      case .fill:
        let whole: Float = 1
        for opcode in [Op.modifierWidth, Op.modifierHeight] {
          u8(opcode).int(NativeSwiftDimensionType.fill).float(whole)
        }
      case .clipRect:
        u8(Op.modifierClipRect)
      case .horizontalScroll:
        beginScroll(.horizontal)
        dragScroll()
        end()
      case .operation(let operation):
        write(operation)
      case .verticalScroll:
        beginScroll(.vertical)
        end()
      case .draggedVerticalScroll(let position):
        beginScroll(.vertical)
        dragScroll(of: NativeSwiftSystemVariables.touchY, start: position)
        end()
      }
    }
  }
#endif
