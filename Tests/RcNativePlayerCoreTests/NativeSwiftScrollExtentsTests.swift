import Foundation
import Testing

@testable @_spi(Conformance) import RcNativePlayerCore

extension Writer {
  /// A scroll modifier along `direction` keeping its position, maximum and content length in the
  /// variables at `positionID`, `maxID` and `notchMaxID`.
  func scroll(
    _ direction: NativeSwiftScrollDirection, positionID: Int, maxID: Int, notchMaxID: Int
  ) {
    u8(NativeSwiftWireOpcode.modifierScroll).int(direction.rawValue)
      .int(Writer.nanReference(positionID)).int(Writer.nanReference(maxID))
      .int(Writer.nanReference(notchMaxID))
    closeContainer()
  }
}

/// Which scrolls a host has to measure, those whose published extents the document reads, and how
/// the measured extents reach the values that read them.
@Suite struct NativeSwiftScrollExtentsTests {
  /// AndroidX writes "jump to the end" as a float-change action whose value names the scroll's
  /// maximum, which reads it only when tapped; the host must still measure that scroll.
  @Test func aScrollWhoseMaximumAnActionReadsIsMeasured() throws {
    let tapReadsMaximum = try NativeSwiftDocumentSession.open(
      data: Self.scrolledRowDocument(tapCopies: [Self.onlyRow.maxID])
    ).snapshot()
    let nothingReads = try NativeSwiftDocumentSession.open(
      data: Self.scrolledRowDocument(tapCopies: [])
    ).snapshot()

    #expect(tapReadsMaximum.boundComponents == [Self.onlyRow.componentID])
    #expect(tapReadsMaximum.measuredScrolls == [Self.onlyRow.componentID])
    #expect(tapReadsMaximum.sizeBoundComponents.isEmpty)
    #expect(nothingReads.boundComponents.isEmpty)
    #expect(nothingReads.measuredScrolls.isEmpty)
  }

  /// Each scroll is measured on its own: of three scrolled rows, only the two whose extents a tap
  /// reads are measured, whichever extent it reads.
  @Test func onlyTheScrollsWhoseExtentsAreReadAreMeasured() throws {
    let rowCount = 3
    let firstRow = ScrolledRow(index: 0)
    let lastRow = ScrolledRow(index: rowCount - 1)

    let tapReadsFirstAndLast = try NativeSwiftDocumentSession.open(
      data: Self.scrolledRowDocument(
        rowCount: rowCount, tapCopies: [firstRow.notchMaxID, lastRow.maxID])
    ).snapshot()

    #expect(tapReadsFirstAndLast.measuredScrolls == [firstRow.componentID, lastRow.componentID])
  }

  /// When every extent of every scroll is read, every scroll is measured.
  @Test func everyScrollIsMeasuredWhenEveryExtentIsRead() throws {
    let rows = [ScrolledRow(index: 0), ScrolledRow(index: 1)]

    let tapReadsEveryExtent = try NativeSwiftDocumentSession.open(
      data: Self.scrolledRowDocument(
        rowCount: rows.count, tapCopies: rows.flatMap { [$0.maxID, $0.notchMaxID] })
    ).snapshot()

    #expect(tapReadsEveryExtent.measuredScrolls == Set(rows.map(\.componentID)))
  }

  /// An impulse whose start reads a scroll's content length reads that extent, so the host
  /// measures the scroll.
  @Test func aScrollWhoseContentLengthAnImpulseReadsIsMeasured() throws {
    let impulseReadsContentLength = try NativeSwiftDocumentSession.open(
      data: Self.scrolledRowDocument(tapCopies: [], impulseStartsAt: Self.onlyRow.notchMaxID)
    ).snapshot()

    #expect(impulseReadsContentLength.measuredScrolls == [Self.onlyRow.componentID])
  }

  /// A particle whose initial value reads a scroll's content length reads that extent, so the
  /// host measures the scroll.
  @Test func aScrollWhoseContentLengthAParticleReadsIsMeasured() throws {
    let particleReadsContentLength = try NativeSwiftDocumentSession.open(
      data: Self.scrolledRowDocument(tapCopies: [], particleStartsAt: Self.onlyRow.notchMaxID)
    ).snapshot()

    #expect(particleReadsContentLength.measuredScrolls == [Self.onlyRow.componentID])
  }

  /// An action that copies an expression's value reads the expression's operands, not its id, so a
  /// scroll whose maximum id only an operand-free expression's copy names reads no extent.
  @Test func copyingAnOperandFreeExpressionAtAScrollsMaximumIDMeasuresNoScroll() throws {
    let copiesOperandFreeExpression = try Self.scrollCopyingFromItsMaximumID(
      declaring: { document in
        document.floatConstant(Self.expressionCopyID, 0)
        document.floatExpression(Self.expressionAtMaxID.maxID, Self.operandFreeExpression)
      },
      copying: { $0.setFloat(Self.expressionCopyID, toExpression: Self.expressionAtMaxID.maxID) })

    #expect(copiesOperandFreeExpression.measuredScrolls.isEmpty)
  }

  /// An action that copies an integer expression's value reads the expression's operands, not its
  /// id, so a scroll whose maximum id only an operand-free integer expression's copy names reads no
  /// extent.
  @Test func copyingAnOperandFreeIntegerExpressionAtAScrollsMaximumIDMeasuresNoScroll() throws {
    let copiesOperandFreeIntegerExpression = try Self.scrollCopyingFromItsMaximumID(
      declaring: { document in
        document.integerConstant(Self.expressionCopyID, 0)
        document.integerExpression(
          Self.expressionAtMaxID.maxID, Self.operandFreeIntegerExpression)
      },
      copying: {
        $0.setInteger(Self.expressionCopyID, toExpression: Self.expressionAtMaxID.maxID)
      })

    #expect(copiesOperandFreeIntegerExpression.measuredScrolls.isEmpty)
  }

  /// An action that copies a text reads the texts, which hold no scroll extent, so a scroll whose
  /// maximum id only a copied text's id names reads no extent.
  @Test func copyingATextAtAScrollsMaximumIDMeasuresNoScroll() throws {
    let copiesText = try Self.scrollCopyingFromItsMaximumID(
      declaring: { document in
        document.text(id: Self.expressionCopyID, Self.copiedText)
        document.text(id: Self.expressionAtMaxID.maxID, Self.copiedText)
      },
      copying: { $0.setText(into: Self.expressionCopyID, fromTextAt: Self.expressionAtMaxID.maxID) }
    )

    #expect(copiesText.measuredScrolls.isEmpty)
  }

  /// A document that binds a component's size but reads no scroll extent measures no scroll, so
  /// its host keeps laying it out once per pass.
  @Test func aBoundComponentSizeMeasuresNoScroll() throws {
    let bindsCanvasSize = try NativeSwiftDocumentSession.open(
      data: NativeTestFixtures.data("IndeterminateCircularProgress-400x400.rc")
    ).snapshot()

    #expect(!bindsCanvasSize.boundComponents.isEmpty)
    #expect(bindsCanvasSize.measuredScrolls.isEmpty)
    #expect(bindsCanvasSize.sizeBoundComponents == bindsCanvasSize.boundComponents)
  }

  /// A tap reads the clock only when it runs, so the clock it copies asks for no frames, as before
  /// taps were scanned for extent reads.
  @Test func aClockOnlyATapReadsAsksForNoFrames() throws {
    let tapReadsTheClock = try NativeSwiftDocumentSession.open(
      data: Self.scrolledRowDocument(tapCopies: [NativeSwiftSystemVariables.continuousSeconds])
    ).snapshot()

    #expect(!tapReadsTheClock.needsContinuousFrames)
    #expect(tapReadsTheClock.boundComponents.isEmpty)
  }

  /// AndroidX caps the travel only at a positive maximum scroll position, so a negative one (a last
  /// child that starts before the content does) caps nothing and the measurement still loads.
  @Test func aNegativeMaxScrollPositionCapsNothing() {
    let viewport: Float = 100
    let content = 4 * viewport

    let measured = NativeSwiftScrollMeasurement(
      hostDimension: viewport, contentDimension: content, maxScrollPosition: -viewport)

    #expect(measured.hasFiniteNonNegativeLengths)
    #expect(measured.maximumOffset == content - viewport)
  }

  /// A published layout loads the scroll's maximum (AndroidX `layout`'s `loadFloat`), so a read at
  /// the instant already resolved sees an expression over it recomputed from the new value.
  @Test func aPublishedLayoutReachesAnExpressionReadAtTheSameInstant() throws {
    let session = try Self.sessionReadingDoubledMaximum()
    _ = try session.snapshot(timeSeconds: Self.firstInstant)

    #expect(session.publishScrollLayout([Self.onlyRow.componentID: Self.overflowingLayout]))

    let readAtTheSameInstant = try Self.doubledMaximum(in: session, at: Self.firstInstant)
    #expect(readAtTheSameInstant == Self.loadedDoubledMaximum)
  }

  /// A published layout is a measurement, like a request's: the host's next request, a refinement
  /// at the instant already shown or a frame at a later one, recomputes the expression over the new
  /// maximum.
  @Test(arguments: [firstInstant, laterInstant])
  func aRequestAfterAPublishedLayoutReadsTheNewMaximum(requestSeconds: TimeInterval) throws {
    let session = try Self.sessionReadingDoubledMaximum()
    _ = try session.snapshot(timeSeconds: Self.firstInstant)
    #expect(session.publishScrollLayout([Self.onlyRow.componentID: Self.overflowingLayout]))

    _ = try session.snapshot(timeSeconds: requestSeconds)

    let doubledInTheFrame = session.currentValues().floats[Self.doubledMaximumID]
    #expect(doubledInTheFrame == Self.loadedDoubledMaximum)
  }

  /// A loaded maximum is the variable's value, as a layout's are in AndroidX, so a later frame
  /// that measures nothing keeps it.
  @Test func aLoadedMaximumOutlivesASnapshotWithoutMeasurements() throws {
    let session = try Self.sessionReadingDoubledMaximum()
    _ = try session.snapshot(
      timeSeconds: Self.firstInstant,
      measuredComponents: [Self.onlyRow.componentID: Self.measuredRow],
      scrollLayout: [Self.onlyRow.componentID: Self.overflowingLayout])

    _ = try session.snapshot(timeSeconds: Self.laterInstant)

    let readAfterwards = try Self.doubledMaximum(in: session, at: Self.laterInstant)
    #expect(readAfterwards == Self.loadedDoubledMaximum)
  }

  /// A host write to the maximum holds over every layout load, as AndroidX `overrideFloat` does,
  /// and clearing it lets the next load apply.
  @Test func aHostWriteToTheMaximumHoldsOverLayoutsUntilCleared() throws {
    let session = try Self.sessionReadingDoubledMaximum()
    let layout = [Self.onlyRow.componentID: Self.overflowingLayout]
    #expect(session.setFloat(Self.hostMaximum, for: Self.scrollMaxName))

    session.publishScrollLayout(layout)
    let whileWritten = try Self.doubledMaximum(in: session, at: Self.firstInstant)
    #expect(session.clearNamedValue(Self.scrollMaxName))
    session.publishScrollLayout(layout)
    let afterClear = try Self.doubledMaximum(in: session, at: Self.firstInstant)

    #expect(whileWritten == Self.hostMaximum * Self.maximumMultiplier)
    #expect(afterClear == Self.loadedDoubledMaximum)
  }

  // Component ids are negative, as AndroidX assigns ones the author did not name; any distinct
  // values do.
  private static let rootComponentID = -2
  /// The particle system and its one variable in a document a particle reads.
  private static let particleSystemID = 70
  private static let particleVariableID = 71
  /// A scrolled box whose maximum id the document also declares as an operand-free float
  /// expression; any ids the suite's other documents do not use.
  private static let expressionAtMaxID = (boxID: 9, positionID: 195, maxID: 196, notchMaxID: 197)
  /// Any expression of literals alone, so it reads no variable.
  private static let operandFreeExpression: [FloatWord] = [.literal(5), .literal(1), .add]
  /// The integer twin of `operandFreeExpression`.
  private static let operandFreeIntegerExpression: [IntegerWord] = [.literal(5), .literal(1), .add]
  /// Any text; a text reads no variable.
  private static let copiedText = "copied"
  /// The variable a tap copies that expression's value into.
  private static let expressionCopyID = 50
  /// The variable the tap copies into.
  private static let tapCopyID = 60
  /// The name a host writes the row's maximum by.
  private static let scrollMaxName = "scrollMax"
  /// An expression that doubles the maximum, and the list a conformance probe reads it through.
  private static let doubledMaximumID = 61
  private static let doubledMaximumListID = 62
  private static let maximumMultiplier: Float = 2
  /// Any value the layout does not load.
  private static let hostMaximum: Float = 7
  /// Two instants, so the second snapshot resolves anew.
  private static let firstInstant: TimeInterval = 0
  private static let laterInstant: TimeInterval = 1
  /// A row laid out four times as wide as its viewport, uncapped: AndroidX's maximum is then
  /// the overflow, content minus host.
  private static let rowViewport: Float = 100
  private static let rowContent = 4 * rowViewport
  private static let overflowingLayout = NativeSwiftScrollMeasurement(
    hostDimension: rowViewport, contentDimension: rowContent, maxScrollPosition: nil)
  private static let measuredRow = NativeSwiftMeasuredSize(
    width: rowViewport, height: Float(documentHeight))
  private static let loadedDoubledMaximum = (rowContent - rowViewport) * maximumMultiplier
  /// Any non-empty declared size: nothing here is laid out.
  private static let documentWidth = 200
  private static let documentHeight = 100
  /// The row the single-row documents scroll.
  private static let onlyRow = ScrolledRow(index: 0)

  /// A session over the scrolled row whose maximum, named `scrollMaxName`, an expression doubles
  /// into a list a conformance probe reads.
  private static func sessionReadingDoubledMaximum() throws -> NativeSwiftDocumentSession {
    try NativeSwiftDocumentSession.open(
      data: scrolledRowDocument(tapCopies: []) { document in
        document.namedVariable(
          id: onlyRow.maxID, type: NativeSwiftNamedVariableType.float, name: scrollMaxName)
        document.floatExpression(
          doubledMaximumID, [.variable(onlyRow.maxID), .literal(maximumMultiplier), .multiply])
        document.floatList(doubledMaximumListID, [.variable(doubledMaximumID)])
      })
  }

  /// What `session`'s expression over the row's maximum holds at `timeSeconds`, read as the
  /// conformance lane reads it.
  private static func doubledMaximum(
    in session: NativeSwiftDocumentSession, at timeSeconds: TimeInterval
  ) throws -> Float? {
    try session.probeFloatList(id: doubledMaximumListID, dynamic: false, timeSeconds: timeSeconds)?
      .first
  }

  /// The ids of the `index`th scrolled row: its row, content and box components, and the variables
  /// its scroll keeps its position, maximum and content length in. No two rows share an id.
  private struct ScrolledRow {
    static let firstRowComponentID = -3
    static let componentsPerRow = 3
    static let firstPositionID = 100
    static let variablesPerScroll = 3

    let index: Int
    var componentID: Int { Self.firstRowComponentID - Self.componentsPerRow * index }
    var contentComponentID: Int { componentID - 1 }
    var boxComponentID: Int { componentID - 2 }
    var positionID: Int { Self.firstPositionID + Self.variablesPerScroll * index }
    var maxID: Int { positionID + 1 }
    var notchMaxID: Int { positionID + 2 }
  }

  /// A large document whose `declaring` values go before a vertically scrolled box and a tap that
  /// runs `copying`, opened.
  private static func scrollCopyingFromItsMaximumID(
    declaring: (Writer) -> Void, copying: @escaping (Writer) -> Void
  ) throws -> NativeSwiftDocumentSnapshot {
    try NativeSwiftDocumentSession.open(
      data: ResolutionTestDocument.data(side: ResolutionTestDocument.largeSide) { document in
        declaring(document)
        document.root { root in
          root.box(componentID: expressionAtMaxID.boxID) { box in
            box.scroll(
              .vertical, positionID: expressionAtMaxID.positionID,
              maxID: expressionAtMaxID.maxID, notchMaxID: expressionAtMaxID.notchMaxID)
          }
          root.clickableBox(copying)
        }
      }
    ).snapshot()
  }

  /// `rowCount` scrolled rows keeping their extents in variables. The last row's tap copies each
  /// of `tapCopies`; an impulse or a particle starts at the variable given for it; `declarations`
  /// are written after the variables, before the root.
  private static func scrolledRowDocument(
    rowCount: Int = 1, tapCopies copiedIDs: [Int], impulseStartsAt impulseStartID: Int? = nil,
    particleStartsAt particleStartID: Int? = nil, declarations: (Writer) -> Void = { _ in }
  ) -> Data {
    typealias Op = NativeSwiftWireOpcode
    let rows = (0..<rowCount).map { ScrolledRow(index: $0) }
    let output = Writer()
    output.header(width: documentWidth, height: documentHeight)
    let rowVariableIDs = rows.flatMap { [$0.positionID, $0.maxID, $0.notchMaxID] }
    for variableID in rowVariableIDs + [tapCopyID] {
      output.u8(Op.dataFloat).int(variableID).float(0)
    }
    declarations(output)
    if let impulseStartID {
      // An impulse a second long, drawing nothing, that starts when the variable says.
      output.u8(Op.impulseStart).float(1).int(Writer.nanReference(impulseStartID))
      output.u8(Op.containerEnd)
    }
    if let particleStartID {
      // One particle with one variable, initialised to what the variable says.
      output.u8(Op.particleDefine).int(particleSystemID).int(1).int(1).int(particleVariableID)
        .int(1).int(Writer.nanReference(particleStartID))
    }
    output.u8(Op.layoutRoot).int(rootComponentID)
    for row in rows {
      output.u8(Op.layoutRow).int(row.componentID).int(0)
        .int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.top).float(0)
      output.scroll(
        .horizontal, positionID: row.positionID, maxID: row.maxID, notchMaxID: row.notchMaxID)
      if row.index == rowCount - 1, !copiedIDs.isEmpty {
        output.u8(Op.modifierClick)
        for copiedID in copiedIDs {
          output.u8(Op.valueFloatChangeAction).int(tapCopyID).int(Writer.nanReference(copiedID))
        }
        output.u8(Op.containerEnd)
      }
      output.u8(Op.layoutContent).int(row.contentComponentID)
      output.u8(Op.layoutBox).int(row.boxComponentID).int(0)
        .int(NativeSwiftPositioning.center).int(NativeSwiftPositioning.center)
      // Closes the box, the content and the row.
      for _ in 0..<ScrolledRow.componentsPerRow { output.u8(Op.containerEnd) }
    }
    // Closes the root.
    output.u8(Op.containerEnd)
    return output.data
  }
}
