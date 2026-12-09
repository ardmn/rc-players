import Foundation
import Testing

@testable @_spi(Conformance) @_spi(LayoutAnimation) import RcNativePlayerCore

/// While a box's size animates, AndroidX loads the shown width into its `ComponentValue` every
/// frame before painting (Component.java:842-846, CoreDocument.java:2433-2487@eea249910d72), so
/// every paint slot, selector and value step reading that width paints the shown width.
@Suite struct NativeSwiftSizeAnimationPaintSpecTests {
  typealias Spec = SizeAnimationPaintSpec

  /// The register a slot reads: the box's width plus `registerOffset`, so it equals no literal.
  private static let registerID = 91
  private static let registerOffset: Float = 0.25

  /// The value the register holds while the box shows `width` (FloatExpression.java:237-251).
  private static func register(atWidth width: Float) -> Float { width + registerOffset }

  private static func writeRegister(_ document: Writer) {
    document.floatExpression(
      registerID, [.variable(Spec.widthID), .literal(registerOffset), .add])
  }

  // MARK: (a) Each draw operation's float slots

  /// The literals the slots a case does not test hold: small, distinct, none near a width.
  private static let otherSlotLiterals: [Float] = [1, 2, 3, 4, 5, 6]

  /// A draw operation whose float slots `updateVariables` re-reads every paint.
  struct SlotCase: CustomTestStringConvertible, Sendable {
    let name: String
    /// The `NativeSwiftDrawKind` it draws as.
    let drawnKind: Int
    let slotCount: Int
    /// The AndroidX `updateVariables` that reads the slots, at eea249910d72.
    let rule: String
    /// Writes the operation with `slots`; `prepare` writes what it needs beforehand.
    let write: @Sendable (Writer, [FloatWord]) -> Void
    var prepare: @Sendable (Writer) -> Void = { _ in }

    var testDescription: String { name }
  }

  private static let slotTextID = 70
  private static let slotBitmapID = 73
  private static let slotBitmapSide = 2
  private static let noDescriptionID = 0

  /// A drawing operation of `opcode` followed by its float slots only.
  private static func floatsOnly(_ opcode: Int) -> @Sendable (Writer, [FloatWord]) -> Void {
    { document, slots in
      document.u8(opcode)
      for slot in slots { document.int(slot.wireWord) }
    }
  }

  static let slotCases: [SlotCase] = {
    typealias Op = NativeSwiftWireOpcode
    typealias Kind = NativeSwiftDrawKind
    let wholeText = (start: 0, toTheEnd: -1)
    return [
      SlotCase(
        name: "DrawRect", drawnKind: Kind.rect, slotCount: 4, rule: "DrawBase4.java:76-81",
        write: floatsOnly(Op.drawRect)),
      SlotCase(
        name: "DrawOval", drawnKind: Kind.oval, slotCount: 4, rule: "DrawBase4.java:76-81",
        write: floatsOnly(Op.drawOval)),
      SlotCase(
        name: "DrawLine", drawnKind: Kind.line, slotCount: 4, rule: "DrawBase4.java:76-81",
        write: floatsOnly(Op.drawLine)),
      SlotCase(
        name: "ClipRect", drawnKind: Kind.clipRect, slotCount: 4, rule: "DrawBase4.java:76-81",
        write: floatsOnly(Op.clipRect)),
      SlotCase(
        name: "MatrixScale", drawnKind: Kind.matrixScale, slotCount: 4,
        rule: "DrawBase4.java:76-81", write: floatsOnly(Op.matrixScale)),
      SlotCase(
        name: "DrawCircle", drawnKind: Kind.circle, slotCount: 3, rule: "DrawBase3.java:57-61",
        write: floatsOnly(Op.drawCircle)),
      SlotCase(
        name: "MatrixRotate", drawnKind: Kind.matrixRotate, slotCount: 3,
        rule: "DrawBase3.java:57-61", write: floatsOnly(Op.matrixRotate)),
      SlotCase(
        name: "MatrixTranslate", drawnKind: Kind.matrixTranslate, slotCount: 2,
        rule: "DrawBase2.java:51-54", write: floatsOnly(Op.matrixTranslate)),
      SlotCase(
        name: "MatrixSkew", drawnKind: Kind.matrixSkew, slotCount: 2,
        rule: "DrawBase2.java:51-54", write: floatsOnly(Op.matrixSkew)),
      SlotCase(
        name: "DrawRoundRect", drawnKind: Kind.roundRect, slotCount: 6,
        rule: "DrawBase6.java:66-73", write: floatsOnly(Op.drawRoundRect)),
      SlotCase(
        name: "DrawArc", drawnKind: Kind.arc, slotCount: 6, rule: "DrawBase6.java:66-73",
        write: floatsOnly(Op.drawArc)),
      SlotCase(
        name: "DrawSector", drawnKind: Kind.sector, slotCount: 6, rule: "DrawBase6.java:66-73",
        write: floatsOnly(Op.drawSector)),
      SlotCase(
        name: "DrawText x, y", drawnKind: Kind.text, slotCount: 2, rule: "DrawText.java:77-80",
        write: { document, slots in
          document.u8(Op.drawText).int(slotTextID).int(wholeText.start).int(wholeText.toTheEnd)
            .int(wholeText.start).int(wholeText.toTheEnd)
          for slot in slots { document.int(slot.wireWord) }
          document.u8(0)
        },
        prepare: { $0.text(id: slotTextID, "M") }),
      SlotCase(
        name: "DrawBitmap", drawnKind: Kind.bitmap, slotCount: 4, rule: "DrawBitmap.java:62-67",
        write: { document, slots in
          document.u8(Op.drawBitmap).int(slotBitmapID)
          for slot in slots { document.int(slot.wireWord) }
          document.int(noDescriptionID)
        },
        prepare: { $0.opaqueBitmap(slotBitmapID, side: slotBitmapSide) }),
    ]
  }()

  /// One slot of one case.
  struct Slot: CustomTestStringConvertible, Sendable {
    let operation: SlotCase
    let index: Int

    var testDescription: String { "\(operation.name) slot \(index)" }
  }

  static let slots = slotCases.flatMap { operation in
    (0..<operation.slotCount).map { Slot(operation: operation, index: $0) }
  }

  /// Every number a command exposes: its values, then its image's source and destination.
  private static func exposedNumbers(_ command: NativeSwiftDrawCommandSnapshot) -> [Float] {
    let imageEdges = command.image.map { image in
      [
        image.sourceLeft, image.sourceTop, image.sourceRight, image.sourceBottom,
        image.destinationLeft, image.destinationTop, image.destinationRight,
        image.destinationBottom,
      ]
    }
    return command.values + (imageEdges ?? [])
  }

  @Test(arguments: slots)
  func aSlotReadingTheWidthPaintsTheShownWidth(_ slot: Slot) throws {
    let slotWords = (0..<slot.operation.slotCount).map { index in
      index == slot.index
        ? FloatWord.variable(Self.registerID) : .literal(Self.otherSlotLiterals[index])
    }
    let session = try Spec.laidOutSession(
      values: { document in
        Self.writeRegister(document)
        slot.operation.prepare(document)
      },
      canvas: { slot.operation.write($0, slotWords) })
    let laidOut = try #require(
      Spec.laidOutCommands(session).first { $0.kind == slot.operation.drawnKind },
      "\(slot.operation.name) is drawn")
    let laidOutRegister = Self.register(atWidth: Spec.laidOutWidth)
    let slotPosition = try #require(
      Self.exposedNumbers(laidOut).firstIndex(of: laidOutRegister),
      "the laid-out frame shows the slot as \(laidOutRegister): \(Self.exposedNumbers(laidOut))")

    let painted = try #require(
      Spec.hostPaint(session, boxWidth: Spec.shownWidth).first {
        $0.kind == slot.operation.drawnKind
      })

    #expect(
      Self.exposedNumbers(painted)[slotPosition] == Self.register(atWidth: Spec.shownWidth),
      "\(slot.operation.rule)")
  }

  // MARK: (a) Selectors and descriptions

  /// Two paths whose second points differ, so a drawn path names which one it is.
  private static let narrowPathID = 7
  private static let widePathID = 8
  private static let narrowPathCorner: Float = 17
  private static let widePathCorner: Float = 33

  /// A width step that selects the narrow path below it and the wide one from it on.
  private static let pathSelectionStep: Float = 50

  @Test func aDrawPathSelectorPicksThePathOfTheShownWidth() throws {
    let listID = 40
    let indexID = 92
    let selectorID = 93
    let session = try Spec.laidOutSession(
      values: { document in
        document.polyline(
          Self.narrowPathID, through: [(0, 0), (Self.narrowPathCorner, Self.narrowPathCorner)])
        document.polyline(
          Self.widePathID, through: [(0, 0), (Self.widePathCorner, Self.widePathCorner)])
        document.idList(listID, [Self.narrowPathID, Self.widePathID])
        document.floatExpression(
          indexID, [.variable(Spec.widthID), .literal(Self.pathSelectionStep), .divide])
        document.idLookup(selectorID, list: listID, index: .variable(indexID))
      },
      canvas: { $0.drawPath(selectedBy: selectorID) })
    func corners(_ commands: [NativeSwiftDrawCommandSnapshot]) -> Set<Float> {
      Set(commands.filter { $0.kind == NativeSwiftDrawKind.path }.flatMap(\.path).flatMap(\.values))
    }
    try #require(Spec.laidOutWidth < Self.pathSelectionStep)
    try #require(Spec.shownWidth >= Self.pathSelectionStep)
    try #require(corners(Spec.laidOutCommands(session)).contains(Self.narrowPathCorner))

    let shownCorners = corners(try Spec.hostPaint(session, boxWidth: Spec.shownWidth))

    // IdLookup.java:142-145 picks the id at (int)(width / step); DrawPath dereferences it.
    #expect(shownCorners.contains(Self.widePathCorner), "drew \(shownCorners)")
    #expect(!shownCorners.contains(Self.narrowPathCorner))
  }

  @Test func aScaledBitmapsDescriptionIsTheShownWidthsText() throws {
    let bitmapID = 31
    let descriptionID = 72
    let bitmapSide = 2
    // Any destination: the test reads the description.
    let destinationSide: Float = 10
    let destination: [FloatWord] = [
      .literal(0), .literal(0), .literal(destinationSide), .literal(destinationSide),
    ]
    let session = try Spec.laidOutSession(
      values: { document in
        document.opaqueBitmap(bitmapID, side: bitmapSide)
        document.textFromFloat(descriptionID, .variable(Spec.widthID))
      },
      canvas: {
        $0.drawScaledBitmap(
          bitmapID, side: Float(bitmapSide), into: destination, describedBy: descriptionID)
      })
    func description(_ commands: [NativeSwiftDrawCommandSnapshot]) -> String? {
      commands.lazy.compactMap(\.image).first?.contentDescription
    }
    try #require(description(Spec.laidOutCommands(session)) == "\(Int(Spec.laidOutWidth))")

    let shown = description(try Spec.hostPaint(session, boxWidth: Spec.shownWidth))

    // DrawBitmapScaled.java:373-383 hands its description id to the paint; TextFromFloat
    // (TextFromFloat.java:282-305) wrote the shown width there this frame.
    #expect(shown == "\(Int(Spec.shownWidth))")
  }

  @Test func aTweenPathAtAFractionOfTheWidthPaintsTheShownFraction() throws {
    let fromPathID = 71
    let toPathID = 72
    let tweenID = 96
    // Any length; a height of 10 makes each tween step a whole tenth.
    let pathLength: Float = 10
    let toPathHeight: Float = 10
    // tween = width / 100: 0.4 laid out, 0.6 shown.
    let tweenPerWidth: Float = 100
    let (wholePathStart, wholePathEnd): (Float, Float) = (0, 1)
    let session = try Spec.laidOutSession(
      values: { document in
        document.polyline(fromPathID, through: [(0, 0), (pathLength, 0)])
        document.polyline(toPathID, through: [(0, toPathHeight), (pathLength, toPathHeight)])
        document.floatExpression(
          tweenID, [.variable(Spec.widthID), .literal(tweenPerWidth), .divide])
      },
      canvas: { canvas in
        canvas.u8(NativeSwiftWireOpcode.drawTweenPath).int(fromPathID).int(toPathID)
          .int(FloatWord.variable(tweenID).wireWord).float(wholePathStart).float(wholePathEnd)
      })
    // AndroidPaintContext.java:1597-1616 interpolates each path number linearly by the tween.
    func tweenedHeight(atWidth width: Float) -> Float { toPathHeight * width / tweenPerWidth }
    func pathNumbers(_ commands: [NativeSwiftDrawCommandSnapshot]) -> Set<Float> {
      Set(commands.flatMap(\.path).flatMap(\.values))
    }
    try #require(
      pathNumbers(Spec.laidOutCommands(session)).contains(tweenedHeight(atWidth: Spec.laidOutWidth))
    )

    let shown = pathNumbers(try Spec.hostPaint(session, boxWidth: Spec.shownWidth))

    // DrawTweenPath.java:58-62 re-reads the tween before it paints.
    #expect(shown.contains(tweenedHeight(atWidth: Spec.shownWidth)), "drew \(shown)")
  }

  // MARK: (b) Value steps between the width and the paint

  @Test func aTextFromTheWidthDrawsTheShownWidth() throws {
    let textID = 72
    let session = try Spec.laidOutSession(
      values: { $0.textFromFloat(textID, .variable(Spec.widthID)) },
      canvas: { $0.drawText(textID) })

    let painted = try Spec.hostPaint(session, boxWidth: Spec.shownWidth)

    let texts = painted.filter { $0.kind == NativeSwiftDrawKind.text }.map(\.text)
    #expect(texts == ["\(Int(Spec.shownWidth))"])
  }

  @Test func aTextLengthOfTheWidthsTextPaintsTheShownLength() throws {
    let textID = 72
    let lengthID = 80
    // Two digits laid out, three shown, so the length changes with the width.
    let threeDigitWidth: Float = 100
    let session = try Spec.laidOutSession(
      values: { document in
        document.textFromFloat(textID, .variable(Spec.widthID))
        document.u8(NativeSwiftWireOpcode.textLength).int(lengthID).int(textID)
      },
      canvas: { $0.drawRect(widthFrom: lengthID) })

    let painted = try Spec.hostPaint(session, boxWidth: threeDigitWidth)

    // TextLength.java:125-126 loads the length of the text the width was written as.
    let shownLength = Float("\(Int(threeDigitWidth))".count)
    #expect(Spec.rectRightEdges(painted) == [shownLength])
  }

  @Test func anIntegerExpressionOverTheWidthPaintsItsShownValue() throws {
    let integerID = 94
    let fractionalShownWidth: Float = 61.5
    let session = try Spec.laidOutSession(
      values: {
        $0.integerExpression(integerID, [.variable(Spec.widthID), .literal(1), .add])
      },
      canvas: { $0.drawRect(widthFrom: integerID) })

    let painted = try Spec.hostPaint(session, boxWidth: fractionalShownWidth)

    // The integer view of a float truncates (RemoteComposeState.java:302), the expression adds 1
    // (IntegerExpression.java:86-118), and its integer is read back as a float (:353).
    let shownValue = Float(Int(fractionalShownWidth) + 1)
    #expect(Spec.rectRightEdges(painted) == [shownValue])
  }

  // MARK: (f) ImageLayout properties derived from the size

  @Test func anImagesAlphaFromTheWidthPaintsTheShownAlpha() throws {
    let imageID = 30
    let bitmapID = 31
    let alphaID = 95
    let imageSide: Float = 20
    let bitmapSide = 2
    // alpha = width / 100: 0.4 laid out, 0.6 shown.
    let alphaPerWidth: Float = 100
    let session = try Spec.laidOutSession(
      values: { document in
        document.opaqueBitmap(bitmapID, side: bitmapSide)
        document.floatExpression(
          alphaID, [.variable(Spec.widthID), .literal(alphaPerWidth), .divide])
      },
      canvas: { _ in },
      besideTheCanvas: { root in
        root.image(
          componentID: imageID, bitmapID: bitmapID, alpha: .variable(alphaID), width: imageSide,
          height: imageSide)
      })
    func bitmapAlpha(_ commands: [NativeSwiftDrawCommandSnapshot]) -> Float? {
      commands.first { $0.image != nil }?.alpha
    }
    try #require(
      bitmapAlpha(Spec.laidOutCommands(session, of: imageID)) == Spec.laidOutWidth / alphaPerWidth)

    let shown = bitmapAlpha(try Spec.hostPaint(session, of: imageID, boxWidth: Spec.shownWidth))

    // ImageLayout re-reads its alpha when dirty (ImageLayout.java:76, LayoutComponent.java:617-622)
    // and paints the bitmap at it (ImageLayout.java:181-197).
    #expect(shown == Spec.shownWidth / alphaPerWidth)
  }
}
