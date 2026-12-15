import Testing

@testable @_spi(RemoteComposeController) import RcNativePlayerCore

/// When a host refines bound geometry: one pass at a time while the measurements change, as
/// AndroidX `CoreDocument.paint` refines each painted frame (CoreDocument.java:2445-2462
/// @eea249910d72), and going idle once a measurement repeats, the player's own bound.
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

  /// Passes a new frame refines geometry that repeats with `period` until it goes idle, at most
  /// `limit` passes.
  private func passesUntilIdle(period: Int, limit: Int) -> Int {
    let step: Float = 10
    var refinement = NativeSwiftGeometryRefinement()
    refinement.frameInstalled(usesApplied: false)
    var passes = 0

    while passes <= limit {
      let measured = box(width: Float(passes % period + 1) * step)
      guard refinement.beginLayout(measured: measured) else { break }
      refinement.passInstalled(measured: measured)
      passes += 1
    }
    return passes
  }

  /// Passes before each period goes idle by Brent's algorithm (BIT 20, 1980), whose cycle
  /// candidate is the measurement after 1, 3, 7… passes.
  static let passesBeforeIdleByPeriod: [(period: Int, passes: Int)] = [(1, 1), (2, 2), (3, 5)]

  @Test(arguments: passesBeforeIdleByPeriod)
  func geometryThatRepeatsGoesIdleWhenItRepeatsTheCandidate(period: Int, passes: Int) {
    let limit = 100

    let passesBeforeIdle = passesUntilIdle(period: period, limit: limit)

    #expect(passesBeforeIdle == passes)
  }

  /// Periods of geometry that repeats without settling.
  static let cyclePeriods = Array(1...8)

  /// Geometry that repeats from its first pass goes idle within three times its period, without
  /// remembering every measurement; a cycle reached later takes longer, by its start offset.
  @Test(arguments: cyclePeriods)
  func geometryThatRepeatsGoesIdleWithinThreeTimesItsPeriod(period: Int) {
    let bound = 3 * period

    let passesBeforeIdle = passesUntilIdle(period: period, limit: bound)

    #expect(passesBeforeIdle < bound)
  }

  /// Growth with no limit refines on every pass: no measurement repeats.
  @Test func geometryThatKeepsGrowingRefinesEveryPass() {
    let passes = 1_000
    let step: Float = 20
    var refinement = NativeSwiftGeometryRefinement()
    var refinedPasses = 0

    for pass in 0..<passes {
      let measured = box(width: Float(pass) * step)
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

  @Test func aResizeStartsTheCycleCheckOver() {
    var refinement = NativeSwiftGeometryRefinement()
    refinement.layingOut(at: hostSize)
    refinement.passInstalled(measured: box(width: 100))
    _ = refinement.beginLayout(measured: box(width: 50))
    refinement.passInstalled(measured: box(width: 50))
    let cycleRefines = refinement.beginLayout(measured: box(width: 100))
    let laterLayoutRefines = refinement.beginLayout(measured: box(width: 100))

    refinement.layingOut(at: otherHostSize)
    let resizedLayoutRefines = refinement.beginLayout(measured: box(width: 100))

    #expect(!cycleRefines)
    #expect(!laterLayoutRefines)
    #expect(resizedLayoutRefines)
  }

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
