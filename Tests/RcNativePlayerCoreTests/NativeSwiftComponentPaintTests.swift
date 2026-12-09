import Foundation
import Testing

@testable @_spi(Conformance) @_spi(LayoutAnimation) import RcNativePlayerCore

/// `paintCommands(shownComponents:)` paints a canvas as a full resolution at the shown size would
/// (AndroidX eea249910d72 Component.java:842-845, CoreDocument.java:2298-2308).
@Suite struct NativeSwiftComponentPaintTests {
  /// The box whose size the documents bind, the value holding its width, and the canvas drawing.
  private static let boxID = 5
  private static let boxWidthID = 90
  private static let canvasID = 16
  /// The box's size as laid out, and the width it shows mid-animation.
  private static let laidOut = NativeSwiftMeasuredSize(width: 40, height: 40)
  private static let shownWidth: Float = 60
  private static var shown: NativeSwiftMeasuredSize {
    NativeSwiftMeasuredSize(width: shownWidth, height: laidOut.height)
  }

  /// A session over `values`, then a root holding the box and a canvas of `draws`, resolved once
  /// with the box at `laidOut` size.
  private static func laidOutSession(
    boxSize: NativeSwiftMeasuredSize = laidOut, values: (Writer) -> Void,
    canvas draws: (Writer) -> Void
  ) throws -> NativeSwiftDocumentSession {
    let session = try NativeSwiftDocumentSession.open(
      data: ResolutionTestDocument.data(side: ResolutionTestDocument.largeSide) { document in
        values(document)
        document.root { root in
          root.box(componentID: boxID)
          root.canvas(componentID: canvasID, draws)
        }
      })
    _ = try session.snapshot(measuredComponents: [boxID: boxSize])
    return session
  }

  /// The canvas commands `paintCommands` gives with the box at `size`.
  private static func shownPaint(
    _ session: NativeSwiftDocumentSession, boxAt size: NativeSwiftMeasuredSize = shown
  ) throws -> [NativeSwiftDrawCommandSnapshot] {
    try #require(try session.paintCommands(shownComponents: [boxID: size])[canvasID])
  }

  /// The control: the canvas commands of a full resolution of a copy of `session` with the box
  /// laid out at `size`.
  private static func fullResolutionPaint(
    _ session: NativeSwiftDocumentSession, boxAt size: NativeSwiftMeasuredSize = shown
  ) throws -> [NativeSwiftDrawCommandSnapshot] {
    let snapshot = try session.detachedCopy().snapshot(measuredComponents: [boxID: size])
    return try #require(snapshot.root.children.first { $0.componentID == canvasID }).commands
  }

  /// The right edges of the rects drawn from x 0: their widths.
  private static func rectWidths(_ commands: [NativeSwiftDrawCommandSnapshot]) -> [Float] {
    let rightEdge = 2
    return commands.filter { $0.kind == NativeSwiftDrawKind.rect }.map { $0.values[rightEdge] }
  }

  /// A one-second linear tween.
  private static let linearTween = [
    Writer.literal(1), Int(NativeSwiftFloatEasingType.cubicLinear.rawValue),
  ]

  /// A map entry that is the box's width, under a fixed key or under the width written as text.
  enum MapKey: CaseIterable { case fixed, widthAsText }

  @Test(arguments: MapKey.allCases)
  func aDataMapLookupOverTheWidthPaintsTheShownWidth(key: MapKey) throws {
    let keyTextID = 72
    let mapID = 70
    let lookupID = 73
    let session = try Self.laidOutSession(
      values: { document in
        document.componentWidth(of: Self.boxID, into: Self.boxWidthID)
        switch key {
        case .fixed:
          document.text(id: keyTextID, "k")
          document.floatMap(into: mapID, key: "k", valueID: Self.boxWidthID)
        case .widthAsText:
          let laidOutWidthID = 74
          document.floatConstant(laidOutWidthID, Self.laidOut.width)
          document.textFromFloat(keyTextID, .variable(Self.boxWidthID))
          let (laidOutKey, shownKey) = (Int(Self.laidOut.width), Int(Self.shownWidth))
          document.floatMap(
            into: mapID, entries: ["\(laidOutKey)": laidOutWidthID, "\(shownKey)": Self.boxWidthID])
        }
        document.dataMapLookup(into: lookupID, map: mapID, keyTextID: keyTextID)
      },
      canvas: { $0.drawRect(widthFrom: lookupID) })

    let paint = try Self.shownPaint(session)

    #expect(Self.rectWidths(paint) == [Self.shownWidth])
    #expect(paint == (try Self.fullResolutionPaint(session)))
  }

  @Test func aCaptureNamingItsComponentByTheWidthCapturesTheShownOne() throws {
    let bufferID = 20
    let session = try Self.laidOutSession(
      values: { document in
        document.componentWidth(of: Self.boxID, into: Self.boxWidthID)
        document.componentOffscreenBuffer(bufferID)
      },
      canvas: { $0.capture(componentNamedBy: Self.boxWidthID, into: bufferID) })

    let paint = try Self.shownPaint(session)

    let captured = paint.compactMap { $0.offscreenTarget?.targetComponentID }
    #expect(captured == [Int(Self.shownWidth)])
    #expect(paint == (try Self.fullResolutionPaint(session)))
  }

  @Test func anUnreadExpressionThatFailsAtTheShownWidthLeavesThePaint() throws {
    let unreadID = 81
    let session = try Self.laidOutSession(
      values: { document in
        document.componentWidth(of: Self.boxID, into: Self.boxWidthID)
        // 1 / (width - 60): a division by zero at the shown width.
        document.floatExpression(
          unreadID,
          [.literal(1), .variable(Self.boxWidthID), .literal(Self.shownWidth), .subtract, .divide])
      },
      canvas: { $0.drawRect(widthFrom: Self.boxWidthID) })

    let paint = try Self.shownPaint(session)

    #expect(Self.rectWidths(paint) == [Self.shownWidth])
  }

  /// Two component values writing one id, in either order.
  enum BindingOrder: CaseIterable { case widthThenHeight, heightThenWidth }

  @Test(arguments: BindingOrder.allCases)
  func theLaterComponentValueOfOneIDWins(order: BindingOrder) throws {
    let laidOutBox = NativeSwiftMeasuredSize(width: 80, height: 120)
    let shownBox = NativeSwiftMeasuredSize(width: Self.shownWidth, height: laidOutBox.height)
    let session = try Self.laidOutSession(
      boxSize: laidOutBox,
      values: { document in
        switch order {
        case .widthThenHeight:
          document.componentWidth(of: Self.boxID, into: Self.boxWidthID)
          document.componentHeight(of: Self.boxID, into: Self.boxWidthID)
        case .heightThenWidth:
          document.componentHeight(of: Self.boxID, into: Self.boxWidthID)
          document.componentWidth(of: Self.boxID, into: Self.boxWidthID)
        }
      },
      canvas: { $0.drawRect(widthFrom: Self.boxWidthID) })

    let paint = try Self.shownPaint(session, boxAt: shownBox)

    let laterBinding = order == .widthThenHeight ? shownBox.height : shownBox.width
    #expect(Self.rectWidths(paint) == [laterBinding])
    #expect(paint == (try Self.fullResolutionPaint(session, boxAt: shownBox)))
  }

  /// An animated float and a plain expression writing one id, in either order.
  enum WriterOrder: CaseIterable { case expressionThenAnimated, animatedThenExpression }

  @Test(arguments: WriterOrder.allCases)
  func theLaterWriterOfOneIDWinsOverAnAnimatedFloat(order: WriterOrder) throws {
    let sharedID = 73
    let animatedTarget: Float = 99
    let session = try Self.laidOutSession(
      values: { document in
        document.componentWidth(of: Self.boxID, into: Self.boxWidthID)
        let writers = [
          { document.floatExpression(sharedID, [.variable(Self.boxWidthID)]) },
          {
            document.animatedFloat(
              sharedID, .literal(animatedTarget), animation: Self.linearTween)
          },
        ]
        for write in order == .expressionThenAnimated ? writers : writers.reversed() { write() }
      },
      canvas: { $0.drawRect(widthFrom: sharedID) })

    let paint = try Self.shownPaint(session)

    let laterWriter = order == .expressionThenAnimated ? animatedTarget : Self.shownWidth
    #expect(Self.rectWidths(paint) == [laterWriter])
    #expect(paint == (try Self.fullResolutionPaint(session)))
  }

  @Test func paintingTheShownSizeLeavesTheSessionAsLaidOut() throws {
    let formattedID = 72
    let doubledID = 91
    let session = try Self.laidOutSession(
      values: { document in
        document.componentWidth(of: Self.boxID, into: Self.boxWidthID)
        document.textFromFloat(formattedID, .variable(Self.boxWidthID))
        document.floatExpression(doubledID, [.variable(Self.boxWidthID), .literal(2), .multiply])
      },
      canvas: { canvas in
        canvas.drawText(formattedID)
        canvas.drawRect(widthFrom: doubledID)
      })
    let before = session.currentValues()

    _ = try Self.shownPaint(session)

    let after = session.currentValues()
    #expect(after.floats.mapValues(\.bitPattern) == before.floats.mapValues(\.bitPattern))
    #expect(after.integers == before.integers)
    #expect(after.texts == before.texts)
    #expect(after.colors == before.colors)
    let next = try session.snapshot(measuredComponents: [Self.boxID: Self.laidOut])
    #expect(next.drawnWidths == [Self.laidOut.width * 2])
  }

  @Test func anAnimatedFloatMidAnimationKeepsItsEasedValueAndClock() throws {
    let animatedID = 59
    let session = try Self.laidOutSession(
      values: { document in
        document.componentWidth(of: Self.boxID, into: Self.boxWidthID)
        document.animatedFloat(animatedID, .variable(Self.boxWidthID), animation: Self.linearTween)
      },
      canvas: { canvas in
        canvas.drawRect(widthFrom: animatedID)
        canvas.drawRect(widthFrom: Self.boxWidthID)
      })
    // The width grows at `tweenStart`, so the one-second linear tween is halfway at `halfway`.
    let grownBox = NativeSwiftMeasuredSize(width: 80, height: Self.laidOut.height)
    let tweenStart = 1.0
    let halfwayFraction: Float = 0.5
    let threeQuartersFraction: Float = 0.75
    let halfway = tweenStart + Double(halfwayFraction)
    let threeQuarters = tweenStart + Double(threeQuartersFraction)
    func tweenedWidth(at fraction: Float) -> Float {
      Self.laidOut.width + (grownBox.width - Self.laidOut.width) * fraction
    }
    _ = try session.snapshot(timeSeconds: tweenStart, measuredComponents: [Self.boxID: grownBox])
    _ = try session.snapshot(timeSeconds: halfway, measuredComponents: [Self.boxID: grownBox])

    let paint = try Self.shownPaint(session)

    #expect(Self.rectWidths(paint) == [tweenedWidth(at: halfwayFraction), Self.shownWidth])
    let later = try session.snapshot(
      timeSeconds: threeQuarters, measuredComponents: [Self.boxID: grownBox])
    #expect(later.drawnWidths == [tweenedWidth(at: threeQuartersFraction), grownBox.width])
  }

  /// A float a document action wrote, plain or animated.
  enum OverriddenFloat: CaseIterable { case plain, animated }

  @Test(arguments: OverriddenFloat.allCases)
  func aFloatAnActionWroteKeepsTheWrittenValue(kind: OverriddenFloat) throws {
    let overriddenID = 75
    let written: Float = 7
    let session = try NativeSwiftDocumentSession.open(
      data: ResolutionTestDocument.data(side: ResolutionTestDocument.largeSide) { document in
        document.componentWidth(of: Self.boxID, into: Self.boxWidthID)
        switch kind {
        case .plain: document.floatExpression(overriddenID, [.variable(Self.boxWidthID)])
        case .animated:
          document.animatedFloat(
            overriddenID, .variable(Self.boxWidthID), animation: Self.linearTween)
        }
        document.root { root in
          root.box(componentID: Self.boxID)
          root.clickableBox { $0.setFloat(overriddenID, to: written) }
          root.canvas(componentID: Self.canvasID) { $0.drawRect(widthFrom: overriddenID) }
        }
      })
    _ = try session.snapshot(measuredComponents: [Self.boxID: Self.laidOut])
    _ = try session.click(componentID: ResolutionTestDocument.clickBoxID, timeSeconds: 0)
    _ = try session.snapshot(measuredComponents: [Self.boxID: Self.laidOut])

    let paint = try Self.shownPaint(session)

    #expect(Self.rectWidths(paint) == [written])
  }
}

extension Writer {
  /// A component offscreen buffer for the component a redirect into it captures
  /// (`createOffscreenBitmap`: RAW8888, a placeholder 1x1, encoding 4, an empty payload).
  fileprivate func componentOffscreenBuffer(_ bitmapID: Int) {
    let placeholderSide = 1
    let emptyPayload = 0
    let halfWordBits = 16
    u8(NativeSwiftWireOpcode.dataBitmap).int(bitmapID)
      .int(NativeSwiftBitmapType.raw8888 << halfWordBits | placeholderSide)
      .int(NativeSwiftBitmapEncoding.componentOffscreenBuffer << halfWordBits | placeholderSide)
      .int(emptyPayload)
  }

  /// Draws the component whose id `[valueID]` holds into `bitmapID`, then returns to the canvas.
  fileprivate func capture(componentNamedBy valueID: Int, into bitmapID: Int) {
    let mainCanvas = NativeSwiftDrawToBitmapID.mainCanvas
    u8(NativeSwiftWireOpcode.drawToBitmap).int(bitmapID)
      .int(NativeSwiftDrawToBitmapMode.componentID).int(valueID)
    u8(NativeSwiftWireOpcode.drawContent)
    u8(NativeSwiftWireOpcode.drawToBitmap).int(mainCanvas).int(0).int(0)
  }
}
