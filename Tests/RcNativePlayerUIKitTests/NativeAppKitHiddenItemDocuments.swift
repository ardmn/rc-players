#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerTestDocuments

  @testable import RcNativePlayerCore

  extension HiddenItemDocument {
    static func data(_ testCase: HiddenItemCase, openingSide: Int) -> Data {
      let document = HiddenItemDocument(testCase: testCase)
      document.write(openingSide: openingSide)
      return document.wire.data
    }

    private func write(openingSide: Int) {
      writeHeader(side: openingSide)
      wire.u8(Op.dataFloat).int(HiddenLabelIDs.witnessWidth).float(HiddenLabelSides.witness)
      wire.beginRoot()
      if testCase.placement.buttonIsAncestor {
        beginBox(HiddenLabelIDs.button)
        mergeSemantics()
        beginContent(HiddenLabelIDs.button)
        item(
          HiddenLabelIDs.always, HiddenLabelTexts.always, side: HiddenLabelSides.item, role: .button
        )
        container()
        wire.end(2)
      } else {
        container()
      }
      nextFrameControl()
      wire.end()
    }

    private func container() {
      let isButton = testCase.placement.buttonIsContainer
      let start = NativeSwiftPositioning.start
      let top = NativeSwiftPositioning.top
      let opcode =
        switch testCase.container {
        case .collapsibleRow, .emptiedCollapsibleRow: Op.layoutCollapsibleRow
        case .collapsibleColumn: Op.layoutCollapsibleColumn
        case .flowOfOneLine: Op.layoutFlow
        case .fitBox: Op.layoutFitBox
        }
      wire.u8(opcode).int(HiddenLabelIDs.container).int(NativeTestWire.noAnimationID).int(start)
        .int(top)
      switch testCase.container {
      case .fitBox: break
      case .flowOfOneLine:
        // AndroidX counts a line full at this many items, so zero would hide every item.
        let (spacing, unlimitedItems, lines) = (Float(0), Int(Int32.max), 1)
        wire.float(spacing).int(unlimitedItems).int(lines)
      case .collapsibleRow, .collapsibleColumn, .emptiedCollapsibleRow:
        wire.float(0)
      }
      if isButton { mergeSemantics() }
      beginContent(HiddenLabelIDs.container)
      // A FitBox takes the first alternative that fits, so the one to hide comes first.
      if testCase.container == .fitBox {
        extraItem(side: HiddenLabelSides.largeAlternative)
        alwaysShownItem()
      } else {
        alwaysShownItem()
        extraItem(side: HiddenLabelSides.item)
      }
      wire.end(2)
    }

    private func alwaysShownItem() {
      item(
        HiddenLabelIDs.kept, HiddenLabelTexts.kept, side: HiddenLabelSides.item,
        role: testCase.roles.alwaysShownItem)
    }

    /// The item the container hides, under the wrapper the case asks for.
    private func extraItem(side: Float) {
      guard testCase.placement.wrapsItem else {
        clickableExtraItem(side: side)
        return
      }

      beginBox(HiddenLabelIDs.wrapper)
      if testCase.placement == .wrapperOfItem { mergeSemantics() }
      beginContent(HiddenLabelIDs.wrapper)
      clickableExtraItem(side: side)
      wire.end(2)
    }

    private func clickableExtraItem(side: Float) {
      item(
        HiddenLabelIDs.extra, HiddenLabelTexts.extra, side: side, role: testCase.roles.hiddenItem,
        clickable: true,
        isDisabledAndStateful: testCase.hiddenItemIsDisabledAndStateful)
    }

    private func nextFrameControl() {
      beginBox(HiddenLabelIDs.nextFrame)
      size(width: HiddenLabelSides.witness, height: HiddenLabelSides.witness)
      semantics(
        label: HiddenLabelTexts.nextFrame, role: .button, mode: NativeSwiftAccessibilityMode.set,
        clickable: true)
      wire.u8(Op.modifierClick).u8(Op.valueFloatChangeAction).int(HiddenLabelIDs.witnessWidth)
        .float(HiddenLabelSides.witnessInNextFrame)
      wire.end()
      beginContent(HiddenLabelIDs.nextFrame)
      wire.end(2)
      beginBox(HiddenLabelIDs.witness)
      wire.u8(Op.modifierWidth).int(NativeSwiftDimensionType.exact)
        .int(NativeTestWire.reference(HiddenLabelIDs.witnessWidth))
      wire.u8(Op.modifierHeight).int(NativeSwiftDimensionType.exact).float(HiddenLabelSides.witness)
      // Moves nothing, but the box keeps the view that `showsTheNextFrame` reads.
      wire.u8(Op.modifierOffset).float(0).float(0)
      beginContent(HiddenLabelIDs.witness)
      wire.end(2)
    }

    /// A FitBox whose only alternative, a button, has a visibility modifier of its own.
    static func fitBoxData(_ testCase: HiddenItemCase, alternativeVisibility: Int) -> Data {
      let document = HiddenItemDocument(testCase: testCase)
      document.writeFitBox(alternativeVisibility: alternativeVisibility)
      return document.wire.data
    }

    private func writeFitBox(alternativeVisibility: Int) {
      writeHeader(side: HiddenLabelSides.large)
      wire.u8(Op.dataInt).int(HiddenLabelIDs.alternativeVisibility).int(alternativeVisibility)
      wire.beginRoot()
      wire.u8(Op.layoutFitBox).int(HiddenLabelIDs.container).int(NativeTestWire.noAnimationID)
        .int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.top)
      if testCase.placement.buttonIsContainer { mergeSemantics() }
      beginContent(HiddenLabelIDs.container)
      beginBox(HiddenLabelIDs.extra)
      size(width: HiddenLabelSides.item, height: HiddenLabelSides.item)
      wire.u8(Op.modifierVisibility).int(HiddenLabelIDs.alternativeVisibility)
      semantics(
        label: HiddenLabelTexts.extra, role: .button, mode: NativeSwiftAccessibilityMode.set,
        clickable: true)
      wire.u8(Op.modifierClick).u8(Op.hostAction).int(HiddenLabelIDs.extra)
      wire.end()
      beginContent(HiddenLabelIDs.extra)
      wire.end(4)
      wire.end()
    }

    /// A button two boxes below one whose visibility Hide sets to `hidden` and Show restores.
    static func buttonNestedUnderVisibilityData(
      _ testCase: HiddenItemCase, hiding hidden: Int
    ) -> Data {
      let document = HiddenItemDocument(testCase: testCase)
      document.writeButtonNestedUnderVisibility(hiding: hidden)
      return document.wire.data
    }

    private func writeButtonNestedUnderVisibility(hiding hidden: Int) {
      writeHeader(side: HiddenLabelSides.large)
      wire.u8(Op.dataInt).int(HiddenLabelIDs.outerVisibility).int(NativeSwiftVisibility.visible)
      wire.beginRoot()
      beginBox(HiddenLabelIDs.outer)
      wire.u8(Op.modifierVisibility).int(HiddenLabelIDs.outerVisibility)
      beginContent(HiddenLabelIDs.outer)
      beginBox(HiddenLabelIDs.inner)
      beginContent(HiddenLabelIDs.inner)
      button(HiddenLabelIDs.nested, HiddenLabelTexts.nested, action: HiddenLabelIDs.nested)
      wire.end(4)
      button(
        HiddenLabelIDs.hide, HiddenLabelTexts.hide, action: HiddenLabelIDs.hide,
        settingInteger: (HiddenLabelIDs.outerVisibility, hidden))
      button(
        HiddenLabelIDs.show, HiddenLabelTexts.show, action: HiddenLabelIDs.show,
        settingInteger: (HiddenLabelIDs.outerVisibility, NativeSwiftVisibility.visible))
      wire.end()
    }

    /// The button Go and, apart from it, a click area of the document itself.
    static func buttonAndClickAreaData(_ testCase: HiddenItemCase) -> Data {
      let document = HiddenItemDocument(testCase: testCase)
      document.writeButtonAndClickArea()
      return document.wire.data
    }

    private func writeButtonAndClickArea() {
      let none = 0
      let (start, end) = (HiddenLabelSides.clickAreaStart, HiddenLabelSides.clickAreaEnd)
      writeHeader(side: HiddenLabelSides.large)
      wire.u8(Op.clickArea).int(HiddenLabelIDs.clickArea)
        .int(HiddenLabelTexts.dataIDs[HiddenLabelTexts.door] ?? none)
        .float(start).float(start).float(end).float(end)
        .int(HiddenLabelTexts.dataIDs[HiddenLabelTexts.porch] ?? none)
      wire.beginRoot()
      item(
        HiddenLabelIDs.go, HiddenLabelTexts.go, side: HiddenLabelSides.item, role: .button,
        clickable: true)
      wire.end()
    }
  }
#endif
