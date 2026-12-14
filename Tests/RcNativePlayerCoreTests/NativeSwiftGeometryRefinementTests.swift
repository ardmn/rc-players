import Testing

@testable @_spi(RemoteComposeController) import RcNativePlayerCore

/// When a host refines bound geometry: one pass at a time while the measurements change, as
/// AndroidX `CoreDocument.paint` refines each painted frame (CoreDocument.java:2445-2462
/// @eea249910d72), going idle once a measurement repeats.
@Suite struct NativeSwiftGeometryRefinementTests {
  private let boxID = 7

  /// What a layout measured of the bound box, `width` wide.
  private func box(width: Float) -> NativeSwiftGeometryRefinement.Measurements {
    [boxID: NativeSwiftMeasuredSize(width: width, height: 1)]
  }

  @Test func aFrameResolvedWithoutMeasurementsRefinesWithWhatItsLayoutMeasured() {
    var refinement = NativeSwiftGeometryRefinement()
    refinement.frameInstalled(usesApplied: false)

    let needsPass = refinement.needsPass(measured: [:])

    #expect(needsPass)
  }

  @Test func aPassWhoseLayoutMeasuresWhatItAppliedSettles() {
    var refinement = NativeSwiftGeometryRefinement()
    refinement.passInstalled(measured: box(width: 100))
    let owedAfterThePass = refinement.passIsOwed

    let needsAnother = refinement.needsPass(measured: box(width: 100))

    #expect(owedAfterThePass)
    #expect(!needsAnother)
    #expect(!refinement.passIsOwed)
  }

  @Test func geometryThatAlternatesGoesIdleAfterTwoPasses() {
    var refinement = NativeSwiftGeometryRefinement()
    refinement.passInstalled(measured: box(width: 100))
    _ = refinement.needsPass(measured: box(width: 50))
    refinement.passInstalled(measured: box(width: 50))

    let needsPass = refinement.needsPass(measured: box(width: 100))

    #expect(!needsPass)
  }

  /// Periods of geometry that repeats without settling.
  static let cyclePeriods = Array(1...8)

  /// Geometry that repeats with any period goes idle within three times its period, the bound of
  /// Brent's cycle detection (R. P. Brent, "An improved Monte Carlo factorization algorithm", BIT 20,
  /// 1980), without remembering every measurement.
  @Test(arguments: cyclePeriods)
  func geometryThatRepeatsGoesIdleWithinThreeTimesItsPeriod(period: Int) {
    let step: Float = 10
    let bound = 3 * period
    var refinement = NativeSwiftGeometryRefinement()
    refinement.frameInstalled(usesApplied: false)
    var passes = 0

    while passes <= bound {
      let measured = box(width: Float(passes % period + 1) * step)
      guard refinement.needsPass(measured: measured) else { break }
      refinement.passInstalled(measured: measured)
      passes += 1
    }

    #expect(passes < bound)
  }

  /// Growth with no limit refines on every pass: no measurement repeats.
  @Test func geometryThatKeepsGrowingRefinesEveryPass() {
    let passes = 1_000
    let step: Float = 20
    var refinement = NativeSwiftGeometryRefinement()
    var refinedPasses = 0

    for pass in 0..<passes {
      let measured = box(width: Float(pass) * step)
      guard refinement.needsPass(measured: measured) else { break }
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

    let needsPass = refinement.needsPass(measured: box(width: 100))

    #expect(needsPass)
    #expect(!refinement.passIsOwed)
  }

  @Test func aResizeStartsTheCycleCheckOver() {
    var refinement = NativeSwiftGeometryRefinement()
    refinement.passInstalled(measured: box(width: 100))
    _ = refinement.needsPass(measured: box(width: 50))
    refinement.passInstalled(measured: box(width: 50))
    let cycleRefines = refinement.needsPass(measured: box(width: 100))
    let laterLayoutRefines = refinement.needsPass(measured: box(width: 100))

    refinement.resized()
    let resizedLayoutRefines = refinement.needsPass(measured: box(width: 100))

    #expect(!cycleRefines)
    #expect(!laterLayoutRefines)
    #expect(resizedLayoutRefines)
  }

  @Test func aRefusedPassIsNotTriedAgainUntilANewFrame() {
    var refinement = NativeSwiftGeometryRefinement()
    refinement.passInstalled(measured: box(width: 100))
    _ = refinement.needsPass(measured: box(width: 300))
    refinement.passRefused()

    let retriedForTheSameFrame = refinement.needsPass(measured: box(width: 300))
    refinement.frameInstalled(usesApplied: true)
    let retriedForANewFrame = refinement.needsPass(measured: box(width: 300))

    #expect(!retriedForTheSameFrame)
    #expect(retriedForANewFrame)
    #expect(refinement.applied == box(width: 100))
  }
}
