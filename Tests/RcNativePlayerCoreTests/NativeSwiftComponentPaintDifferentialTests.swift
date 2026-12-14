import Foundation
import Testing

@testable @_spi(LayoutAnimation) import RcNativePlayerCore

/// Over the repository's documents, `paintCommands` repaints a canvas as a full resolution at the
/// shown sizes paints it, and a canvas it leaves out paints the same at both sizes.
@Suite struct NativeSwiftComponentPaintDifferentialTests {
  /// The directories of `.rc` documents, relative to the repository root.
  private static let corpusDirectories = [
    "scripts/rc-catalog-corpus/corpus",
    "Tests/RcNativePlayerCoreTests/Fixtures",
    "Tests/RcNativePlayerCoreTests/Fixtures/size-animation",
    "Tests/RcNativePlayerUIKitTests/Fixtures",
    "rc-player/compose/src/jvmTest/resources/rc-fixtures",
    "third_party/rc-embedded-player/src/test/resources/rc-fixtures",
    "samples/apple-player/Fixtures",
  ]
  /// The comparison's coverage: 742 documents were compared, none skipped as not idempotent, at
  /// 552d1675. Fewer means the corpus or its loading broke, or documents fell out as not idempotent.
  private static let minimumComparedDocuments = 720
  /// Every bound component's laid-out size, and the sizes it is shown at: empty, wider, taller.
  private static let laidOut = NativeSwiftMeasuredSize(width: 48, height: 32)
  private static let shownSizes = [
    NativeSwiftMeasuredSize(width: 0, height: 0),
    NativeSwiftMeasuredSize(width: 61.5, height: laidOut.height),
    NativeSwiftMeasuredSize(width: laidOut.width, height: 97.25),
  ]

  private static var repositoryRoot: URL {
    URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent()
  }

  private static func corpus() -> [URL] {
    corpusDirectories.flatMap { directory in
      let url = repositoryRoot.appendingPathComponent(directory)
      let names = (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []
      return names.filter { $0.hasSuffix(".rc") }.sorted().map { url.appendingPathComponent($0) }
    }
  }

  /// Each drawing node's commands by component id, depth first.
  private static func canvasCommands(
    _ snapshot: NativeSwiftDocumentSnapshot
  ) -> [Int: [[NativeSwiftDrawCommandSnapshot]]] {
    var drawingNodes: [NativeSwiftNodeSnapshot] = []
    var pending = [snapshot.root]
    while let node = pending.popLast() {
      if !node.commands.isEmpty { drawingNodes.append(node) }
      pending.append(contentsOf: node.children.reversed())
    }
    return Dictionary(grouping: drawingNodes, by: \.componentID).mapValues { $0.map(\.commands) }
  }

  /// Each kind of step the paint plan can replay; the switch below has no `default`, so a new kind
  /// does not compile until it is listed here.
  enum StepKind: CaseIterable {
    case floatExpression, integerExpression, colorExpression, colorTheme, colorAttribute
    case imageSize, idLookup, dataMapLookup, text, textLength, timeAttribute, matrixVectorMath
    case paintData, draw, matrixExpression, constant, runAction

    init(_ step: ParsedResolutionStep) {
      switch step {
      case .floatExpression: self = .floatExpression
      case .integerExpression: self = .integerExpression
      case .colorExpression: self = .colorExpression
      case .colorTheme: self = .colorTheme
      case .colorAttribute: self = .colorAttribute
      case .imageSize: self = .imageSize
      case .idLookup: self = .idLookup
      case .dataMapLookup: self = .dataMapLookup
      case .text: self = .text
      case .textLength: self = .textLength
      case .timeAttribute: self = .timeAttribute
      case .matrixVectorMath: self = .matrixVectorMath
      case .paintData: self = .paintData
      case .draw: self = .draw
      case .matrixExpression: self = .matrixExpression
      case .constant: self = .constant
      case .runAction: self = .runAction
      }
    }
  }

  /// Why a document is not compared, or the differences found in it.
  private enum Outcome {
    case notApplicable
    /// Re-resolving at the laid-out sizes paints differently, so no single replay can match.
    case notIdempotent
    /// `repaintedCanvases` counts the canvases the paint pass returned over every shown size;
    /// `replayedKinds` are the kinds of the steps a paint pass replays.
    case compared(differences: [String], repaintedCanvases: Int, replayedKinds: Set<StepKind>)
  }

  private static func compare(_ data: Data) -> Outcome {
    guard let session = try? NativeSwiftDocumentSession.open(data: data),
      !session.document.componentValues.isEmpty,
      session.document.nodes.values.contains(where: { !$0.commands.isEmpty })
    else { return .notApplicable }
    let laidOutSizes = Dictionary(
      uniqueKeysWithValues: session.document.sizeBoundComponentIDs.map { ($0, laidOut) })
    guard let laidOutSnapshot = try? session.snapshot(measuredComponents: laidOutSizes) else {
      return .notApplicable
    }
    let laidOutCanvases = canvasCommands(laidOutSnapshot)
    let again = session.detachedCopy()
    // A revision that changes nothing: the next request at the same instant is a new frame.
    again.liveState.revision += 1
    guard let againSnapshot = try? again.snapshot(measuredComponents: laidOutSizes),
      canvasCommands(againSnapshot) == laidOutCanvases
    else { return .notIdempotent }

    var differences: [String] = []
    var repainted = 0
    for shown in shownSizes {
      let shownMeasurements = laidOutSizes.mapValues { _ in shown }
      // A fresh session, as a detached copy keeps the laid-out RUN_ACTION write; AndroidX reruns
      // it on every paint (RunActionOperation.java:80-101). A non-finite result fails a size.
      guard let control = try? NativeSwiftDocumentSession.open(data: data),
        let controlSnapshot = try? control.snapshot(measuredComponents: shownMeasurements)
      else { continue }
      let controlCommandsByID = canvasCommands(controlSnapshot)
      let paint: [Int: [NativeSwiftDrawCommandSnapshot]]
      do {
        paint = try session.paintCommands(shownComponents: shownMeasurements)
      } catch {
        differences.append("\(error) at \(shown)")
        continue
      }
      repainted += paint.count
      for (componentID, controlCommands) in controlCommandsByID {
        if let painted = paint[componentID] {
          if controlCommands.contains(where: { $0 != painted }) {
            differences.append("candidate \(componentID) at \(shown)")
          }
        } else if laidOutCanvases[componentID] != controlCommands {
          differences.append("non-candidate \(componentID) at \(shown)")
        }
      }
    }
    return .compared(
      differences: differences, repaintedCanvases: repainted,
      replayedKinds: Set(session.document.resolutionSteps.map(StepKind.init)))
  }

  @Test func eachCanvasPaintsAsAFullResolutionAtTheShownSizes() throws {
    var compared = 0
    var repainted = 0
    var notIdempotent: [String] = []
    var failures: [String] = []
    var replayedKinds: Set<StepKind> = []

    let corpus = try Self.corpus().map { ($0.lastPathComponent, try Data(contentsOf: $0)) }
    let synthetic =
      Self.syntheticDocuments.map { ("synthetic \($0.key)", $0.value) }
      + Self.slotDocuments.map { ("slot \($0.key)", $0.value) }
    for (name, data) in corpus + synthetic {
      switch Self.compare(data) {
      case .notApplicable: continue
      case .notIdempotent: notIdempotent.append(name)
      case .compared(let differences, let repaintedCanvases, let kinds):
        compared += 1
        repainted += repaintedCanvases
        replayedKinds.formUnion(kinds)
        failures += differences.map { "\(name): \($0)" }
      }
    }

    #expect(
      compared >= Self.minimumComparedDocuments,
      "\(compared) compared, not idempotent: \(notIdempotent)")
    #expect(repainted > 0)
    #expect(failures.isEmpty, "\(failures.count): \(failures.prefix(20))")
    #expect(Set(StepKind.allCases).subtracting(replayedKinds).isEmpty)
  }

  @Test func eachSyntheticDocumentReplaysItsStepKindAsAFullResolutionPaints() {
    for (kind, data) in Self.syntheticDocuments {
      let outcome = Self.compare(data)

      guard case .compared(let differences, let repaintedCanvases, let kinds) = outcome else {
        Issue.record("\(kind): \(outcome)")
        continue
      }
      #expect(kinds.contains(kind), "\(kind)")
      #expect(repaintedCanvases > 0, "\(kind)")
      #expect(differences.isEmpty, "\(kind): \(differences)")
    }
  }

  @Test(arguments: ParsedPaintInputSlot.allCases)
  func aWidthReadInEachPaintSlotRepaintsAsAFullResolution(slot: ParsedPaintInputSlot) throws {
    let slotDocument = try #require(Self.slotDocuments[slot])

    let outcome = Self.compare(slotDocument)

    guard case .compared(let differences, let repaintedCanvases, _) = outcome else {
      Issue.record("\(outcome)")
      return
    }
    #expect(repaintedCanvases > 0)
    #expect(differences.isEmpty, "\(differences)")
  }

  // MARK: Synthetic documents

  /// The bound box, the value holding its width, and the canvas drawing what it reaches.
  private static let boxID = 5
  private static let boxWidthID = 90
  private static let canvasID = 16

  /// A document binding the box's width, then `values`, then the box beside a canvas of `draws`.
  private static func syntheticDocument(
    values: (Writer) -> Void, draws: (Writer) -> Void
  ) -> Data {
    ResolutionTestDocument.data(side: ResolutionTestDocument.largeSide) { document in
      document.componentWidth(of: boxID, into: boxWidthID)
      values(document)
      document.root { root in
        root.box(componentID: boxID)
        root.canvas(componentID: canvasID, draws)
      }
    }
  }

  /// For each step kind the corpus does not replay, a document whose canvas reads a value the box's
  /// width reaches through that kind; a kind with no inputs writes over a value the width reached.
  static let syntheticDocuments: [StepKind: Data] = {
    let textID = 100
    let lengthID = 101
    let mapID = 102
    let lookupID = 103
    let listID = 104
    let positionID = 105
    let colorID = 106
    let blackID = 107
    let whiteID = 108
    let fractionID = 109
    let attributeID = 110
    let bitmapID = 111
    let matrixID = 112
    let instantID = 113
    let firstOutputID = 114
    let secondOutputID = 115
    let fractionScale: Float = 100
    let listEntries = [10, 20, 30, 40]
    let positionScale: Float = 20
    let opaqueBlack: UInt32 = 0xff00_0000
    let opaqueWhite: UInt32 = 0xffff_ffff
    /// Two colours a theme picks between; any two distinct colours do.
    let light: UInt32 = 0xff33_6699
    let dark: UInt32 = 0xff99_6633
    let blendsTheWidth: (Writer) -> Void = { document in
      document.colorConstant(blackID, opaqueBlack)
      document.colorConstant(whiteID, opaqueWhite)
      document.floatExpression(
        fractionID, [.variable(boxWidthID), .literal(fractionScale), .divide])
      document.colorInterpolation(
        into: colorID, from: blackID, to: whiteID, at: .variable(fractionID))
    }
    let drawsTheAttribute: (Writer) -> Void = { $0.drawRect(widthFrom: attributeID) }
    let mapKey = "k"
    let epochStart: Int64 = 0
    /// The point (1, 0), so the first output is the translation's x plus one.
    let unitX: [Float] = [1, 0]
    return [
      .text: syntheticDocument(
        values: { $0.textFromFloat(textID, .variable(boxWidthID)) },
        draws: { $0.drawText(textID) }),
      .textLength: syntheticDocument(
        values: { document in
          document.textFromFloat(textID, .variable(boxWidthID))
          document.textLength(lengthID, of: textID)
        },
        draws: { $0.drawRect(widthFrom: lengthID) }),
      .dataMapLookup: syntheticDocument(
        values: { document in
          document.text(id: textID, mapKey)
          document.floatMap(into: mapID, key: mapKey, valueID: boxWidthID)
          document.dataMapLookup(into: lookupID, map: mapID, keyTextID: textID)
        },
        draws: { $0.drawRect(widthFrom: lookupID) }),
      .idLookup: syntheticDocument(
        values: { document in
          document.idList(listID, listEntries)
          document.floatExpression(
            positionID, [.variable(boxWidthID), .literal(positionScale), .divide])
          document.idLookup(lookupID, list: listID, index: .variable(positionID))
        },
        draws: { $0.drawRect(widthFrom: lookupID) }),
      .colorAttribute: syntheticDocument(
        values: { document in
          blendsTheWidth(document)
          document.colorAttribute(
            attributeID, of: colorID, NativeSwiftColorAttributeType.brightness)
        },
        draws: drawsTheAttribute),
      .colorTheme: syntheticDocument(
        values: { document in
          blendsTheWidth(document)
          document.colorTheme(colorID, light: light, dark: dark)
          document.colorAttribute(
            attributeID, of: colorID, NativeSwiftColorAttributeType.brightness)
        },
        draws: drawsTheAttribute),
      .imageSize: syntheticDocument(
        values: { document in
          document.componentOffscreenBuffer(bitmapID)
          document.floatExpression(attributeID, [.variable(boxWidthID)])
          document.imageWidth(attributeID, of: bitmapID)
        },
        draws: drawsTheAttribute),
      .timeAttribute: syntheticDocument(
        values: { document in
          document.u8(NativeSwiftWireOpcode.dataLong).int(instantID).int64(epochStart)
          document.floatExpression(attributeID, [.variable(boxWidthID)])
          document.timeAttribute(attributeID, NativeSwiftTimeAttributeType.second, of: instantID)
        },
        draws: drawsTheAttribute),
      .matrixVectorMath: syntheticDocument(
        values: { document in
          document.matrixTranslate(matrixID, x: .variable(boxWidthID), y: .literal(0))
          document.multiply(matrixID, by: unitX, into: [firstOutputID, secondOutputID])
        },
        draws: { $0.drawRect(widthFrom: firstOutputID) }),
      .constant: syntheticDocument(
        values: { _ in },
        draws: { canvas in
          canvas.floatExpression(attributeID, [.variable(boxWidthID)])
          canvas.floatConstant(attributeID, positionScale)
          canvas.drawRect(widthFrom: attributeID)
        }),
      .runAction: syntheticDocument(
        values: { document in
          document.floatExpression(
            positionID, [.variable(boxWidthID), .literal(positionScale), .divide])
        },
        draws: { canvas in
          canvas.runAction { $0.setFloat(attributeID, toExpression: positionID) }
          canvas.drawRect(widthFrom: attributeID)
        }),
      // A draw is a step only when a later step writes what it reads.
      .draw: syntheticDocument(
        values: { _ in },
        draws: { canvas in
          canvas.floatExpression(attributeID, [.variable(boxWidthID)])
          canvas.drawRect(widthFrom: attributeID)
          canvas.floatExpression(attributeID, [.literal(positionScale)])
        }),
    ]
  }()

  /// For each slot of `ParsedDrawCommand.forEachPaintInput`, a canvas reading the box's width
  /// only through that slot.
  static let slotDocuments: [ParsedPaintInputSlot: Data] = {
    let colorID = 106
    let blackID = 107
    let whiteID = 108
    let fractionID = 109
    let bitmapID = 111
    let matrixID = 112
    let textID = 100
    let fractionScale: Float = 100
    let anyEdge: Float = 10
    let anyColor: UInt32 = 0xff33_6699
    let drawsARect: (Writer) -> Void = {
      $0.drawRect(left: .literal(0), top: .literal(0), right: .literal(anyEdge))
    }
    func painted(_ paintWords: [Int]) -> (Writer) -> Void {
      { canvas in
        canvas.paintValues(paintWords)
        drawsARect(canvas)
      }
    }
    let widthWord = FloatWord.variable(boxWidthID).wireWord
    let (noColorIDs, noStops) = (0, 0)
    let oneLiteralColor = 1
    /// A paint command word and a gradient's meta word carry their second field in the high half.
    let highHalfShift = 16
    let sweepGradient =
      NativeSwiftPaintCommand.gradient | NativeSwiftPaintGradientKind.sweep << highHalfShift
    let opaqueBlack: UInt32 = 0xff00_0000
    let opaqueWhite: UInt32 = 0xffff_ffff
    return [
      .geometry: syntheticDocument(values: { _ in }, draws: { $0.drawRect(widthFrom: boxWidthID) }),
      .paintScalars: syntheticDocument(
        values: { _ in }, draws: painted([NativeSwiftPaintCommand.strokeWidth, widthWord])),
      .paintColors: syntheticDocument(
        values: { document in
          document.colorConstant(blackID, opaqueBlack)
          document.colorConstant(whiteID, opaqueWhite)
          document.floatExpression(
            fractionID, [.variable(boxWidthID), .literal(fractionScale), .divide])
          document.colorInterpolation(
            into: colorID, from: blackID, to: whiteID, at: .variable(fractionID))
        },
        draws: painted([NativeSwiftPaintCommand.colorID, colorID])),
      .gradient: syntheticDocument(
        values: { _ in },
        draws: painted([
          sweepGradient, noColorIDs << highHalfShift | oneLiteralColor, argbWord(anyColor), noStops,
          widthWord, Writer.literal(0),
        ])),
      .shaderMatrix: syntheticDocument(
        values: { $0.matrixTranslate(matrixID, x: .variable(boxWidthID), y: .literal(0)) },
        draws: painted([NativeSwiftPaintCommand.shaderMatrix, Writer.nanReference(matrixID)])),
      .path: syntheticDocument(
        values: { $0.pathData(Int(laidOut.width), lineTo: anyEdge) },
        draws: { $0.drawPath(selectedBy: boxWidthID) }),
      .image: syntheticDocument(
        values: { $0.componentOffscreenBuffer(bitmapID) },
        draws: { $0.drawBitmap(bitmapID, right: .variable(boxWidthID), describedBy: 0) }),
      .imageDescription: syntheticDocument(
        values: { document in
          document.textFromFloat(textID, .variable(boxWidthID))
          document.componentOffscreenBuffer(bitmapID)
        },
        draws: { $0.drawBitmap(bitmapID, right: .literal(anyEdge), describedBy: textID) }),
      .text: syntheticDocument(
        values: { $0.textFromFloat(textID, .variable(boxWidthID)) },
        draws: { $0.drawText(textID) }),
      .offscreenTarget: syntheticDocument(
        values: { $0.componentOffscreenBuffer(bitmapID) },
        draws: { $0.capture(componentNamedBy: boxWidthID, into: bitmapID) }),
    ]
  }()
}

extension Writer {
  /// `PAINT_VALUES` of `paintWords`: each command word followed by its arguments.
  func paintValues(_ paintWords: [Int]) {
    u8(NativeSwiftWireOpcode.paintValues).int(paintWords.count)
    for paintWord in paintWords { int(paintWord) }
  }

  /// `PATH_DATA` at `pathID`: a move to the origin and a line to (`end`, `end`).
  func pathData(_ pathID: Int, lineTo end: Float) {
    let linePadding = [0, 0]
    let words =
      [Writer.nanReference(NativeSwiftPathCommand.move), Writer.literal(0), Writer.literal(0)]
      + [Writer.nanReference(NativeSwiftPathCommand.line)] + linePadding
      + [Writer.literal(end), Writer.literal(end)]
    u8(NativeSwiftWireOpcode.dataPath).int(pathID).int(words.count)
    for pathWord in words { int(pathWord) }
  }

  /// `DRAW_PATH` of the path whose id the integer at `valueID` holds.
  func drawPath(selectedBy valueID: Int) {
    u8(NativeSwiftWireOpcode.drawPath).int(NativeSwiftPaintOperationID.pointerDereference | valueID)
  }

  /// `DRAW_BITMAP` of `bitmapID` from the origin to `right`, described by the text at
  /// `descriptionID` (0 for none).
  func drawBitmap(_ bitmapID: Int, right: FloatWord, describedBy descriptionID: Int) {
    let anyBottom: Float = 10
    u8(NativeSwiftWireOpcode.drawBitmap).int(bitmapID).float(0).float(0).int(right.wireWord)
      .float(anyBottom).int(descriptionID)
  }

  /// `ColorTheme` of `colorID` with no colour group, so the fallbacks are its colours.
  fileprivate func colorTheme(_ colorID: Int, light: UInt32, dark: UInt32) {
    let (noGroup, noIndex) = (0, 0)
    u8(NativeSwiftWireOpcode.colorTheme).int(colorID).int(noGroup).u16(noIndex).u16(noIndex)
      .int(argbWord(light)).int(argbWord(dark))
  }

  /// `TimeAttribute`: field `type` of the instant the long at `instantID` holds, no arguments.
  func timeAttribute(_ outputID: Int, _ type: Int, of instantID: Int) {
    let noArguments = 0
    u8(NativeSwiftWireOpcode.attributeTime).int(outputID).int(instantID).u16(type)
      .u16(noArguments)
  }
}
