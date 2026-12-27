#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import Foundation
  import RcNativePlayerTestDocuments

  @testable import RcNativePlayerCore

  private typealias Op = NativeSwiftWireOpcode

  enum WrapperVariables {
    static let firstVisibility = 700
    static let offsetX = 702
    static let stateIndex = 703
    static let scrollPosition = 704
    static let scrollMaximum = 705
    static let scrollNotchMaximum = 706
    static let width = 707
    static let measureBounds = NativeSwiftIDRegion.array + 1
    static let measuredValue = 708

    /// 1 once the click of `componentID` has run.
    static func pressed(_ componentID: Int) -> Int { firstPressed + componentID }
    private static let firstPressed = 800
  }

  enum WrapperTexts {
    static let labelID = 40
    static let inputID = 41
    static let configID = 42
    static let label = "Word"
    static let typed = "ab"
  }

  enum WrapperBitmap {
    static let imageID = 45
    static let side = 1
    /// A 1×1 half transparent green PNG.
    static let png =
      Data(
        base64Encoded:
          "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="
      ) ?? Data()
  }

  enum WrapperColor: Int, CaseIterable {
    case red = 0xFFFF_0000
    case green = 0xFF00_FF00
    case blue = 0xFF00_00FF
    case gray = 0xFF80_8080

    var channels: [Float] {
      let redGreenBlueShifts = [16, 8, 0]  // lint-ok: R13 the channel offsets of 0xAARRGGBB
      let channelMask = 0xFF  // lint-ok: R13 one 8-bit channel
      return redGreenBlueShifts.map { Float((rawValue >> $0) & channelMask) / Float(channelMask) }
    }
  }

  enum ClickWrite {
    case integer(variable: Int, newValue: Int)
    case float(variable: Int, newValue: Float)
  }

  /// The presses AndroidX sends down the tree by one rule (`Component.java:1610`, `:1678`, `:1734`).
  enum PressKind: CaseIterable {
    case tap, longPress, doubleTap

    /// `MultiClickModifier.CLICK_TYPE_*`; a tap has an opcode of its own.
    fileprivate var clickType: Int? {
      switch self {
      case .tap: nil
      case .longPress: 1
      case .doubleTap: 2
      }
    }
  }

  enum WrapperModifier {
    case size(width: Float, height: Float)
    case boundWidth(variable: Int, height: Float)
    case padding(Float)
    case offset(x: Float, y: Float)
    case boundOffsetX(variable: Int)
    case background(WrapperColor)
    case visibility(variable: Int)
    case click(action: Int, write: ClickWrite? = nil, kind: PressKind = .tap)
    case zIndex(Float)
    case semantics(mode: Int, clickable: Bool = false)
    case marquee(velocity: Float)
    case draw(side: Float)
    case layoutCompute
    case clipRect
    case horizontalScroll
  }

  enum WrapperKind {
    case box, row, column, flow, collapsibleRow, collapsibleColumn, fitBox, state
    /// A box whose children lie in its bottom right corner.
    case cornerBox
    case text, image, textInput
    case canvas(draws: Bool)
  }

  /// A named component, or the `LayoutContent` wrapper around some of its parent's children.
  ///
  /// AndroidX 81a15b38f0c7 takes a wrapper apart: its children become the component's own
  /// (`LayoutComponent.java:371-375`, `:508-510`) and its modifiers are dropped
  /// (`Component.java:2687-2701` keeps only texts, bitmaps and component data).
  indirect enum WrapperItem {
    case node(WrapperKind, componentID: Int, [WrapperModifier] = [], [WrapperItem] = [])
    case content(wrapperID: Int, [WrapperModifier] = [], [WrapperItem])

    /// The same tree with a padding of 0 on every bare wrapper, which therefore keeps its view.
    /// AndroidX plays both alike, since it drops a wrapper's modifiers.
    var withEveryWrapperKept: WrapperItem {
      switch self {
      case .node(let kind, let componentID, let modifiers, let items):
        .node(kind, componentID: componentID, modifiers, items.map(\.withEveryWrapperKept))
      case .content(let wrapperID, let modifiers, let items):
        .content(
          wrapperID: wrapperID, modifiers.isEmpty ? [.padding(0)] : modifiers,
          items.map(\.withEveryWrapperKept))
      }
    }

    var componentIDs: [Int] {
      switch self {
      case .node(_, let componentID, _, let items): [componentID] + items.flatMap(\.componentIDs)
      case .content(_, _, let items): items.flatMap(\.componentIDs)
      }
    }

    var wrapperIDs: [Int] {
      switch self {
      case .node(_, _, _, let items): items.flatMap(\.wrapperIDs)
      case .content(let wrapperID, _, let items): [wrapperID] + items.flatMap(\.wrapperIDs)
      }
    }
  }

  struct WrapperDocument {
    static let side = 120
    private static let initialBoundWidth: Float = 40

    var items: [WrapperItem]
    var measureVersion = NativeSwiftMeasureVersion.compositional
    var integers = [
      WrapperVariables.firstVisibility: NativeSwiftVisibility.visible,
      WrapperVariables.stateIndex: 0,
    ]
    var floats: [Int: Float] = [
      WrapperVariables.offsetX: 0, WrapperVariables.width: initialBoundWidth,
    ]
    /// A component whose measured width the document reads.
    var measuredID: Int?

    var withEveryWrapperKept: WrapperDocument {
      var document = self
      document.items = items.map(\.withEveryWrapperKept)
      return document
    }

    var componentIDs: [Int] { items.flatMap(\.componentIDs) }
    var wrapperIDs: [Int] { items.flatMap(\.wrapperIDs) }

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
      if let measuredID {
        wire.u8(Op.componentValue).int(NativeTestWire.ComponentValueType.width).int(measuredID)
          .int(WrapperVariables.measuredValue)
      }
      wire.beginRoot()
      for item in items { wire.write(item) }
      wire.end()
      return wire.data
    }
  }

  extension NativeTestWire {
    fileprivate func write(_ item: WrapperItem) {
      switch item {
      case .content(let wrapperID, let modifiers, let items):
        u8(Op.layoutContent).int(wrapperID)
        write(modifiers)
        for child in items { write(child) }
        end()
      case .node(let kind, let componentID, let modifiers, let items):
        open(kind, componentID: componentID)
        write(modifiers)
        if case .canvas(let draws) = kind {
          u8(Op.layoutCanvasContent).int(componentID + Self.contentIDOffset)
          if draws { fill(.green, side: 10) }
          end()
        }
        for child in items { write(child) }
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
      case .fitBox: layout(Op.layoutFitBox)
      case .row:
        layout(Op.layoutRow)
        float(noSpacing)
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
        // The id, animation, config text, property count, then the value property.
        u8(Op.layoutCustom).int(componentID).int(Self.noAnimationID).int(WrapperTexts.configID).int(
          1
        )
        .u16(Int(NativeSwiftInput.value)).u16(Int(NativeSwiftCustomPropertyType.stringProperty))
        .int(WrapperTexts.inputID)
      }
    }

    private func fill(_ color: WrapperColor, side: Float) {
      let colorPairWords = 2
      u8(Op.paintValues).int(colorPairWords).int(PaintKey.color).int(color.rawValue)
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
        let zIndexOpcode = 223  // lint-ok: R13 AndroidX `Operations.java:443`, MODIFIER_ZINDEX
        u8(zIndexOpcode).float(drawingOrder)
      case .semantics(let mode, let clickable):
        let none = 0
        u8(Op.accessibilitySemantics).int(WrapperTexts.labelID)
          .u8(NativeSwiftAccessibilityRole.button).int(none).int(none).u8(mode).u8(1)
          .u8(clickable ? 1 : 0)
      case .marquee(let velocity):
        let (iterations, immediate, delay, spacing) = (Int(Int32.max), 0, Float(0), Float(0))
        u8(Op.modifierMarquee).int(iterations).int(immediate).float(delay).float(delay)
          .float(spacing).float(velocity)
      case .draw(let side):
        u8(Op.canvasOperations)
        fill(.gray, side: side)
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
      }
    }
  }
#endif
