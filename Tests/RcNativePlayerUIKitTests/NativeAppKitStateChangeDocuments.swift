#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerTestDocuments

  @testable import RcNativePlayerCore

  extension HiddenItemDocument {
    /// A `StateLayout` showing A or B, beside the button Go that switches it to B. Its cross-fade
    /// takes `fadeDuration`, or AndroidX's default time when nil.
    static func stateLayoutData(
      _ testCase: HiddenItemCase, extraButtons: ExtraButtons, fadeDuration: Float?
    ) -> Data {
      let document = HiddenItemDocument(testCase: testCase)
      document.writeStateLayout(extraButtons: extraButtons, fadeDuration: fadeDuration)
      return document.wire.data
    }

    private func writeStateLayout(extraButtons: ExtraButtons, fadeDuration: Float?) {
      // Any id but `noAnimationID` leaves the old branch fading out.
      let animated = 0
      writeHeader(side: HiddenLabelSides.large)
      wire.u8(Op.dataInt).int(HiddenLabelIDs.branchIndex).int(0)
      wire.beginRoot()
      wire.u8(Op.layoutState).int(HiddenLabelIDs.stateLayout).int(animated)
        .int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.top).int(
          HiddenLabelIDs.branchIndex)
      fade(lasting: fadeDuration)
      beginContent(HiddenLabelIDs.stateLayout)
      for (id, label) in [
        (HiddenLabelIDs.branchA, HiddenLabelTexts.branchA),
        (HiddenLabelIDs.branchB, HiddenLabelTexts.branchB),
      ] {
        button(id, label, action: id, animationID: animated, fadeDuration: fadeDuration)
      }
      wire.end(2)
      button(
        HiddenLabelIDs.go, HiddenLabelTexts.go, action: HiddenLabelIDs.go,
        settingInteger: (HiddenLabelIDs.branchIndex, 1))
      switch extraButtons {
      case .none: break
      case .back:
        button(
          HiddenLabelIDs.back, HiddenLabelTexts.back, action: HiddenLabelIDs.back,
          settingInteger: (HiddenLabelIDs.branchIndex, 0))
      case .twins:
        button(HiddenLabelIDs.twins, HiddenLabelTexts.first, action: HiddenLabelIDs.firstTwinAction)
        button(
          HiddenLabelIDs.twins, HiddenLabelTexts.second, action: HiddenLabelIDs.secondTwinAction)
      }
      wire.end()
    }

    private func fade(lasting duration: Float?) {
      guard let duration else { return }

      let easing = Int(NativeSwiftFloatEasingType.cubicLinear.rawValue)
      let animationSpecID = 1
      // Id, motion duration and easing, visibility duration and easing, enter and exit.
      wire.u8(Op.animationSpec).int(animationSpecID).float(duration).int(easing).float(duration)
        .int(easing).int(NativeSwiftLayoutAnimation.fadeIn).int(NativeSwiftLayoutAnimation.fadeOut)
    }

    func button(
      _ id: Int, _ label: String, action: Int,
      settingInteger integerWrite: (variable: Int, value: Int)? = nil,
      animationID: Int = NativeTestWire.noAnimationID, fadeDuration: Float? = nil,
      setting write: (variable: Int, value: Float)? = nil, fillingFrom fillStart: Int? = nil
    ) {
      beginBox(id, animationID: animationID)
      size(width: HiddenLabelSides.item, height: HiddenLabelSides.item)
      semantics(
        label: label, role: .button, mode: NativeSwiftAccessibilityMode.set, clickable: true)
      wire.u8(Op.modifierClick).u8(Op.hostAction).int(action)
      if let integerWrite {
        wire.u8(Op.valueIntegerChangeAction).int(integerWrite.variable).int(integerWrite.value)
      }
      if let write {
        wire.u8(Op.valueFloatChangeAction).int(write.variable).float(write.value)
      }
      wire.end()
      if let fillStart { fill(from: fillStart) }
      fade(lasting: fadeDuration)
      beginContent(id)
      wire.end(2)
    }

    /// A button that fills itself from a time in a variable on, beside the button Toggle that
    /// changes it. The Swift players evaluate a conditional once, an impulse in every frame.
    static func conditionalDrawingData(_ testCase: HiddenItemCase, isDrawnAtFirst: Bool) -> Data {
      let document = HiddenItemDocument(testCase: testCase)
      document.writeConditionalDrawing(isDrawnAtFirst: isDrawnAtFirst)
      return document.wire.data
    }

    private func writeConditionalDrawing(isDrawnAtFirst: Bool) {
      let (started, notStarted) = (Float(0), HiddenLabelTimes.longerThanAnyTest)
      writeHeader(side: HiddenLabelSides.large)
      wire.u8(Op.dataFloat).int(HiddenLabelIDs.drawingStart)
        .float(isDrawnAtFirst ? started : notStarted)
      wire.beginRoot()
      button(
        HiddenLabelIDs.drawing, HiddenLabelTexts.drawing, action: HiddenLabelIDs.drawing,
        fillingFrom: HiddenLabelIDs.drawingStart)
      button(
        HiddenLabelIDs.toggle, HiddenLabelTexts.toggle, action: HiddenLabelIDs.toggle,
        setting: (HiddenLabelIDs.drawingStart, isDrawnAtFirst ? notStarted : started))
      wire.end()
    }

    /// A canvas block that fills the component from the time in `variable` on.
    private func fill(from variable: Int) {
      let colorPairWords = 2
      wire.u8(Op.canvasOperations)
      wire.u8(Op.paintValues).int(colorPairWords)
      wire.int(NativeTestWire.PaintKey.color).int(NativeTestDocuments.opaqueBlack)
      wire.u8(Op.impulseStart).float(HiddenLabelTimes.longerThanAnyTest)
        .int(NativeTestWire.reference(variable))
      fillItem()
      // An impulse draws its own operations in its first frame, these in the later ones.
      wire.u8(Op.impulseProcess)
      fillItem()
      wire.end(3)
    }

    private func fillItem() {
      wire.u8(Op.drawRect).float(0).float(0).float(HiddenLabelSides.item).float(
        HiddenLabelSides.item)
    }

    /// A horizontal scroll whose maximum picks the branch of a `StateLayout`, beside Alpha.
    static func stateChosenByTheScrollMaximumData(_ testCase: HiddenItemCase) -> Data {
      let document = HiddenItemDocument(testCase: testCase)
      document.writeStateChosenByTheScrollMaximum()
      return document.wire.data
    }

    private func writeStateChosenByTheScrollMaximum() {
      writeHeader(side: HiddenLabelSides.large)
      for variable in [
        HiddenLabelIDs.scrollPosition, HiddenLabelIDs.scrollMaximum,
        HiddenLabelIDs.scrollNotchMaximum,
      ] {
        wire.u8(Op.dataFloat).int(variable).float(0)
      }
      wire.beginRoot()
      wire.u8(Op.layoutRow).int(HiddenLabelIDs.scrollRow).int(NativeTestWire.noAnimationID)
        .int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.top).float(0)
      wire.u8(Op.modifierScroll).int(NativeSwiftScrollDirection.horizontal.rawValue)
        .int(NativeTestWire.reference(HiddenLabelIDs.scrollPosition))
        .int(NativeTestWire.reference(HiddenLabelIDs.scrollMaximum))
        .int(NativeTestWire.reference(HiddenLabelIDs.scrollNotchMaximum))
      wire.end()
      beginContent(HiddenLabelIDs.scrollRow)
      beginBox(HiddenLabelIDs.scrolledContent)
      size(width: Float(HiddenLabelSides.scrolledContent), height: HiddenLabelSides.item)
      beginContent(HiddenLabelIDs.scrolledContent)
      wire.end(4)
      wire.u8(Op.layoutState).int(HiddenLabelIDs.stateLayout).int(NativeTestWire.noAnimationID)
        .int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.top).int(
          HiddenLabelIDs.scrollMaximum)
      beginContent(HiddenLabelIDs.stateLayout)
      for (id, label) in [
        (HiddenLabelIDs.branchA, HiddenLabelTexts.branchA),
        (HiddenLabelIDs.branchB, HiddenLabelTexts.branchB),
      ] {
        button(id, label, action: id)
      }
      wire.end(2)
      button(HiddenLabelIDs.alpha, HiddenLabelTexts.alpha, action: HiddenLabelIDs.alpha)
      wire.end()
    }

    /// A merging group whose only child is a text that Rename rewrites.
    static func groupOfChangingTextData(_ testCase: HiddenItemCase, child: ChangingChild) -> Data {
      let document = HiddenItemDocument(testCase: testCase)
      document.writeGroupOfChangingText(child: child)
      return document.wire.data
    }

    private func writeGroupOfChangingText(child: ChangingChild) {
      let none = 0
      let draftTextID = HiddenLabelTexts.dataIDs[HiddenLabelTexts.draft] ?? none
      writeHeader(side: HiddenLabelSides.large)
      wire.beginRoot()
      beginBox(HiddenLabelIDs.group)
      mergeSemantics()
      beginContent(HiddenLabelIDs.group)
      switch child {
      case .drawnText:
        wire.textLayout(
          id: HiddenLabelIDs.changingText, reading: draftTextID,
          color: NativeTestDocuments.opaqueBlack,
          animationID: NativeTestWire.noAnimationID)
        wire.end()
      case .label:
        item(
          HiddenLabelIDs.changingText, HiddenLabelTexts.draft, side: HiddenLabelSides.item,
          role: .none)
      }
      wire.end(2)
      beginBox(HiddenLabelIDs.rename)
      size(width: HiddenLabelSides.item, height: HiddenLabelSides.item)
      semantics(
        label: HiddenLabelTexts.rename, role: .button, mode: NativeSwiftAccessibilityMode.set,
        clickable: true)
      wire.u8(Op.modifierClick).u8(Op.valueStringChangeAction).int(draftTextID)
        .int(HiddenLabelTexts.dataIDs[HiddenLabelTexts.final] ?? none)
      wire.end()
      beginContent(HiddenLabelIDs.rename)
      wire.end(3)
    }
  }
#endif
