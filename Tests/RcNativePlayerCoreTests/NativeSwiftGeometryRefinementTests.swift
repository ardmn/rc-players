import Testing

@testable @_spi(RemoteComposeController) import RcNativePlayerCore

/// When a host refines bound geometry: one pass at a time while the installed frame was not
/// resolved with what its layout measured, as AndroidX `CoreDocument.paint` repaints while values
/// change (CoreDocument.java:2276-2281, 2445-2462 @eea249910d72).
@Suite struct NativeSwiftGeometryRefinementTests {
  private let boxID = 7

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
    refinement.passInstalled(measured: box(width: 100))

    let needsAnother = refinement.beginLayout(measured: box(width: 100))

    #expect(!needsAnother)
  }

  /// A new frame (a tick or an input) resolved with the applied measurements, whose layout measures
  /// them again, is already final.
  @Test func aNewFrameResolvedWithWhatItsLayoutMeasuresNeedsNoPass() {
    var refinement = NativeSwiftGeometryRefinement()
    refinement.passInstalled(measured: box(width: 100))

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
      refinement.passInstalled(measured: measured)
      refinedPasses += 1
    }

    #expect(refinedPasses == passes)
  }

  /// A frame installed while a pass is owed (a click) refines from scratch, even toward
  /// measurements an earlier pass of the old frame applied.
  @Test func aNewFrameBetweenAPassRequestAndItsLayoutRefinesAgain() {
    var refinement = NativeSwiftGeometryRefinement()
    refinement.passInstalled(measured: box(width: 100))
    refinement.passInstalled(measured: box(width: 50))

    refinement.frameInstalled(usesApplied: true)

    let needsPass = refinement.beginLayout(measured: box(width: 100))

    #expect(needsPass)
  }

  /// A host size, and another one.
  private let hostSize = NativeSwiftMeasuredSize(width: 200, height: 60)
  private let otherHostSize = NativeSwiftMeasuredSize(width: 260, height: 60)

  @Test func aRefusedPassIsNotTriedAgainUntilANewFrame() {
    var refinement = NativeSwiftGeometryRefinement()
    refinement.passInstalled(measured: box(width: 100))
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
}
