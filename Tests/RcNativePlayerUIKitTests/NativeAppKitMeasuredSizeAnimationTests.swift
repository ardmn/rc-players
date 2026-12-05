#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import Foundation
  import RcNativePlayerTestDocuments
  import Testing

  @testable import RcNativePlayerCore
  @testable import RcNativePlayerUIKit

  extension NativeAppKitSizeAnimationTests {
    /// The AppKit host reports a measured size from layout's target, not the animated bounds it
    /// paints. AndroidX reports the animated size (Component.java `updateComponentValues`).
    @MainActor @Suite struct MeasuredSize {
      /// A box bound to another box's width animates with it frame for frame instead of chasing it.
      @Test func aBoxBoundToAnotherBoxsWidthAnimatesWithIt() throws {
        let oracle = try NativeSizeAnimationOracle.load(sizeAnimationWidthOracle)
        let firstWriteFrame = try #require(oracle.hostValueWrites.keys.min())
        let firstWrite = try #require(oracle.hostValueWrites[firstWriteFrame])
        let host = try AppKitSizeAnimationHost(document: Documents.boxFollowingAMeasuredWidth())
        defer { host.close() }

        let widths = try host.showFrames(of: oracle) { frame in
          if frame == firstWriteFrame { host.writeBoxWidth(firstWrite) }
        } readFrame: {
          (
            box: try host.boxBounds().width,
            following: try host.bounds(of: Documents.followingBoxID).width
          )
        }

        #expect(widths.allSatisfy { $0.box == $0.following }, "\(widths)")
        let isBetweenFirstAndLast = { (width: CGFloat) in
          width != widths.first?.box && width != widths.last?.box
        }
        #expect(widths.contains { isBetweenFirstAndLast($0.box) }, "the box animated")
      }

      /// A measured binding is refined inside the frame that measured it, so a document opens at its
      /// measured geometry with no animation from the estimate.
      @Test func aBoxBoundToAMeasuredWidthOpensAtThatWidth() throws {
        let host = try AppKitSizeAnimationHost(
          document: Documents.boxFollowingAMeasuredWidth(), laysOut: false)
        defer { host.close() }

        host.layOut()

        #expect(
          try host.bounds(of: Documents.followingBoxID).width
            == CGFloat(Documents.initialMeasuredBoxWidth))
        #expect(!host.requestsFrames)
      }

      typealias Documents = NativeSizeAnimationTestDocuments
    }
  }
#endif
