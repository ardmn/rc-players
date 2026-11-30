import Foundation
import Testing

@testable import RcNativePlayerCore

/// Which scrolls a host has to measure: those whose published extents the document reads.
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

  // Component ids are negative, as AndroidX assigns ones the author did not name; any distinct
  // values do.
  private static let rootComponentID = -2
  /// The particle system and its one variable in a document a particle reads.
  private static let particleSystemID = 70
  private static let particleVariableID = 71
  /// The variable the tap copies into.
  private static let tapCopyID = 60
  /// Any non-empty declared size: nothing here is laid out.
  private static let documentWidth = 200
  private static let documentHeight = 100
  /// The row the single-row documents scroll.
  private static let onlyRow = ScrolledRow(index: 0)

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

  /// `rowCount` scrolled rows keeping their extents in variables. The last row's tap copies each
  /// of `tapCopies`; an impulse or a particle starts at the variable given for it.
  private static func scrolledRowDocument(
    rowCount: Int = 1, tapCopies copiedIDs: [Int], impulseStartsAt impulseStartID: Int? = nil,
    particleStartsAt particleStartID: Int? = nil
  ) -> Data {
    typealias Op = NativeSwiftWireOpcode
    let rows = (0..<rowCount).map { ScrolledRow(index: $0) }
    let output = Writer()
    output.header(width: documentWidth, height: documentHeight)
    let rowVariableIDs = rows.flatMap { [$0.positionID, $0.maxID, $0.notchMaxID] }
    for variableID in rowVariableIDs + [tapCopyID] {
      output.u8(Op.dataFloat).int(variableID).float(0)
    }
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
      output.u8(Op.modifierScroll).int(NativeSwiftScrollDirection.horizontal.rawValue)
        .int(Writer.nanReference(row.positionID)).int(Writer.nanReference(row.maxID))
        .int(Writer.nanReference(row.notchMaxID))
      output.u8(Op.containerEnd)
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
