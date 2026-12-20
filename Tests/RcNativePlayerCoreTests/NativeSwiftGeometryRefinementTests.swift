import Testing

@testable @_spi(RemoteComposeController) import RcNativePlayerCore

/// When a host refines bound geometry: one pass at a time while the installed frame was not
/// resolved with what its layout measured, as AndroidX `CoreDocument.paint` repaints while values
/// change (CoreDocument.java:2276-2281, 2445-2462 @eea249910d72).
@Suite struct NativeSwiftGeometryRefinementTests {
  private let boxID = 7
  /// A host size, and another one.
  private let hostSize = NativeSwiftMeasuredSize(width: 200, height: 60)
  private let otherHostSize = NativeSwiftMeasuredSize(width: 260, height: 60)

  /// What a layout measured of the bound box, `width` wide.
  private func box(width: Float) -> NativeSwiftGeometryRefinement.Measurements {
    [boxID: NativeSwiftMeasuredSize(width: width, height: 1)]
  }

  @Test func theFirstFrameRefinesWithWhatItsLayoutMeasured() {
    var refinement = NativeSwiftGeometryRefinement()

    let needsPass = refinement.needsPass(measured: box(width: 100), at: hostSize)

    #expect(needsPass)
  }

  /// A pass, or any later frame resolved with what it applied, whose layout measures that again
  /// is final.
  @Test func aFrameWhoseLayoutMeasuresWhatWasAppliedNeedsNoPass() {
    var refinement = NativeSwiftGeometryRefinement()
    refinement.passInstalled(measured: box(width: 100), at: hostSize)

    let needsAnother = refinement.needsPass(measured: box(width: 100), at: hostSize)

    #expect(!needsAnother)
  }

  /// A pass leaves the frame owed, so a display refresh comes to check it; the layout that measures
  /// what the pass applied settles it.
  @Test func aPassIsOwedUntilALayoutMeasuresWhatItApplied() {
    var refinement = NativeSwiftGeometryRefinement()
    refinement.passInstalled(measured: box(width: 100), at: hostSize)
    let owedAfterThePass = refinement.passIsOwed

    _ = refinement.needsPass(measured: box(width: 100), at: hostSize)

    #expect(owedAfterThePass)
    #expect(!refinement.passIsOwed)
  }

  /// A pass owed at one host size waits for a paint at that size; a paint, or a layout at another
  /// size, checks it.
  @Test func anOwedPassWaitsForAPaintOnlyAtItsSize() {
    var refinement = NativeSwiftGeometryRefinement()
    refinement.passInstalled(measured: box(width: 100), at: hostSize)

    let waitsAtItsSize = refinement.waitsForPaint(at: hostSize)
    let waitsAtAnotherSize = refinement.waitsForPaint(at: otherHostSize)
    refinement.paintBegan()
    let waitsAfterAPaintBegan = refinement.waitsForPaint(at: hostSize)

    #expect(waitsAtItsSize)
    #expect(!waitsAtAnotherSize)
    #expect(!waitsAfterAPaintBegan)
  }

  /// A paint does not lift a refusal: later frames do not retry the refused pass.
  @Test func aPaintKeepsARefusal() {
    var refinement = NativeSwiftGeometryRefinement()
    refinement.passRefused(measured: box(width: 300), at: hostSize)

    refinement.paintBegan()
    let retried = refinement.needsPass(measured: box(width: 300), at: hostSize)

    #expect(!retried)
  }

  /// A refused pass is not owed: no display refresh comes for it.
  @Test func aRefusedPassIsNotOwed() {
    var refinement = NativeSwiftGeometryRefinement()
    refinement.passInstalled(measured: box(width: 100), at: hostSize)

    refinement.passRefused(measured: box(width: 300), at: hostSize)

    #expect(!refinement.passIsOwed)
  }

  /// Widths a layout measures pass after pass, for geometry that never settles.
  enum UnsettledGeometry: CaseIterable {
    case growing, alternating

    /// The box's width the layout of pass `pass` measures.
    func width(atPass pass: Int) -> Float {
      let step: Float = 20
      return switch self {
      case .growing: Float(pass + 1) * step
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
      guard refinement.needsPass(measured: measured, at: hostSize) else { break }
      refinement.passInstalled(measured: measured, at: hostSize)
      refinedPasses += 1
    }

    #expect(refinedPasses == passes)
  }

  /// A refused pass is not tried again while layouts measure the same at the same host size,
  /// however many new frames (animation ticks, inputs) are installed meanwhile: each would be
  /// refused again.
  @Test func aRefusedPassIsNotTriedAgainForTheSameMeasurementsAndSize() {
    var refinement = NativeSwiftGeometryRefinement()
    refinement.passInstalled(measured: box(width: 100), at: hostSize)
    refinement.passRefused(measured: box(width: 300), at: hostSize)

    let retried = refinement.needsPass(measured: box(width: 300), at: hostSize)

    #expect(!retried)
    #expect(refinement.applied == box(width: 100))
  }

  /// What a later layout changes after a refused pass.
  enum LayoutChange: CaseIterable { case hostSize, measurements }

  /// A refused pass is tried again once a layout runs at another host size or measures something
  /// else: it was refused for those inputs only.
  @Test(arguments: LayoutChange.allCases)
  func aRefusedPassIsTriedAgainWhenItsInputsChange(change: LayoutChange) {
    var refinement = NativeSwiftGeometryRefinement()
    refinement.passRefused(measured: box(width: 300), at: hostSize)

    let retried =
      switch change {
      case .hostSize: refinement.needsPass(measured: box(width: 300), at: otherHostSize)
      case .measurements: refinement.needsPass(measured: box(width: 280), at: hostSize)
      }

    #expect(retried)
  }
}
