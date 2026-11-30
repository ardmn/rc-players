import Foundation
import Testing

@testable import RcNativePlayerCore

/// Which scrolls a host has to measure: those whose published extents the document reads.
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
    #expect(tapReadsMaximum.sizeBoundComponents.isEmpty)
    #expect(nothingReads.boundComponents.isEmpty)
    #expect(nothingReads.measuredScrolls.isEmpty)
  }

  /// An impulse whose start reads a scroll's content length reads that extent, so the host
  /// measures the scroll.
  @Test func aScrollWhoseContentLengthAnImpulseReadsIsMeasured() throws {
    let impulseReadsContentLength = try NativeSwiftDocumentSession.open(
      data: Self.scrolledRowDocument(tapCopies: nil, impulseStartsAt: Self.scrollNotchMaxID)
    ).snapshot()

    #expect(impulseReadsContentLength.measuredScrolls == [Self.rowComponentID])
  }

  /// A particle whose initial value reads a scroll's content length reads that extent, so the
  /// host measures the scroll.
  @Test func aScrollWhoseContentLengthAParticleReadsIsMeasured() throws {
    let particleReadsContentLength = try NativeSwiftDocumentSession.open(
      data: Self.scrolledRowDocument(tapCopies: nil, particleStartsAt: Self.scrollNotchMaxID)
    ).snapshot()

    #expect(particleReadsContentLength.measuredScrolls == [Self.rowComponentID])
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
  /// The particle system and its one variable in a document a particle reads.
  private static let particleSystemID = 70
  private static let particleVariableID = 71
  /// The variable the tap copies into.
  private static let tapCopyID = 60
  /// Any non-empty declared size: nothing here is laid out.
  private static let documentWidth = 200
  private static let documentHeight = 100

  /// A root holding one horizontally scrolled row whose scroll keeps its extents in variables,
  /// and whose tap, given `tapCopies`, copies that variable into `tapCopyID`; given
  /// `impulseStartsAt`, an impulse starts at that variable; given `particleStartsAt`, a particle
  /// starts at it.
  private static func scrolledRowDocument(
    tapCopies copiedID: Int?, impulseStartsAt impulseStartID: Int? = nil,
    particleStartsAt particleStartID: Int? = nil
  ) -> Data {
    typealias Op = NativeSwiftWireOpcode
    let output = Writer()
    output.header(width: documentWidth, height: documentHeight)
    for variableID in [scrollPositionID, scrollMaxID, scrollNotchMaxID, tapCopyID] {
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
