import Foundation
import Testing

@testable @_spi(Conformance) import RcNativePlayerCore

/// Which scrolls a host has to measure, those whose published extents the document reads, and how
/// the measured extents reach the values that read them.
@Suite struct NativeSwiftScrollExtentsTests {
  /// AndroidX writes "jump to the end" as a float-change action whose value names the scroll's
  /// maximum, which reads it only when tapped; the host must still measure that scroll.
  @Test func aScrollWhoseMaximumAnActionReadsIsMeasured() throws {
    let tapReadsMaximum = try NativeSwiftDocumentSession.open(
      data: Self.scrolledRowDocument(tapCopies: Self.scrollMaxID)
    ).snapshot()
    let nothingReads = try NativeSwiftDocumentSession.open(
      data: Self.scrolledRowDocument(tapCopies: nil)
    ).snapshot()

    #expect(tapReadsMaximum.boundComponents == [Self.rowComponentID])
    #expect(tapReadsMaximum.measuredScrolls == [Self.rowComponentID])
    #expect(nothingReads.boundComponents.isEmpty)
    #expect(nothingReads.measuredScrolls.isEmpty)
  }

  /// A document that binds a component's size but reads no scroll extent measures no scroll, so
  /// its host keeps laying it out once per pass.
  @Test func aBoundComponentSizeMeasuresNoScroll() throws {
    let bindsCanvasSize = try NativeSwiftDocumentSession.open(
      data: NativeTestFixtures.data("IndeterminateCircularProgress-400x400.rc")
    ).snapshot()

    #expect(!bindsCanvasSize.boundComponents.isEmpty)
    #expect(bindsCanvasSize.measuredScrolls.isEmpty)
  }

  /// A tap reads the clock only when it runs, so the clock it copies asks for no frames, as before
  /// taps were scanned for extent reads.
  @Test func aClockOnlyATapReadsAsksForNoFrames() throws {
    let tapReadsTheClock = try NativeSwiftDocumentSession.open(
      data: Self.scrolledRowDocument(tapCopies: NativeSwiftSystemVariables.continuousSeconds)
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

    #expect(session.publishScrollLayout([Self.rowComponentID: Self.overflowingLayout]))

    let readAtTheSameInstant = try Self.doubledMaximum(in: session, at: Self.firstInstant)
    #expect(readAtTheSameInstant == Self.loadedDoubledMaximum)
  }

  /// A loaded maximum is the variable's value, as a layout's are in AndroidX, so a later frame
  /// that measures nothing keeps it.
  @Test func aLoadedMaximumOutlivesASnapshotWithoutMeasurements() throws {
    let session = try Self.sessionReadingDoubledMaximum()
    _ = try session.snapshot(
      timeSeconds: Self.firstInstant, measuredComponents: [Self.rowComponentID: Self.measuredRow])

    _ = try session.snapshot(timeSeconds: Self.laterInstant)

    let readAfterwards = try Self.doubledMaximum(in: session, at: Self.laterInstant)
    #expect(readAfterwards == Self.loadedDoubledMaximum)
  }

  /// A host write to the maximum holds over every layout load, as AndroidX `overrideFloat` does,
  /// and clearing it lets the next load apply.
  @Test func aHostWriteToTheMaximumHoldsOverLayoutsUntilCleared() throws {
    let session = try Self.sessionReadingDoubledMaximum()
    let layout = [Self.rowComponentID: Self.overflowingLayout]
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
  private static let rowComponentID = -3
  private static let contentComponentID = -4
  private static let boxComponentID = -5
  /// The variables the row's scroll keeps its position, maximum and content length in.
  private static let scrollPositionID = 40
  private static let scrollMaxID = 41
  private static let scrollNotchMaxID = 42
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
    width: rowViewport, height: Float(documentHeight), scroll: overflowingLayout)
  private static let loadedDoubledMaximum = (rowContent - rowViewport) * maximumMultiplier
  /// Any non-empty declared size: nothing here is laid out.
  private static let documentWidth = 200
  private static let documentHeight = 100

  /// A session over the scrolled row whose maximum, named `scrollMaxName`, an expression doubles
  /// into a list a conformance probe reads.
  private static func sessionReadingDoubledMaximum() throws -> NativeSwiftDocumentSession {
    try NativeSwiftDocumentSession.open(
      data: scrolledRowDocument(tapCopies: nil) { document in
        document.namedVariable(
          id: scrollMaxID, type: NativeSwiftNamedVariableType.float, name: scrollMaxName)
        document.floatExpression(
          doubledMaximumID, [.variable(scrollMaxID), .literal(maximumMultiplier), .multiply])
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

  /// A root holding one horizontally scrolled row whose scroll keeps its extents in variables,
  /// and whose tap, given `tapCopies`, copies that variable into `tapCopyID`; `declarations` are
  /// written after the variables, before the root.
  private static func scrolledRowDocument(
    tapCopies copiedID: Int?, declarations: (Writer) -> Void = { _ in }
  ) -> Data {
    typealias Op = NativeSwiftWireOpcode
    let output = Writer()
    output.header(width: documentWidth, height: documentHeight)
    for variableID in [scrollPositionID, scrollMaxID, scrollNotchMaxID, tapCopyID] {
      output.u8(Op.dataFloat).int(variableID).float(0)
    }
    declarations(output)
    output.u8(Op.layoutRoot).int(rootComponentID)
    output.u8(Op.layoutRow).int(rowComponentID).int(0)
      .int(NativeSwiftPositioning.start).int(NativeSwiftPositioning.top).float(0)
    output.u8(Op.modifierScroll).int(NativeSwiftScrollDirection.horizontal.rawValue)
      .int(Writer.nanReference(scrollPositionID)).int(Writer.nanReference(scrollMaxID))
      .int(Writer.nanReference(scrollNotchMaxID))
    output.u8(Op.containerEnd)
    if let copiedID {
      output.u8(Op.modifierClick)
      output.u8(Op.valueFloatChangeAction).int(tapCopyID).int(Writer.nanReference(copiedID))
      output.u8(Op.containerEnd)
    }
    output.u8(Op.layoutContent).int(contentComponentID)
    output.u8(Op.layoutBox).int(boxComponentID).int(0)
      .int(NativeSwiftPositioning.center).int(NativeSwiftPositioning.center)
    // Closes the box, the content, the row and the root.
    for _ in 0..<4 { output.u8(Op.containerEnd) }
    return output.data
  }
}
