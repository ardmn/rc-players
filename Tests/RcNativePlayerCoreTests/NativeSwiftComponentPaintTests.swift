import Foundation
import Testing

@testable @_spi(Conformance) @_spi(LayoutAnimation) @_spi(RemoteComposeController) import RcNativePlayerCore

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

  /// A second canvas, beside the one drawing the box's width.
  private static let neighbourCanvasID = 17

  /// A session and the snapshot it laid out.
  private struct LaidOut {
    let session: NativeSwiftDocumentSession
    let snapshot: NativeSwiftDocumentSnapshot

    /// The commands the snapshot drew in canvas `componentID`.
    func commands(of componentID: Int) throws -> [NativeSwiftDrawCommandSnapshot] {
      try #require(snapshot.root.children.first { $0.componentID == componentID }).commands
    }

    /// What a host draws in canvas `componentID` with the box at `size`: the paint pass's commands,
    /// else the laid-out ones.
    func hostPaint(
      of componentID: Int, boxAt size: NativeSwiftMeasuredSize
    ) throws -> [NativeSwiftDrawCommandSnapshot] {
      let shownPaint = try session.paintCommands(shownComponents: [boxID: size])
      return try shownPaint[componentID] ?? commands(of: componentID)
    }
  }

  /// A session over `values`, then a root holding what `beside` writes, the box, a canvas of
  /// `draws` and, when given, a neighbour canvas, resolved once with the box at `boxSize`.
  private static func laidOut(
    boxSize: NativeSwiftMeasuredSize = laidOut, values: (Writer) -> Void,
    beside: (Writer) -> Void = { _ in }, canvas draws: (Writer) -> Void,
    neighbour: ((Writer) -> Void)? = nil
  ) throws -> LaidOut {
    let session = try NativeSwiftDocumentSession.open(
      data: ResolutionTestDocument.data(side: ResolutionTestDocument.largeSide) { document in
        values(document)
        document.root { root in
          beside(root)
          root.box(componentID: boxID)
          root.canvas(componentID: canvasID, draws)
          if let neighbour { root.canvas(componentID: neighbourCanvasID, neighbour) }
        }
      })
    let snapshot = try session.snapshot(measuredComponents: [boxID: boxSize])
    return LaidOut(session: session, snapshot: snapshot)
  }

  /// `laidOut`'s session.
  private static func laidOutSession(
    boxSize: NativeSwiftMeasuredSize = laidOut, values: (Writer) -> Void,
    canvas draws: (Writer) -> Void
  ) throws -> NativeSwiftDocumentSession {
    try laidOut(boxSize: boxSize, values: values, canvas: draws).session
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

  /// Shown widths whose product with a scale rounds differently from the laid-out one.
  @Test(arguments: [Float(58.28853), 76.82935])
  func aStepReadsTheOperandAsItWasBeforeALaterStepWroteIt(shownWidth: Float) throws {
    let scaleID = 72
    let productID = 73
    let (scaleAtRead, scaleWrittenLater): (Float, Float) = (3, 5)
    let session = try Self.laidOutSession(
      values: { document in
        document.componentWidth(of: Self.boxID, into: Self.boxWidthID)
        document.floatExpression(scaleID, [.literal(scaleAtRead)])
        document.floatExpression(
          productID, [.variable(Self.boxWidthID), .variable(scaleID), .multiply])
        document.floatExpression(scaleID, [.literal(scaleWrittenLater)])
      },
      canvas: { canvas in
        canvas.drawRect(widthFrom: productID)
        canvas.drawRect(widthFrom: scaleID)
      })
    let shownBox = NativeSwiftMeasuredSize(width: shownWidth, height: Self.laidOut.height)

    let paint = try Self.shownPaint(session, boxAt: shownBox)

    #expect(Self.rectWidths(paint) == [shownWidth * scaleAtRead, scaleWrittenLater])
    #expect(paint == (try Self.fullResolutionPaint(session, boxAt: shownBox)))
  }

  @Test func aPathPickedByTheWidthIsThePathOfTheShownWidth() throws {
    // Each path ends at the width that picks it.
    let (laidOutEnd, shownEnd) = (Self.laidOut.width, Self.shownWidth)
    let session = try Self.laidOutSession(
      values: { document in
        document.componentWidth(of: Self.boxID, into: Self.boxWidthID)
        document.pathData(Int(Self.laidOut.width), lineTo: laidOutEnd)
        document.pathData(Int(Self.shownWidth), lineTo: shownEnd)
      },
      canvas: { $0.drawPath(selectedBy: Self.boxWidthID) })

    let paint = try Self.shownPaint(session)

    let lineEnds = paint.compactMap { $0.path.last?.values.last }
    #expect(lineEnds == [shownEnd])
    #expect(paint == (try Self.fullResolutionPaint(session)))
  }

  @Test func aBitmapDescribedByTheWidthIsDescribedByTheShownWidth() throws {
    let bitmapID = 50
    let descriptionID = 91
    let session = try Self.laidOutSession(
      values: { document in
        document.componentWidth(of: Self.boxID, into: Self.boxWidthID)
        document.textFromFloat(descriptionID, .variable(Self.boxWidthID))
        document.componentOffscreenBuffer(bitmapID)
      },
      canvas: {
        $0.drawBitmap(bitmapID, right: .literal(Self.shownWidth), describedBy: descriptionID)
      })

    let paint = try Self.shownPaint(session)

    let descriptions = paint.compactMap { $0.image?.contentDescription }
    #expect(descriptions == ["\(Int(Self.shownWidth))"])
    #expect(paint == (try Self.fullResolutionPaint(session)))
  }

  @Test func stepsReadingTheWidthThatNoCanvasReadsAreNotReplayed() throws {
    let unreadCounts = [0, 100]
    let replayedSteps = try unreadCounts.map { unreadCount in
      try Self.laidOutSession(
        values: { document in
          document.componentWidth(of: Self.boxID, into: Self.boxWidthID)
          let firstUnreadID = 200
          for unreadID in firstUnreadID..<(firstUnreadID + unreadCount) {
            document.floatExpression(
              unreadID, [.variable(Self.boxWidthID), .literal(2), .multiply])
          }
        },
        canvas: { $0.drawRect(widthFrom: Self.boxWidthID) }
      ).document.componentPaintPlan.shownSizeSteps.filter { !$0.isCanvasRead }.count
    }

    #expect(replayedSteps == [0, 0])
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

  /// What a host can observe of a session: its value tables and written named values, then the
  /// next frame's draws with the box grown, then a paint of that frame.
  private struct ObservedSession: Equatable {
    let floatBits: [Int: UInt32]
    let integers: [Int: Int]
    let texts: [Int: String]
    let colors: [Int: UInt32]
    let writtenNames: [String]
    let writtenValues: [NativeSwiftNamedValue]
    let nextDraws: [NativeSwiftDrawCommandSnapshot]
    let nextNeedsFrames: Bool
    let nextPaint: [Int: [NativeSwiftDrawCommandSnapshot]]

    init(_ session: NativeSwiftDocumentSession) throws {
      let grownBox = NativeSwiftMeasuredSize(width: 80, height: laidOut.height)
      let nextFrameSeconds = 0.5
      let values = session.currentValues()
      (floatBits, integers) = (values.floats.mapValues(\.bitPattern), values.integers)
      (texts, colors) = (values.texts, values.colors)
      let written = session.writtenNamedValues()
      (writtenNames, writtenValues) = (written.map(\.name), written.map(\.value))
      let next = try session.snapshot(
        timeSeconds: nextFrameSeconds, measuredComponents: [boxID: grownBox])
      (nextDraws, nextNeedsFrames) = (next.allDrawCommands, next.needsContinuousFrames)
      nextPaint = try session.paintCommands(shownComponents: [boxID: shown])
    }
  }

  @Test func paintingTwiceLeavesTheSessionAsOneThatNeverPainted() throws {
    let doubledID = 91
    let countID = 94
    let formattedID = 72
    let easedID = 59
    let laidOut = try Self.laidOut(
      values: { document in
        document.componentWidth(of: Self.boxID, into: Self.boxWidthID)
        document.floatExpression(doubledID, [.variable(Self.boxWidthID), .literal(2), .multiply])
        document.integerExpression(countID, [.variable(Self.boxWidthID), .literal(1), .add])
        document.textFromFloat(formattedID, .variable(Self.boxWidthID))
        document.animatedFloat(easedID, .variable(Self.boxWidthID), animation: Self.linearTween)
      },
      canvas: { canvas in
        canvas.drawRect(widthFrom: doubledID)
        canvas.drawRect(widthFrom: countID)
        canvas.drawText(formattedID)
        canvas.drawRect(widthFrom: easedID)
      })
    let neverPainted = laidOut.session.detachedCopy()
    let narrowerBox = NativeSwiftMeasuredSize(width: 25, height: Self.laidOut.height)

    _ = try laidOut.session.paintCommands(shownComponents: [Self.boxID: Self.shown])
    _ = try laidOut.session.paintCommands(shownComponents: [Self.boxID: narrowerBox])

    #expect(try ObservedSession(laidOut.session) == ObservedSession(neverPainted))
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

  /// A matrix product writing [shared], which the width also writes, is replayed by the paint
  /// pass; its side output [x] is assigned again before the draw. The draw reads that assignment,
  /// 50, as AndroidX applies operations in wire order (CanvasLayout.java:214-229@eea249910d72).
  @Test func aDrawReadsAnAssignmentAfterAReplayedSideOutput() throws {
    let matrixID = 20
    let sharedID = 30
    let sideOutputID = 31
    // Four distinct widths, apart from the box's, so each rect names its writer.
    let sharedOutput: Float = 10
    let sideOutput: Float = 20
    let assigned: Float = 50
    let laterAssigned: Float = 80
    let session = try Self.laidOutSession(
      values: { $0.componentWidth(of: Self.boxID, into: Self.boxWidthID) },
      canvas: { canvas in
        canvas.floatExpression(sharedID, [.variable(Self.boxWidthID)])
        canvas.matrixTranslate(matrixID, x: .literal(sharedOutput), y: .literal(sideOutput))
        canvas.multiply(matrixID, by: [0, 0], into: [sharedID, sideOutputID])
        canvas.floatExpression(sideOutputID, [.literal(assigned)])
        canvas.drawRect(widthFrom: sideOutputID)
        canvas.drawRect(widthFrom: sharedID)
        canvas.floatExpression(sideOutputID, [.literal(laterAssigned)])
      })

    let paint = try Self.shownPaint(session)

    #expect(Self.rectWidths(paint) == [assigned, sharedOutput])
    #expect(paint == (try Self.fullResolutionPaint(session)))
  }

  /// A host write after the frame shows from the next frame: a paint before it draws the frame's
  /// value in every reader, the PaintData's stroke width and the rect alike (decided 2026-12-10).
  @Test func aHostWriteAfterTheFrameShowsInTheNextFrameNotTheShownPaint() throws {
    let hostValueID = 91
    let initialHostValue: Float = 3
    // Any value apart from the initial one and the widths.
    let writtenHostValue: Float = 13
    let session = try Self.laidOutSession(
      values: { document in
        document.componentWidth(of: Self.boxID, into: Self.boxWidthID)
        document.floatConstant(hostValueID, initialHostValue)
      },
      canvas: { canvas in
        canvas.drawRect(widthFrom: Self.boxWidthID)
        canvas.paintValues([
          NativeSwiftPaintCommand.strokeWidth, FloatWord.variable(hostValueID).wireWord,
        ])
        canvas.drawRect(widthFrom: hostValueID)
      })
    #expect(session.setFloat(writtenHostValue, forID: hostValueID))

    let paint = try Self.shownPaint(session)
    _ = try session.snapshot(measuredComponents: [Self.boxID: Self.laidOut])
    let nextFramePaint = try Self.shownPaint(session)

    #expect(Self.rectWidths(paint) == [Self.shownWidth, initialHostValue])
    #expect(paint.last?.strokeWidth == initialHostValue)
    #expect(Self.rectWidths(nextFramePaint) == [Self.shownWidth, writtenHostValue])
    #expect(nextFramePaint.last?.strokeWidth == writtenHostValue)
  }

  /// The text appended to itself, its suffix and a forward read: the ids after the layout's width
  /// id, which `CanvasWireOrderMatrix.layoutDocument` leaves free.
  private static let appendedTextID = CanvasWireOrderMatrix.widthID + 1
  private static let suffixTextID = appendedTextID + 1
  private static let forwardReadID = suffixTextID + 1
  private static let appendedSuffix = "x"

  /// A canvas drawing a forward read of the box width, then appended = appended + "x" and a draw
  /// of it, in `CanvasWireOrderMatrix.layoutDocument`, which AndroidX lays out.
  static let selfAppendingTextDocument = CanvasWireOrderMatrix.layoutDocument(
    prelude: { document in
      document.text(id: appendedTextID, "")
      document.text(id: suffixTextID, appendedSuffix)
    },
    canvas: { canvas in
      canvas.drawRect(widthFrom: forwardReadID)
      canvas.floatExpression(forwardReadID, [.variable(CanvasWireOrderMatrix.widthID)])
      canvas.textMerge(into: appendedTextID, appendedTextID, suffixTextID)
      canvas.drawText(appendedTextID)
    })

  /// A text appended to itself grows each frame as in AndroidX (golden
  /// shape-selfAppendingTextInLayout), but by one pass where AndroidX ran extra passes: the
  /// counter's R40 deviation. Growth, not length: the first frame is a known issue of the matrix.
  @Test func aTextAppendingToItselfGrowsEachFrameAsAndroidX() throws {
    typealias Differential = NativeSwiftCanvasAndroidXDifferentialTests
    let golden = try CanvasAndroidXShapes.golden(CanvasAndroidXShapes.selfAppendingTextInLayout)
    let session = try NativeSwiftDocumentSession.open(data: Self.selfAppendingTextDocument)
    let resize = try #require(
      golden.paints.firstIndex { $0.layoutWidth != golden.paints.first?.layoutWidth })
    let goldenLengths = golden.paints.map { paint in
      [(paint.texts ?? []).map { Float?(Float($0.count)) }]
    }
    let atRestGrowth = Differential.combine(goldenLengths[resize - 1], goldenLengths[resize - 2], -)

    let drawnLengths = try golden.paints.map { paint in
      let commands = try Differential.frameCommands(
        session, paint, timeSeconds: Differential.seconds(of: paint))
      return [commands.compactMap(\.text).map { Float?(Float($0.count)) }]
    }

    let growth = { (lengths: [[[Float?]]]) in
      zip(lengths.dropFirst(), lengths).map { Differential.combine($0, $1, -) }
    }
    let expectedGrowth = growth(goldenLengths).map {
      Differential.swiftStep($0, atRestStep: atRestGrowth)
    }
    withKnownIssue("texts are reset each frame; tracked separately") {
      #expect(growth(drawnLengths) == expectedGrowth)
    }
  }

  /// The value a counter adds each frame, and the frames two snapshots of it are taken at.
  private static let counterStep: Float = 1
  private static let counterFrames: [TimeInterval] = [1, 2]

  /// The rects a canvas draws at `counterFrames`, measured as laid out each time.
  private static func counterFrameWidths(
    _ session: NativeSwiftDocumentSession
  ) throws -> [[Float]] {
    try counterFrames.map { frameSeconds in
      let snapshot = try session.snapshot(
        timeSeconds: frameSeconds, measuredComponents: [boxID: laidOut])
      return rectWidths(
        try #require(snapshot.root.children.first { $0.componentID == canvasID }).commands)
    }
  }

  /// A counter that also reads a settling forward value steps once per frame, never per settle
  /// walk: AndroidX runs each operation once per pass (CanvasLayout.java:227@eea249910d72).
  @Test func aCounterReadingASettledValueStepsOncePerFrame() throws {
    let counterID = 95
    let forwardID = 96
    let session = try Self.laidOutSession(
      values: { document in
        document.componentWidth(of: Self.boxID, into: Self.boxWidthID)
        document.floatConstant(counterID, 0)
      },
      canvas: { canvas in
        canvas.drawRect(widthFrom: forwardID)
        canvas.floatExpression(forwardID, [.variable(Self.boxWidthID)])
        canvas.floatExpression(
          counterID,
          [
            .variable(counterID), .variable(forwardID), .variable(forwardID), FloatWord.subtract,
            FloatWord.add, .literal(Self.counterStep), FloatWord.add,
          ])
        canvas.drawRect(widthFrom: counterID)
      })

    let frames = try Self.counterFrameWidths(session)

    #expect(frames[1][1] - frames[0][1] == Self.counterStep, "\(frames)")
    #expect(frames.allSatisfy { $0[0] == Self.laidOut.width }, "\(frames)")
  }

  /// A draw before a counter shows the value before this frame's step, one below a draw after
  /// it, as AndroidX applies the canvas in wire order (CanvasLayout.java:214-229@eea249910d72).
  @Test func aDrawBeforeACounterShowsTheValueBeforeItsStep() throws {
    let counterID = 97
    let forwardID = 98
    let session = try Self.laidOutSession(
      values: { document in
        document.componentWidth(of: Self.boxID, into: Self.boxWidthID)
        document.floatConstant(counterID, 0)
      },
      canvas: { canvas in
        canvas.drawRect(widthFrom: counterID)
        canvas.drawRect(widthFrom: forwardID)
        canvas.floatExpression(forwardID, [.variable(Self.boxWidthID)])
        canvas.floatExpression(
          counterID, [.variable(counterID), .literal(Self.counterStep), FloatWord.add])
        canvas.drawRect(widthFrom: counterID)
      })

    let frames = try Self.counterFrameWidths(session)

    #expect(frames.allSatisfy { $0[2] - $0[0] == Self.counterStep }, "\(frames)")
  }

  /// A settled matrix product's side output, written again later in the canvas, ends the frame
  /// with the later write, which a box's width reads (CanvasLayout.java:214-229@eea249910d72).
  @Test func aSettledProductsSideOutputEndsOnItsLaterWrite() throws {
    let matrixID = 100
    let drawnID = 101
    let sideID = 102
    let sizedBoxID = 8
    let laterSideWidth: Float = 7
    let laidOut = try Self.laidOut(
      values: { $0.componentWidth(of: Self.boxID, into: Self.boxWidthID) },
      beside: { $0.box(componentID: sizedBoxID) { $0.width(.variable(sideID)) } },
      canvas: { canvas in
        canvas.drawRect(widthFrom: drawnID)
        canvas.matrixTranslate(matrixID, x: .variable(Self.boxWidthID), y: .literal(0))
        canvas.multiply(matrixID, by: [0, 0], into: [drawnID, sideID])
        canvas.floatExpression(sideID, [.literal(laterSideWidth)])
      })

    let children = laidOut.snapshot.root.children
    let sizedBox = try #require(children.first { $0.componentID == sizedBoxID })
    let canvas = try #require(children.first { $0.componentID == Self.canvasID })

    #expect(sizedBox.widthValue == laterSideWidth)
    #expect(Self.rectWidths(canvas.commands) == [Self.laidOut.width])
  }

  @Test func aScrollReleaseLeavesAnAnimatedFloatAsTheFrameShowedIt() throws {
    let animatedID = 59
    let scrollBoxID = 9
    let laidOut = try Self.laidOut(
      values: { document in
        document.componentWidth(of: Self.boxID, into: Self.boxWidthID)
        document.animatedFloat(animatedID, .variable(Self.boxWidthID), animation: Self.linearTween)
      },
      beside: { $0.box(componentID: scrollBoxID) { $0.scrollSettlingOnEvenNotches() } },
      canvas: { canvas in
        canvas.drawRect(widthFrom: animatedID)
        canvas.drawRect(widthFrom: Self.boxWidthID)
      })
    // The width grows at `tweenStart`, so the one-second linear tween is halfway at `halfway`.
    let grownBox = NativeSwiftMeasuredSize(width: 80, height: Self.laidOut.height)
    let tweenStart = 1.0
    let halfway = 1.5
    let release = 1.6
    let halfwayWidth: Float = 60
    _ = try laidOut.session.snapshot(
      timeSeconds: tweenStart, measuredComponents: [Self.boxID: grownBox])
    let shownFrame = try laidOut.session.snapshot(
      timeSeconds: halfway, measuredComponents: [Self.boxID: grownBox])
    let atRest = NativeSwiftPointerSample(x: 0, y: 0, velocityX: 0, velocityY: 0)
    _ = try laidOut.session.releaseScroll(
      componentID: scrollBoxID, sample: atRest, measurement: nil, timeSeconds: release)

    let paint = try Self.shownPaint(laidOut.session)

    #expect(shownFrame.drawnWidths == [halfwayWidth, grownBox.width])
    #expect(Self.rectWidths(paint) == [halfwayWidth, Self.shownWidth])
  }

  /// Where a counter no size reaches is drawn: beside the width's canvas, or in it.
  enum CounterCanvas: CaseIterable { case neighbour, widthCanvas }

  @Test(arguments: CounterCanvas.allCases)
  func aStepThatReadsItsOwnOutputButNoSizeKeepsItsLaidOutValue(drawnIn: CounterCanvas) throws {
    let counterID = 76
    let drawsCounter: (Writer) -> Void = { $0.drawRect(widthFrom: counterID) }
    let laidOut = try Self.laidOut(
      values: { document in
        document.componentWidth(of: Self.boxID, into: Self.boxWidthID)
        document.floatExpression(counterID, [.variable(counterID), .literal(1), .add])
      },
      canvas: { canvas in
        canvas.drawRect(widthFrom: Self.boxWidthID)
        if drawnIn == .widthCanvas { drawsCounter(canvas) }
      },
      neighbour: drawnIn == .neighbour ? drawsCounter : nil)
    let counterCanvasID = drawnIn == .neighbour ? Self.neighbourCanvasID : Self.canvasID
    let laidOutCounter = try #require(Self.rectWidths(laidOut.commands(of: counterCanvasID)).last)

    let paint = try laidOut.hostPaint(of: counterCanvasID, boxAt: Self.shown)

    #expect(Self.rectWidths(paint).last == laidOutCounter)
  }

  @Test func aCanvasReadingOnlyValuesNoSizeReachesIsNotRepainted() throws {
    let unrelatedID = 77
    let unrelatedConstantID = 78
    let laidOut = try Self.laidOut(
      values: { document in
        document.componentWidth(of: Self.boxID, into: Self.boxWidthID)
        document.floatConstant(unrelatedConstantID, Self.laidOut.width)
        document.floatExpression(
          unrelatedID, [.variable(unrelatedConstantID), .literal(2), .multiply])
      },
      canvas: { $0.drawRect(widthFrom: Self.boxWidthID) },
      neighbour: { $0.drawRect(widthFrom: unrelatedID) })

    let paint = try laidOut.session.paintCommands(shownComponents: [Self.boxID: Self.shown])

    #expect(laidOut.session.componentSizePaintIDs == [Self.canvasID])
    #expect(paint.keys.sorted() == [Self.canvasID])
  }

  @Test(arguments: [Float.nan, -shownWidth, .infinity])
  func aShownWidthThatIsNoSizeKeepsTheLaidOutPaint(shownWidth: Float) throws {
    let laidOut = try Self.laidOut(
      values: { $0.componentWidth(of: Self.boxID, into: Self.boxWidthID) },
      canvas: { $0.drawRect(widthFrom: Self.boxWidthID) })
    let shownBox = NativeSwiftMeasuredSize(width: shownWidth, height: Self.laidOut.height)

    let paint = try laidOut.hostPaint(of: Self.canvasID, boxAt: shownBox)

    #expect(Self.rectWidths(paint) == [Self.laidOut.width])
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
    let laidOut = LaidOut(
      session: session,
      snapshot: try session.snapshot(measuredComponents: [Self.boxID: Self.laidOut]))

    let paint = try laidOut.hostPaint(of: Self.canvasID, boxAt: Self.shown)

    #expect(Self.rectWidths(paint) == [written])
  }

  @Test func aRunActionWritingTheBoundIDKeepsItsValueDuringMotion() throws {
    let written: Float = 7
    let laidOut = try Self.laidOut(
      values: { $0.componentWidth(of: Self.boxID, into: Self.boxWidthID) },
      beside: { $0.runAction { $0.setFloat(Self.boxWidthID, to: written) } },
      canvas: { $0.drawRect(widthFrom: Self.boxWidthID) })

    let paint = try laidOut.hostPaint(of: Self.canvasID, boxAt: Self.shown)

    #expect(Self.rectWidths(try laidOut.commands(of: Self.canvasID)) == [written])
    #expect(Self.rectWidths(paint) == [written])
  }

  @Test func aLaterBindingOfAnotherComponentStillWinsTheSharedID() throws {
    let otherBoxID = 8
    let otherBoxWidth: Float = 30
    let laidOut = try Self.laidOut(
      values: { document in
        document.componentWidth(of: Self.boxID, into: Self.boxWidthID)
        document.componentWidth(of: otherBoxID, into: Self.boxWidthID)
      },
      beside: { root in root.box(componentID: otherBoxID) { $0.width(.literal(otherBoxWidth)) } },
      canvas: { $0.drawRect(widthFrom: Self.boxWidthID) })

    let paint = try laidOut.hostPaint(of: Self.canvasID, boxAt: Self.shown)

    #expect(Self.rectWidths(paint) == [otherBoxWidth])
  }

  /// A box the host does not measure, in a wrapper as wide as an expression over the measured
  /// box's width and as tall as that width itself, so a layout word reads a component value.
  private static let unmeasuredBoxID = 6
  private static let unmeasuredWidthID = 92
  private static let wrapperWidthID = 93
  private static let wrapperID = 7

  @Test func anUnmeasuredBoxKeepsTheWidthItWasLaidOutWithDuringMotion() throws {
    let laidOut = try Self.laidOut(
      values: { document in
        document.componentWidth(of: Self.boxID, into: Self.boxWidthID)
        document.componentWidth(of: Self.unmeasuredBoxID, into: Self.unmeasuredWidthID)
        document.floatExpression(Self.wrapperWidthID, [.variable(Self.boxWidthID)])
      },
      beside: { root in
        root.box(componentID: Self.wrapperID) { wrapper in
          wrapper.width(.variable(Self.wrapperWidthID))
          wrapper.height(.variable(Self.boxWidthID))
          wrapper.box(componentID: Self.unmeasuredBoxID)
        }
      },
      canvas: { $0.drawRect(widthFrom: Self.unmeasuredWidthID) })
    let laidOutPaint = try laidOut.commands(of: Self.canvasID)

    let unmoved = try laidOut.session.paintCommands(shownComponents: [Self.boxID: Self.laidOut])
    let paint = try laidOut.hostPaint(of: Self.canvasID, boxAt: Self.shown)

    #expect(unmoved.isEmpty)
    #expect(Self.rectWidths(paint) == Self.rectWidths(laidOutPaint))
  }
}

extension Writer {
  /// A vertical scroll modifier whose drag settles on even notches, its position, maximum and
  /// notch maximum in fresh variables (`TouchExpression`, stop mode `notchesEven`).
  /// The value `scrollSettlingOnEvenNotches` keeps the scroll position in.
  static let notchedScrollPositionID = 95

  func scrollSettlingOnEvenNotches() {
    let positionID = Self.notchedScrollPositionID
    let maximumID = 96
    let notchMaximumID = 97
    let (noVelocityID, noEffects, notchCount): (Float, Int, Float) = (0, 0, 2)
    let stopModeShift = 16
    u8(NativeSwiftWireOpcode.modifierScroll).int(NativeSwiftScrollDirection.vertical.rawValue)
      .int(Writer.nanReference(positionID)).int(Writer.nanReference(maximumID))
      .int(Writer.nanReference(notchMaximumID))
    u8(NativeSwiftWireOpcode.touchExpression).int(positionID).float(0).float(0)
      .int(Writer.nanReference(maximumID)).float(noVelocityID).int(noEffects)
      .int(1).int(Writer.nanReference(positionID))
      .int(NativeSwiftTouchStopMode.notchesEven << stopModeShift | 1).float(notchCount)
      .int(0)
    closeContainer()
  }

  /// A component offscreen buffer for the component a redirect into it captures
  /// (`createOffscreenBitmap`: RAW8888, a placeholder 1x1, encoding 4, an empty payload).
  func componentOffscreenBuffer(_ bitmapID: Int) {
    let placeholderSide = 1
    let emptyPayload = 0
    let halfWordBits = 16
    u8(NativeSwiftWireOpcode.dataBitmap).int(bitmapID)
      .int(NativeSwiftBitmapType.raw8888 << halfWordBits | placeholderSide)
      .int(NativeSwiftBitmapEncoding.componentOffscreenBuffer << halfWordBits | placeholderSide)
      .int(emptyPayload)
  }

  /// Draws the component whose id `[valueID]` holds into `bitmapID`, then returns to the canvas.
  func capture(componentNamedBy valueID: Int, into bitmapID: Int) {
    let mainCanvas = NativeSwiftDrawToBitmapID.mainCanvas
    u8(NativeSwiftWireOpcode.drawToBitmap).int(bitmapID)
      .int(NativeSwiftDrawToBitmapMode.componentID).int(valueID)
    u8(NativeSwiftWireOpcode.drawContent)
    u8(NativeSwiftWireOpcode.drawToBitmap).int(mainCanvas).int(0).int(0)
  }
}
