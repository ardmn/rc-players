import Foundation
import Testing

@testable import RcNativePlayerCore

/// The canvas wire-order input matrix (A writer, B other writer, C reader, E shape): each cell's
/// document and host events. D, the frame situation, is the scenario's frames.
enum CanvasWireOrderMatrix {
  /// A: the kind of step that writes the target id.
  enum WriterKind: String, CaseIterable, Sendable {
    /// target = w * 2 + 0.5
    case plainStep
    /// target = u + 0.5, then u = v + 1, then v = w + 0.5: two forward writes.
    case forwardChain
    /// target = target + 1
    case selfCounter
    /// target = s + 1, then s = target + 0.5
    case cycle
    /// A `FloatConstant` of the target inside the canvas, `inCanvasConstantValue`.
    case inCanvasConstant
    /// The width matrix = translate(w, 0), then (target, spare) = width matrix * input.
    case matrixProduct
    /// `PaintData` setting the stroke width to w; its "id" is the paint's stroke width.
    case paintDataField
    /// target = the width of a bitmap, by `ImageAttribute`.
    case imageAttribute
  }

  /// B: another writer of the same id. Particles are not covered: the goldens record rects, and
  /// a particle loop's per-particle values need their own recording.
  enum OtherWriter: String, CaseIterable, Sendable {
    case none
    /// target = 7 as the canvas's first step.
    case earlierStep
    /// target = 7 as the canvas's last step.
    case laterStep
    /// `RUN_ACTION { target := runActionValue }` as the canvas's first operation.
    case runActionEachFrame
    /// A click action `target := 5`; the host clicks before frames `eventFrames`.
    case clickAction
    /// The host writes `USER:t` before frames `eventFrames`.
    case hostWrite
    /// target = (an id nothing writes) + `unsetReadOffset` as the canvas's first step.
    case stepReadingUnsetID
  }

  /// C: what reads the target.
  enum Reader: String, CaseIterable, Sendable {
    case drawBefore, drawAfter
    /// `PaintData` stroke width = target before or after the writer; a later rect shows it.
    case paintDataBefore, paintDataAfter
    /// The reader matrix = translate(target, 0) and its product, before or after the writer; a
    /// rect at the end draws the product.
    case matrixProductBefore, matrixProductAfter
    /// A conditional after the writer: one rect when target > `conditionThreshold`, another else.
    case conditionAfter
    /// A click action `copy := probe` where the top-level `probe = target + 0`; the canvas draws
    /// the copy last.
    case clickActionReads
    /// `derived = target + 0.25` before or after the writer; a rect at the end draws it.
    case stepBefore, stepAfter
  }

  /// E: where the canvas operations live.
  enum Shape: String, CaseIterable, Sendable {
    case canvasInLayout
    /// No root layout: the operations draw at the top level.
    case drawingAtRoot
    /// The writer steps live in a `FloatFunctionDefine` body the canvas calls.
    case functionBody
  }

  struct Cell: Hashable, Sendable, CustomTestStringConvertible {
    let writer: WriterKind
    let other: OtherWriter
    let reader: Reader
    let shape: Shape

    var name: String { "\(shape.rawValue)-\(writer.rawValue)-\(other.rawValue)-\(reader.rawValue)" }
    var testDescription: String { name }
  }

  /// One host event before a frame's paint.
  enum HostEvent: Equatable, Sendable {
    case write(Float)
    case click
  }

  // MARK: Ids and values

  static let boxID = 5
  static let canvasID = 16
  static let canvasContentID = 17
  static let boxContentID = 18
  static let clickBoxID = 3
  static let clickBoxSide: Float = 10
  /// The canvas and the measured box are this tall; the specs move widths.
  static let componentHeight: Float = 10
  /// The box's width, by a `ComponentValue` in the box's content: remote-core binds it to the
  /// component holding it (LayoutComponent.java:252-258, 358-361@eea249910d72).
  static let widthID = 90
  static let targetID = 300
  static let chainFirstID = 301
  static let chainSecondID = 302
  static let cyclePartnerID = 303
  static let clickCopyID = 304
  static let clickProbeID = 305
  static let derivedID = 306
  static let productID = 307
  static let spareProductID = 308
  static let unsetID = 399
  static let widthMatrixID = 340
  static let readerMatrixID = 341
  static let bitmapID = 370
  static let bitmapSide = 4
  static let functionID = 380
  static let functionArgumentID = 381
  /// The `drawingAtRoot` shape has no box to measure, so w is this constant.
  static let rootlessWidth: Float = 100

  /// Registers that start at distinct multiples of `initialValueSpacing`, so a draw shows which
  /// write it saw; the spacing is far above any value a step writes.
  static let markedRegisterIDs = [
    targetID, chainFirstID, chainSecondID, clickCopyID, derivedID, productID, spareProductID,
  ]
  static let initialValueSpacing: Float = 1_000
  /// The cycle's partner starts small, so the cycle's growth per pass reads plainly.
  static let cycleSeed: Float = 0.5
  /// Each register with its value before any canvas writes it.
  static let initialValues: [(id: Int, initial: Float)] =
    markedRegisterIDs.enumerated().map {
      (id: $0.element, initial: Float($0.offset + 1) * initialValueSpacing)
    } + [(id: cyclePartnerID, initial: cycleSeed)]
  static let otherStepValue: Float = 7
  /// Unlike `otherStepValue` and above `conditionThreshold`, so every reader shows whether the
  /// constant or a competing step wrote last.
  static let inCanvasConstantValue: Float = 150
  /// Not 0 or 1, so a stroke width it sets differs from the default paint's (width 0, a hairline).
  static let runActionValue: Float = 3
  /// target = (an unset id, read as 0) + this, again not a default stroke width.
  static let unsetReadOffset: Float = 2
  static let clickWriteValue: Float = 5
  static let hostVariableName = "USER:t"
  /// The value the host writes before each of `eventFrames`.
  static let hostWrites: [Float] = [50, 80]
  /// Events happen before frame 2 (at rest) and frame 10 (mid-motion).
  static let eventFrames = [2, 10]
  static let widthScale: Float = 2
  static let writerOffset: Float = 0.5
  static let chainLinkOffset: Float = 1
  static let derivedOffset: Float = 0.25
  static let counterStep: Float = 1
  static let conditionThreshold: Float = 100
  /// The rect edges that are not the value under test.
  static let markerAbove: Float = 11
  static let markerAtOrBelow: Float = 12
  static let paintProbeRightEdge: Float = 13
  static let matrixInput: [Float] = [4, 5]
  static let noTranslationY: Float = 0

  // MARK: Cells

  /// Why `cell` cannot occur, or nil when it is expressible.
  static func impossibility(of cell: Cell) -> String? {
    let actionOrHost: Set<OtherWriter> = [.runActionEachFrame, .clickAction, .hostWrite]
    if cell.writer == .paintDataField {
      if actionOrHost.contains(cell.other) || cell.other == .stepReadingUnsetID {
        return "actions, host writes and steps write ids, not a paint's stroke width"
      }
      if cell.reader != .drawBefore && cell.reader != .drawAfter {
        return "only a draw reads a paint's stroke width"
      }
    }
    if cell.shape == .drawingAtRoot
      && (cell.other == .clickAction || cell.reader == .clickActionReads)
    {
      return "a click needs a component to click"
    }
    if cell.shape == .functionBody
      && (cell.writer == .paintDataField || cell.writer == .inCanvasConstant)
    {
      return "a FloatFunctionDefine body holds expressions, not paints or constants"
    }
    return nil
  }

  /// Every expressible cell: A x B x C in a layout, and in each other shape every A x C with no
  /// other writer plus every B with a plain step drawn after.
  static let cells: [Cell] = {
    let inLayout = WriterKind.allCases.flatMap { writer in
      OtherWriter.allCases.flatMap { other in
        Reader.allCases.map {
          Cell(writer: writer, other: other, reader: $0, shape: .canvasInLayout)
        }
      }
    }
    let otherShapes = [Shape.drawingAtRoot, .functionBody].flatMap { shape in
      WriterKind.allCases.flatMap { writer in
        Reader.allCases.map { Cell(writer: writer, other: .none, reader: $0, shape: shape) }
      }
        + OtherWriter.allCases.dropFirst().map {
          Cell(writer: .plainStep, other: $0, reader: .drawAfter, shape: shape)
        }
    }
    return (inLayout + otherShapes).filter { impossibility(of: $0) == nil }
  }()

  /// The host events before `frame`'s paint.
  static func events(of cell: Cell, beforeFrame frame: Int) -> [HostEvent] {
    guard let index = eventFrames.firstIndex(of: frame) else { return [] }
    let clicks = cell.other == .clickAction || cell.reader == .clickActionReads
    return (cell.other == .hostWrite ? [.write(hostWrites[index])] : []) + (clicks ? [.click] : [])
  }

  // MARK: Documents

  static func document(_ cell: Cell) -> Data {
    switch cell.shape {
    case .drawingAtRoot:
      let document = Writer()
      document.apiLevel8Header(
        width: ResolutionTestDocument.largeSide, height: ResolutionTestDocument.largeSide)
      prelude(cell, document)
      canvasOperations(cell, document)
      return document.data
    case .canvasInLayout, .functionBody:
      return layoutDocument(
        prelude: { prelude(cell, $0) }, canvas: { canvasOperations(cell, $0) },
        afterCanvas: { root in
          if events(of: cell, beforeFrame: eventFrames[0]).contains(.click) {
            clickBox(cell, root)
          }
        })
    }
  }

  /// The layout every in-layout document shares: `prelude`, then a root holding the box `boxID`
  /// (whose content reads its width into `widthID`), the canvas `canvasID` drawing `canvas`, and
  /// `afterCanvas`.
  private static func layoutDocument(
    prelude: (Writer) -> Void, canvas: (Writer) -> Void, afterCanvas: (Writer) -> Void
  ) -> Data {
    let document = Writer()
    document.apiLevel8Header(
      width: ResolutionTestDocument.largeSide, height: ResolutionTestDocument.largeSide)
    prelude(document)
    document.root { root in
      root.box(componentID: boxID) { box in
        box.width(.literal(1), type: NativeSwiftDimensionType.fill)
        box.height(.literal(componentHeight))
        box.content(componentID: boxContentID) { $0.componentWidth(of: boxID, into: widthID) }
      }
      root.container({ canvasContainer in
        canvasContainer.width(.literal(1), type: NativeSwiftDimensionType.fill)
        canvasContainer.height(.literal(componentHeight))
        canvasContainer.content(componentID: canvasContentID, canvas)
      }) {
        $0.u8(NativeSwiftWireOpcode.layoutCanvas).int(canvasID)
          .int(ResolutionTestDocument.noLayoutAnimation)
      }
      afterCanvas(root)
    }
    return document.data
  }

  private static func prelude(_ cell: Cell, _ document: Writer) {
    if cell.shape == .drawingAtRoot { document.floatConstant(widthID, rootlessWidth) }
    for register in initialValues { document.floatConstant(register.id, register.initial) }
    document.matrixTranslate(widthMatrixID, x: .literal(0), y: .literal(noTranslationY))
    document.matrixTranslate(readerMatrixID, x: .literal(0), y: .literal(noTranslationY))
    if cell.writer == .imageAttribute { document.opaqueBitmap(bitmapID, side: bitmapSide) }
    if cell.other == .hostWrite {
      document.namedVariable(
        id: targetID, type: NativeSwiftNamedVariableType.float, name: hostVariableName)
    }
    if cell.reader == .clickActionReads {
      document.floatExpression(clickProbeID, [.variable(targetID), .literal(0), .add])
    }
    if cell.shape == .functionBody {
      document.floatFunction(functionID, argumentID: functionArgumentID) {
        writerSteps(cell.writer, $0)
      }
    }
  }

  private static func clickBox(_ cell: Cell, _ root: Writer) {
    root.box(componentID: clickBoxID) { box in
      box.width(.literal(clickBoxSide))
      box.height(.literal(clickBoxSide))
      box.container({ actions in
        if cell.other == .clickAction { actions.setFloat(targetID, to: clickWriteValue) }
        if cell.reader == .clickActionReads {
          actions.setFloat(clickCopyID, toExpression: clickProbeID)
        }
      }) { $0.u8(NativeSwiftWireOpcode.modifierClick) }
    }
  }

  /// The canvas: other writer first, reader before, writer, reader after, other writer last,
  /// then the draw of an indirect reader's result.
  private static func canvasOperations(_ cell: Cell, _ canvas: Writer) {
    switch cell.other {
    case .runActionEachFrame: canvas.runAction { $0.setFloat(targetID, to: runActionValue) }
    case .earlierStep: otherStep(cell.writer, canvas)
    case .stepReadingUnsetID:
      canvas.floatExpression(targetID, [.variable(unsetID), .literal(unsetReadOffset), .add])
    default: break
    }
    reader(cell, before: true, canvas)
    if cell.shape == .functionBody {
      canvas.callFloatFunction(functionID, 0)
    } else {
      writerSteps(cell.writer, canvas)
    }
    reader(cell, before: false, canvas)
    if cell.other == .laterStep { otherStep(cell.writer, canvas) }
    switch cell.reader {
    case .paintDataBefore, .paintDataAfter:
      canvas.drawMarker(rightEdge: paintProbeRightEdge)
    case .matrixProductBefore, .matrixProductAfter: canvas.drawRect(widthFrom: productID)
    case .clickActionReads: canvas.drawRect(widthFrom: clickCopyID)
    case .stepBefore, .stepAfter: canvas.drawRect(widthFrom: derivedID)
    case .drawBefore, .drawAfter, .conditionAfter: break
    }
  }

  private static func otherStep(_ writer: WriterKind, _ canvas: Writer) {
    if writer == .paintDataField {
      canvas.paintValues([
        NativeSwiftPaintCommand.strokeWidth, FloatWord.literal(otherStepValue).wireWord,
      ])
    } else {
      canvas.floatExpression(targetID, [.literal(otherStepValue)])
    }
  }

  private static func writerSteps(_ writer: WriterKind, _ steps: Writer) {
    switch writer {
    case .plainStep:
      steps.floatExpression(
        targetID,
        [.variable(widthID), .literal(widthScale), .multiply, .literal(writerOffset), .add])
    case .forwardChain:
      steps.floatExpression(targetID, [.variable(chainFirstID), .literal(writerOffset), .add])
      steps.floatExpression(
        chainFirstID, [.variable(chainSecondID), .literal(chainLinkOffset), .add])
      steps.floatExpression(chainSecondID, [.variable(widthID), .literal(writerOffset), .add])
    case .selfCounter:
      steps.floatExpression(targetID, [.variable(targetID), .literal(counterStep), .add])
    case .cycle:
      steps.floatExpression(targetID, [.variable(cyclePartnerID), .literal(counterStep), .add])
      steps.floatExpression(cyclePartnerID, [.variable(targetID), .literal(writerOffset), .add])
    case .inCanvasConstant: steps.floatConstant(targetID, inCanvasConstantValue)
    case .matrixProduct:
      steps.matrixTranslate(widthMatrixID, x: .variable(widthID), y: .literal(noTranslationY))
      steps.matrixMultiply(widthMatrixID, by: matrixInput, into: [targetID, spareProductID])
    case .paintDataField:
      steps.paintValues([
        NativeSwiftPaintCommand.strokeWidth, FloatWord.variable(widthID).wireWord,
      ])
    case .imageAttribute: steps.imageWidth(targetID, of: bitmapID)
    }
  }

  private static func reader(_ cell: Cell, before: Bool, _ canvas: Writer) {
    switch (cell.reader, before) {
    case (.drawBefore, true), (.drawAfter, false):
      if cell.writer == .paintDataField {
        canvas.drawMarker(rightEdge: paintProbeRightEdge)
      } else {
        canvas.drawRect(widthFrom: targetID)
      }
    case (.paintDataBefore, true), (.paintDataAfter, false):
      canvas.paintValues([
        NativeSwiftPaintCommand.strokeWidth, FloatWord.variable(targetID).wireWord,
      ])
    case (.matrixProductBefore, true), (.matrixProductAfter, false):
      canvas.matrixTranslate(readerMatrixID, x: .variable(targetID), y: .literal(noTranslationY))
      canvas.matrixMultiply(readerMatrixID, by: matrixInput, into: [productID, spareProductID])
    case (.conditionAfter, false):
      canvas.conditional(
        NativeSwiftConditionalType.greaterThan, .variable(targetID), .literal(conditionThreshold)
      ) { $0.drawMarker(rightEdge: markerAbove) }
      canvas.conditional(
        NativeSwiftConditionalType.lessThanOrEqual, .variable(targetID),
        .literal(conditionThreshold)
      ) { $0.drawMarker(rightEdge: markerAtOrBelow) }
    case (.stepBefore, true), (.stepAfter, false):
      canvas.floatExpression(derivedID, [.variable(targetID), .literal(derivedOffset), .add])
    default: break
    }
  }
}

extension Writer {
  /// A header remote-core reads as API level 8 (Header.java:688-697@eea249910d72); the legacy
  /// 1.0 header is API level 6, which has no matrix operations (Operations.java:847-852).
  fileprivate func apiLevel8Header(width: Int, height: Int) {
    let (majorVersion, minorVersion, patchVersion) = (1, 2, 0)
    let entries = [
      (NativeSwiftHeaderKey.documentWidth, width), (NativeSwiftHeaderKey.documentHeight, height),
    ]
    let intByteCount = 4
    u8(NativeSwiftWireOpcode.header).int(nativeSwiftHeaderMagic | majorVersion).int(minorVersion)
      .int(patchVersion).int(entries.count)
    for (headerKey, headerNumber) in entries { u16(headerKey).u16(intByteCount).int(headerNumber) }
  }

  /// A rect from the origin whose right edge is the literal `rightEdge`.
  fileprivate func drawMarker(rightEdge: Float) {
    drawRect(left: .literal(0), top: .literal(0), right: .literal(rightEdge))
  }
}
