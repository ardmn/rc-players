#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  enum HiddenLabelSides {
    static let item: Float = 40
    /// FitBox's first alternative: it fits `large` and neither smaller side.
    static let largeAlternative: Float = 80
    /// Room for two items on either axis.
    static let large = 100
    /// Room for one item, not two.
    static let smallForOneItem = 60
    static let tooSmallForAnyItem = 30
    /// The box whose width tells that a frame arrived, before and after.
    static let witness: Float = 10
    static let witnessInNextFrame: Float = 20
    /// Where the click area starts and ends on both axes: inside `large`, clear of one item.
    static let clickAreaStart: Float = 50
    static let clickAreaEnd: Float = 90
    /// The scrolled content's width, and a player wider than it.
    static let scrolledContent = 300
    static let widerThanScrolledContent = 400
  }

  enum HiddenLabelTimes {
    /// In seconds.
    static let longerThanAnyTest: Float = 1_000_000
  }

  enum HiddenLabelIDs {
    static let button = 10
    static let container = 11
    static let wrapper = 12
    static let kept = 13
    static let extra = 14
    static let always = 15
    static let nextFrame = 16
    static let witness = 17
    static let witnessWidth = 500
    static let stateLayout = 18
    static let branchA = 19
    static let branchB = 20
    static let go = 21
    static let branchIndex = 501
    static let back = 22
    static let twins = 23
    static let firstTwinAction = 24
    static let secondTwinAction = 25
    static let group = 26
    static let blankChild = 27
    static let invisibleChild = 28
    static let clearingChild = 29
    static let clearedChild = 30
    static let lastChild = 31
    static let invisibility = 502
    static let childVisibility = 520
    static let drawing = 32
    static let toggle = 33
    static let drawingStart = 503
    static let alpha = 34
    static let scrollRow = 35
    static let scrolledContent = 36
    static let outer = 37
    static let inner = 38
    static let nested = 39
    static let hide = 40
    static let show = 41
    static let rename = 42
    static let changingText = 43
    static let scrollPosition = 504
    static let scrollMaximum = 505
    static let scrollNotchMaximum = 506
    static let outerVisibility = 507
    static let alternativeVisibility = 508
    static let secondAction = 44
    static let clickArea = 45
    static let firstChild = 46
    static let secondChild = 47
    static let thirdChild = 48
    /// A child of one of the three.
    static let innerChild = 49
    static let sharedAction = 50
    static let otherAction = 51
  }

  enum HiddenLabelTexts {
    static let kept = "Kept"
    static let extra = "Extra"
    static let always = "Always"
    static let nextFrame = "Next frame"
    static let state = "On"
    static let branchA = "A"
    static let branchB = "B"
    static let go = "Go"
    static let back = "Back"
    static let first = "One"
    static let second = "Two"
    static let last = "Last"
    static let blank = ""
    static let invisible = "Invisible"
    static let cleared = "Cleared"
    static let drawing = "Drawing"
    static let toggle = "Toggle"
    static let alpha = "Alpha"
    static let nested = "Nested"
    static let hide = "Hide"
    static let show = "Show"
    static let draft = "Draft"
    static let final = "Final"
    static let rename = "Rename"
    static let door = "Door"
    static let porch = "Porch"
    /// The data id of each label's text.
    static let dataIDs = [
      kept: 42, extra: 43, always: 44, nextFrame: 45, state: 46, branchA: 47, branchB: 48, go: 49,
      back: 50, first: 51, second: 52, last: 53, blank: 54, invisible: 55, cleared: 56,
      drawing: 57, toggle: 58, alpha: 59, nested: 60, hide: 61, show: 62, draft: 63, final: 64,
      rename: 65, door: 66, porch: 67,
    ]
  }

  struct HiddenItemDocument {
    private typealias Op = NativeSwiftWireOpcode
    private let wire = NativeTestWire()
    private let testCase: HiddenItemCase

    static func data(_ testCase: HiddenItemCase, openingSide: Int) -> Data {
      let document = HiddenItemDocument(testCase: testCase)
      document.write(openingSide: openingSide)
      return document.wire.data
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

    private func button(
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

    static func mergingGroupData(_ testCase: HiddenItemCase, _ group: MergingGroup) -> Data {
      let document = HiddenItemDocument(testCase: testCase)
      document.writeMergingGroup(group)
      return document.wire.data
    }

    private func writeMergingGroup(_ group: MergingGroup) {
      writeHeader(side: HiddenLabelSides.large)
      wire.u8(Op.dataInt).int(HiddenLabelIDs.invisibility).int(NativeSwiftVisibility.invisible)
      wire.beginRoot()
      beginBox(HiddenLabelIDs.group)
      // A button is listed even when it has nothing to say.
      mergeSemantics(role: WireRole.none)
      beginContent(HiddenLabelIDs.group)
      switch group {
      case .labelAfterSilentChildren:
        silentChildren()
        item(
          HiddenLabelIDs.lastChild, HiddenLabelTexts.last, side: HiddenLabelSides.item, role: .none)
      case .nothingSaid: silentChildren()
      case .childHasState: unlabelledChild(hasState: true)
      case .childIsDisabled: unlabelledChild(isEnabled: false)
      case .childIsClickable: unlabelledChild(clickable: true)
      case .childrenAreClickable:
        unlabelledChild(clickable: true)
        unlabelledChild(HiddenLabelIDs.secondAction, clickable: true)
      case .firstClickableChildIsRaised:
        unlabelledChild(clickable: true, zIndex: 1)
        unlabelledChild(HiddenLabelIDs.secondAction, clickable: true)
      }
      wire.end(2)
      wire.end()
    }

    /// A merging group without a role of its own around overlapping children.
    static func mergingGroupData(_ testCase: HiddenItemCase, of children: [GroupChild]) -> Data {
      let document = HiddenItemDocument(testCase: testCase)
      document.writeMergingGroup(of: children)
      return document.wire.data
    }

    private func writeMergingGroup(of children: [GroupChild]) {
      writeHeader(side: HiddenLabelSides.large)
      wire.u8(Op.dataInt).int(HiddenLabelIDs.childVisibility).int(NativeSwiftVisibility.visible)
      wire.beginRoot()
      beginBox(HiddenLabelIDs.group)
      mergeSemantics(role: WireRole.none)
      beginContent(HiddenLabelIDs.group)
      children.forEach(groupChild)
      wire.end(2)
      wire.end()
    }

    private func groupChild(_ child: GroupChild) {
      beginBox(child.componentID)
      size(width: HiddenLabelSides.item, height: HiddenLabelSides.item)
      wire.u8(Op.modifierZindex).float(child.zIndex)
      if child.visibilityAfterTap != nil {
        wire.u8(Op.modifierVisibility).int(HiddenLabelIDs.childVisibility)
      }
      if child.hasSemantics {
        semantics(
          label: child.label, role: child.role, mode: child.mode, clickable: child.action != nil,
          hasState: child.isDisabledAndStateful, isEnabled: !child.isDisabledAndStateful)
      }
      if let action = child.action {
        wire.u8(Op.modifierClick)
        switch action {
        case .id(let actionID): wire.u8(Op.hostAction).int(actionID)
        case .named(let name): namedHostAction(name)
        }
        if let visibility = child.visibilityAfterTap {
          wire.u8(Op.valueIntegerChangeAction).int(HiddenLabelIDs.childVisibility).int(visibility)
        }
        wire.end()
      }
      beginContent(child.componentID)
      child.children.forEach(groupChild)
      wire.end(2)
    }

    /// A host action without a value, named by one of the document's texts.
    private func namedHostAction(_ name: String) {
      let noValueID = 0
      wire.u8(Op.hostNamedAction).int(HiddenLabelTexts.dataIDs[name] ?? noValueID)
        .int(NativeSwiftHostActionValueType.none).int(noValueID)
    }

    private func silentChildren() {
      item(
        HiddenLabelIDs.blankChild, HiddenLabelTexts.blank, side: HiddenLabelSides.item, role: .none)

      beginBox(HiddenLabelIDs.invisibleChild)
      wire.u8(Op.modifierVisibility).int(HiddenLabelIDs.invisibility)
      semantics(
        label: HiddenLabelTexts.invisible, role: .none, mode: NativeSwiftAccessibilityMode.set,
        clickable: false)
      beginContent(HiddenLabelIDs.invisibleChild)
      wire.end(2)

      beginBox(HiddenLabelIDs.clearingChild)
      semantics(
        label: nil, role: .none, mode: NativeSwiftAccessibilityMode.clearAndSet, clickable: false)
      beginContent(HiddenLabelIDs.clearingChild)
      item(
        HiddenLabelIDs.clearedChild, HiddenLabelTexts.cleared, side: HiddenLabelSides.item,
        role: .none)
      wire.end(2)
    }

    private func unlabelledChild(
      _ id: Int = HiddenLabelIDs.lastChild, hasState: Bool = false, isEnabled: Bool = true,
      clickable: Bool = false, zIndex: Float? = nil
    ) {
      beginBox(id)
      size(width: HiddenLabelSides.item, height: HiddenLabelSides.item)
      if let zIndex { wire.u8(Op.modifierZindex).float(zIndex) }
      semantics(
        label: nil, role: .none, mode: NativeSwiftAccessibilityMode.set, clickable: clickable,
        hasState: hasState, isEnabled: isEnabled)
      if clickable {
        wire.u8(Op.modifierClick).u8(Op.hostAction).int(id)
        wire.end()
      }
      beginContent(id)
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

    private func writeHeader(side: Int) {
      let headerEntries = 3
      wire.u8(Op.header).int(nativeSwiftHeaderMagic | 1).int(0).int(0).int(headerEntries)
      for (key, value) in [
        (NativeSwiftHeaderKey.documentWidth, side),
        (NativeSwiftHeaderKey.documentHeight, side),
        (NativeSwiftHeaderKey.featureMeasureVersion, testCase.measureVersion),
      ] {
        wire.u16(key).u16(MemoryLayout<Int32>.size).int(value)
      }
      for (label, dataID) in HiddenLabelTexts.dataIDs.sorted(by: { $0.value < $1.value }) {
        wire.u8(Op.dataText).int(dataID).utf8(label)
      }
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
      beginContent(HiddenLabelIDs.witness)
      wire.end(2)
    }

    private func item(
      _ id: Int, _ label: String, side: Float, role: WireRole, clickable: Bool = false,
      isDisabledAndStateful: Bool = false
    ) {
      beginBox(id)
      size(width: side, height: side)
      semantics(
        label: label, role: role, mode: NativeSwiftAccessibilityMode.set, clickable: clickable,
        hasState: isDisabledAndStateful, isEnabled: !isDisabledAndStateful)
      if clickable {
        wire.u8(Op.modifierClick).u8(Op.hostAction).int(id)
        wire.end()
      }
      beginContent(id)
      wire.end(2)
    }

    private func beginBox(_ id: Int, animationID: Int = NativeTestWire.noAnimationID) {
      wire.u8(Op.layoutBox).int(id).int(animationID)
        .int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.top)
    }

    private func beginContent(_ id: Int) {
      wire.u8(Op.layoutContent).int(id + NativeTestWire.contentIDOffset)
    }

    private func size(width: Float, height: Float) {
      wire.u8(Op.modifierWidth).int(NativeSwiftDimensionType.exact).float(width)
      wire.u8(Op.modifierHeight).int(NativeSwiftDimensionType.exact).float(height)
    }

    /// A button that takes its label and action from inside.
    private func mergeSemantics(role: WireRole? = nil) {
      semantics(
        label: nil, role: role ?? testCase.roles.mergingButton,
        mode: NativeSwiftAccessibilityMode.merge, clickable: false)
    }

    private func semantics(
      label: String?, role: WireRole, mode: Int, clickable: Bool,
      hasState: Bool = false, isEnabled: Bool = true
    ) {
      let none = 0
      let labelID = label.flatMap { HiddenLabelTexts.dataIDs[$0] } ?? none
      // Content description, role, text, state description, mode, enabled, clickable.
      wire.u8(Op.accessibilitySemantics).int(labelID).u8(role.byte)
        .int(none).int(hasState ? HiddenLabelTexts.dataIDs[HiddenLabelTexts.state] ?? none : none)
        .u8(mode).u8(isEnabled ? 1 : 0).u8(clickable ? 1 : 0)
    }
  }

  /// A component inside a merging group, all of them at the group's top left corner.
  struct GroupChild {
    /// The host action that a tap runs. A replayed click reports only the named ones.
    enum HostAction {
      case id(Int)
      /// Named by one of the document's texts.
      case named(String)
    }

    let componentID: Int
    var label: String?
    var role = WireRole.none
    var mode = NativeSwiftAccessibilityMode.set
    var zIndex: Float = 0
    /// Without one it takes no tap.
    var action: HostAction?
    /// The `NativeSwiftVisibility` that its own tap gives it.
    var visibilityAfterTap: Int?
    /// False for a component without a semantics operation.
    var hasSemantics = true
    var isDisabledAndStateful = false
    var children: [GroupChild] = []

    /// A button whose tap runs the host action with its own id.
    static func button(_ componentID: Int, zIndex: Float = 0) -> GroupChild {
      GroupChild(
        componentID: componentID, role: .button, zIndex: zIndex, action: .id(componentID))
    }
  }
#endif
