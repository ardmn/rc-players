#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import Foundation
  import RcNativePlayerTestDocuments

  @testable import RcNativePlayerCore

  /// A button, a box that starts to draw at its press, and a text. The player makes the views of
  /// the box anew once it draws, and keeps those around it.
  enum StartedDrawingDocument {
    private typealias Op = NativeSwiftWireOpcode

    private static let column = 5
    private static let button = 10
    private static let drawingBox = 20
    private static let lastText = 30
    private static let drawingStart = 600
    private static let side: Float = 20

    static func data(_ nested: NestedTexts) -> Data {
      let started: Float = 0
      let wire = NativeTestWire()
      wire.header(width: WrapperDocument.side, height: WrapperDocument.side)
      wire.u8(Op.dataText).int(WrapperTexts.labelID).utf8(WrapperTexts.label)
      wire.u8(Op.dataFloat).int(drawingStart).float(HiddenLabelTimes.longerThanAnyTest)
      wire.beginRoot()
      wire.begin(Op.layoutColumn, column)
      let noSpacing: Float = 0
      wire.float(noSpacing)

      wire.begin(Op.layoutBox, button)
      for dimension in [Op.modifierWidth, Op.modifierHeight] {
        wire.u8(dimension).int(NativeSwiftDimensionType.exact).float(side)
      }
      // The content description; no text or state description; then the mode, enabled and clickable.
      wire.u8(Op.accessibilitySemantics).int(WrapperTexts.labelID)
        .u8(NativeSwiftAccessibilityRole.button).int(0).int(0)
        .u8(NativeSwiftAccessibilityMode.set).u8(1).u8(1)
      wire.u8(Op.modifierClick).u8(Op.valueFloatChangeAction).int(drawingStart).float(started)
      wire.end(2)

      wire.begin(Op.layoutBox, drawingBox)
      wire.drawingFromItsStart(in: drawingStart, side: side)
      wire.write(nested, level: 0)
      wire.end()

      wire.label(lastText)
      wire.end(2)
      return wire.data
    }

    static func itemsOnceDrawn(_ nested: NestedTexts) -> [WrapperItem] {
      [
        .node(
          .column, componentID: column, [],
          [
            .node(.box, componentID: button),
            .node(.box, componentID: drawingBox, [.draw(side: side)], [nested.item]),
            .node(.text, componentID: lastText),
          ])
      ]
    }
  }

  extension NativeTestWire {
    fileprivate func begin(_ layout: Int, _ componentID: Int) {
      u8(layout).int(componentID).int(Self.noAnimationID).int(NativeSwiftPositioning.start)
        .int(NativeSwiftPositioning.top)
    }

    fileprivate func label(_ componentID: Int) {
      textLayout(
        id: componentID, reading: WrapperTexts.labelID, color: NativeTestDocuments.opaqueBlack,
        animationID: Self.noAnimationID)
      end()
    }

    fileprivate func write(_ nested: NestedTexts, level: Int) {
      begin(Op.layoutBox, nested.boxID(level))
      label(nested.textBeforeID(level))
      if level + 1 < nested.levels { write(nested, level: level + 1) }
      label(nested.textAfterID(level))
      end()
    }

    /// An impulse draws its own operations in its first frame, those of its process later.
    fileprivate func drawingFromItsStart(in variable: Int, side: Float) {
      u8(Op.canvasOperations)
      u8(Op.impulseStart).float(HiddenLabelTimes.longerThanAnyTest).int(Self.reference(variable))
      square(side)
      u8(Op.impulseProcess)
      square(side)
      end(3)
    }

    private func square(_ side: Float) {
      u8(Op.drawRect).float(0).float(0).float(side).float(side)
    }
  }
#endif
