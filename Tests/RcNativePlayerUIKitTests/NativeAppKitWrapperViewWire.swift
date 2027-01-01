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
    var wireData: Data {
      let wire = NativeTestWire()
      let header = [
        (NativeSwiftHeaderKey.documentWidth, Self.side),
        (NativeSwiftHeaderKey.documentHeight, Self.side),
        (NativeSwiftHeaderKey.featureMeasureVersion, measureVersion),
      ]
      wire.u8(Op.header).int(nativeSwiftHeaderMagic | 1).int(0).int(0).int(header.count)
      for (key, value) in header {
        wire.u16(key).u16(MemoryLayout<Int32>.size).int(value)
      }
      wire.u8(Op.dataText).int(WrapperTexts.labelID).utf8(WrapperTexts.label)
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
      wire.beginRoot()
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

    private func open(_ kind: WrapperKind, componentID: Int) {
      let (start, top) = (NativeSwiftPositioning.start, NativeSwiftPositioning.top)
      let noSpacing: Float = 0
      func layout(_ opcode: Int) {
        u8(opcode).int(componentID).int(Self.noAnimationID).int(start).int(top)
      }
      switch kind {
      case .box: layout(Op.layoutBox)
      case .cornerBox:
        u8(Op.layoutBox).int(componentID).int(Self.noAnimationID).int(NativeSwiftPositioning.end)
          .int(NativeSwiftPositioning.bottom)
      case .alignedBox(let alignment):
        u8(Op.layoutBox).int(componentID).int(Self.noAnimationID).int(alignment.horizontal.position)
          .int(alignment.vertical.position)
      case .fitBox: layout(Op.layoutFitBox)
      case .row:
        layout(Op.layoutRow)
        float(noSpacing)
      case .evenlySpacedRow:
        u8(Op.layoutRow).int(componentID).int(Self.noAnimationID)
          .int(NativeSwiftPositioning.spaceEvenly).int(top).float(noSpacing)
      case .column:
        layout(Op.layoutColumn)
        float(noSpacing)
      case .flow:
        layout(Op.layoutFlow)
        float(noSpacing).int(Int(Int32.max)).int(Int(Int32.max))
      case .collapsibleRow:
        layout(Op.layoutCollapsibleRow)
        float(noSpacing)
      case .collapsibleColumn:
        layout(Op.layoutCollapsibleColumn)
        float(noSpacing)
      case .state:
        layout(Op.layoutState)
        int(WrapperVariables.stateIndex)
      case .canvas:
        u8(Op.layoutCanvas).int(componentID).int(Self.noAnimationID)
      case .text:
        textLayout(
          id: componentID, reading: WrapperTexts.labelID, color: NativeTestDocuments.opaqueBlack,
          animationID: Self.noAnimationID)
      case .image:
        let fullAlpha: Float = 1
        u8(Op.layoutImage).int(componentID).int(Self.noAnimationID).int(WrapperBitmap.imageID)
          .int(NativeSwiftImageScaleType.fillBounds).float(fullAlpha)
      case .textInput:
        // Without a key and a value to return, the player hides the field.
        typealias PropertyType = NativeSwiftCustomPropertyType
        let properties = [
          (NativeSwiftInput.value, PropertyType.stringProperty, WrapperTexts.inputID),
          (NativeSwiftInput.valueReturn, PropertyType.textReturn, WrapperTexts.inputID),
          (NativeSwiftInput.key, PropertyType.stringProperty, WrapperTexts.keyID),
        ]
        u8(Op.layoutCustom).int(componentID).int(Self.noAnimationID).int(WrapperTexts.configID)
          .int(properties.count)
        for (property, type, textID) in properties {
          u16(property).u16(type).int(textID)
        }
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
    private func dragScroll() {
      let (start, minimum, velocity, touchEffects) = (Float(0), Float(0), Float(0), 3)
      let (expressionWords, noStops, noEasing) = (3, 0, 0)
      let multiply = NativeSwiftFloatExpression.operatorWord(NativeSwiftFloatOperator.mul)
      let stopModeShift = 16
      u8(Op.touchExpression).int(WrapperVariables.scrollPosition).float(start).float(minimum)
        .int(Self.reference(WrapperVariables.scrollMaximum)).float(velocity).int(touchEffects)
        .int(expressionWords).int(Self.reference(NativeSwiftSystemVariables.touchX)).float(-1)
        .int(Int(Int32(bitPattern: multiply)))
        .int(NativeSwiftTouchStopMode.gently << stopModeShift | noStops).int(noEasing)
    }

    private func dimension(_ opcode: Int, _ word: Int) {
      u8(opcode).int(NativeSwiftDimensionType.exact).int(word)
    }

    private func write(_ modifiers: [WrapperModifier]) {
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
      case .clipRect:
        u8(Op.modifierClipRect)
      case .horizontalScroll:
        u8(Op.modifierScroll).int(NativeSwiftScrollDirection.horizontal.rawValue)
        for variable in [
          WrapperVariables.scrollPosition, WrapperVariables.scrollMaximum,
          WrapperVariables.scrollNotchMaximum,
        ] {
          int(Self.reference(variable))
        }
        dragScroll()
        end()
      case .operation(let operation):
        write(operation)
      }
    }
  }
#endif
