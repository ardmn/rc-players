#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import RcNativePlayerTestDocuments

  @testable import RcNativePlayerCore

  private typealias Op = NativeSwiftWireOpcode

  extension NativeTestWire {
    /// Opens a component of `kind`; its modifiers follow.
    func open(_ kind: WrapperKind, componentID: Int) {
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
      case .unknownCustom:
        u8(Op.layoutCustom).int(componentID).int(Self.noAnimationID).int(WrapperTexts.labelID)
          .int(0)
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
  }
#endif
