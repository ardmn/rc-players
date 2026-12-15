import Testing

@testable @_spi(RemoteComposeController) import RcNativePlayerCore

/// When a host refines bound geometry: one pass at a time while the installed frame was not
/// resolved with what its layout measured, as AndroidX `CoreDocument.paint` repaints while values
/// change (CoreDocument.java:2276-2281, 2445-2462 @eea249910d72).
@Suite struct NativeSwiftGeometryRefinementTests {
  private let boxID = 7
  /// The frame work of one pass, where a test does not count it.
  private let passWork = 1

  /// What a layout measured of the bound box, `width` wide.
  private func box(width: Float) -> NativeSwiftGeometryRefinement.Measurements {
    [boxID: NativeSwiftMeasuredSize(width: width, height: 1)]
  }

  @Test func aFrameResolvedWithoutMeasurementsRefinesWithWhatItsLayoutMeasured() {
    var refinement = NativeSwiftGeometryRefinement()
    refinement.frameInstalled(usesApplied: false)

    let needsPass = refinement.beginLayout(measured: [:])

    #expect(needsPass)
  }

  @Test func aPassWhoseLayoutMeasuresWhatItAppliedSettles() {
    var refinement = NativeSwiftGeometryRefinement()
    refinement.passInstalled(measured: box(width: 100), work: passWork)
    let owedAfterThePass = refinement.passIsOwed

    let needsAnother = refinement.beginLayout(measured: box(width: 100))

    #expect(owedAfterThePass)
    #expect(!needsAnother)
    #expect(!refinement.passIsOwed)
  }

  /// A layout that finds a pass needed and does not take it leaves the pass owed, so a display
  /// refresh takes it.
  @Test func aNeededPassALayoutDoesNotTakeStaysOwed() {
    var refinement = NativeSwiftGeometryRefinement()
    refinement.passInstalled(measured: box(width: 100), work: passWork)

    let needsAnother = refinement.beginLayout(measured: box(width: 120))

    #expect(needsAnother)
    #expect(refinement.passIsOwed)
  }

  /// A refused pass is not owed: the installed frame stays until a new frame or host size.
  @Test func aRefusedPassIsNotOwed() {
    var refinement = NativeSwiftGeometryRefinement()
    refinement.passInstalled(measured: box(width: 100), work: passWork)
    _ = refinement.beginLayout(measured: box(width: 120))

    refinement.passRefused()

    #expect(!refinement.passIsOwed)
  }

  /// A new frame (a tick or an input) resolved with the applied measurements, whose layout measures
  /// them again, is already final.
  @Test func aNewFrameResolvedWithWhatItsLayoutMeasuresNeedsNoPass() {
    var refinement = NativeSwiftGeometryRefinement()
    refinement.passInstalled(measured: box(width: 100), work: passWork)

    refinement.frameInstalled(usesApplied: true)
    let needsPass = refinement.beginLayout(measured: box(width: 100))

    #expect(!needsPass)
  }

  /// Widths a layout measures pass after pass, for geometry that never settles.
  enum UnsettledGeometry: CaseIterable {
    case growing, alternating

    /// The box's width the layout of pass `pass` measures.
    func width(atPass pass: Int) -> Float {
      let step: Float = 20
      return switch self {
      case .growing: Float(pass) * step
      case .alternating: pass.isMultiple(of: 2) ? step : 2 * step
      }
    }
  }

  /// Geometry that never settles refines on every pass, a repeated measurement included, as
  /// AndroidX repaints while values change (CoreDocument.java:2276-2281 @eea249910d72).
  @Test(arguments: UnsettledGeometry.allCases)
  func geometryThatNeverSettlesRefinesEveryPass(geometry: UnsettledGeometry) {
    let passes = 1_000
    var refinement = NativeSwiftGeometryRefinement()
    var refinedPasses = 0

    for pass in 0..<passes {
      let measured = box(width: geometry.width(atPass: pass))
      guard refinement.beginLayout(measured: measured) else { break }
      refinement.passInstalled(measured: measured, work: passWork)
      refinedPasses += 1
    }

    #expect(refinedPasses == passes)
  }

  /// A host size, and another one.
  private let hostSize = NativeSwiftMeasuredSize(width: 200, height: 60)
  private let otherHostSize = NativeSwiftMeasuredSize(width: 260, height: 60)

  @Test func aRefusedPassIsNotTriedAgainUntilANewFrame() {
    var refinement = NativeSwiftGeometryRefinement()
    refinement.passInstalled(measured: box(width: 100), work: passWork)
    _ = refinement.beginLayout(measured: box(width: 300))
    refinement.passRefused()

    let retriedForTheSameFrame = refinement.beginLayout(measured: box(width: 300))
    refinement.frameInstalled(usesApplied: true)
    let retriedForANewFrame = refinement.beginLayout(measured: box(width: 300))

    #expect(!retriedForTheSameFrame)
    #expect(retriedForANewFrame)
    #expect(refinement.applied == box(width: 100))
  }

  @Test func aRefusedPassIsTriedAgainOnlyAtAnotherHostSize() {
    var refinement = NativeSwiftGeometryRefinement()
    refinement.layingOut(at: hostSize)
    _ = refinement.beginLayout(measured: box(width: 300))
    refinement.passRefused()

    refinement.layingOut(at: hostSize)
    let retriedAtTheSameSize = refinement.beginLayout(measured: box(width: 300))
    refinement.layingOut(at: otherHostSize)
    let retriedAtAnotherSize = refinement.beginLayout(measured: box(width: 300))

    #expect(!retriedAtTheSameSize)
    #expect(retriedAtAnotherSize)
  }

  /// What starts a frame over: its frame-work count and its owed pass.
  enum FrameStart: CaseIterable { case newFrame, layoutAtAnotherSize }

  /// The passes of a frame add up their work and owe the next pass; a new frame or a layout at
  /// another host size counts from zero and refines at once, so each frame a capture renders
  /// spends its own frame work.
  @Test(arguments: FrameStart.allCases)
  func aFramesPassesAddUpTheirWorkUntilTheFrameStartsOver(start: FrameStart) {
    let firstPassWork = 30
    let secondPassWork = 12
    var refinement = NativeSwiftGeometryRefinement()
    refinement.layingOut(at: hostSize)
    refinement.passInstalled(measured: box(width: 100), work: firstPassWork)
    refinement.passInstalled(measured: box(width: 50), work: secondPassWork)
    refinement.layingOut(at: hostSize)
    let workBeforeTheStart = refinement.frameWorkSpent
    let owedBeforeTheStart = refinement.passIsOwed

    switch start {
    case .newFrame: refinement.frameInstalled(usesApplied: true)
    case .layoutAtAnotherSize: refinement.layingOut(at: otherHostSize)
    }

    #expect(workBeforeTheStart == firstPassWork + secondPassWork)
    #expect(owedBeforeTheStart)
    #expect(refinement.frameWorkSpent == 0)
    #expect(!refinement.passIsOwed)
  }
}
