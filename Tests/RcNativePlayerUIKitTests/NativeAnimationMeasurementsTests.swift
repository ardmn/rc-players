import CoreGraphics
import Foundation
import Testing

@testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

/// What one layout pass records of the bound components: the layout the session refines from.
@Suite struct NativeAnimationMeasurementsTests {
  private static let boundScrollID = 9
  private static let unboundScrollID = 10
  /// Any scroll a pass could measure: its extents are not under test.
  private static let scroll = NativeSwiftScrollMeasurement(
    hostDimension: 100, contentDimension: 400, maxScrollPosition: nil)
  /// Any laid-out size.
  private static let laidOutSize = CGSize(width: 5, height: 5)

  /// A scroll counts only with its component's size, so a layout that sized nothing measures
  /// nothing: a bound scroll without a laid-out size and an unbound scroll leave it empty.
  @Test func aLayoutThatSizedNoComponentHasNoScrolls() {
    var measurements = NativeAnimationMeasurements<Int>(
      boundIDs: [Self.boundScrollID], paintIDs: [])

    measurements.record(
      Self.boundScrollID, owner: Self.boundScrollID, target: nil, current: nil,
      scroll: Self.scroll)
    measurements.record(
      Self.unboundScrollID, owner: Self.unboundScrollID, target: Self.laidOutSize, current: nil,
      scroll: Self.scroll)

    #expect(measurements.targets.isEmpty)
    #expect(measurements.targets == NativeMeasuredLayout())
  }

  /// A bound scroll with a laid-out size is recorded with that size.
  @Test func aSizedBoundScrollIsRecordedWithItsSize() {
    var measurements = NativeAnimationMeasurements<Int>(
      boundIDs: [Self.boundScrollID], paintIDs: [])

    measurements.record(
      Self.boundScrollID, owner: Self.boundScrollID, target: Self.laidOutSize, current: nil,
      scroll: Self.scroll)

    #expect(
      measurements.targets
        == NativeMeasuredLayout(
          componentSizes: [
            Self.boundScrollID: NativeSwiftMeasuredSize(
              width: Float(Self.laidOutSize.width), height: Float(Self.laidOutSize.height))
          ],
          scrolls: [Self.boundScrollID: Self.scroll]))
  }
}
