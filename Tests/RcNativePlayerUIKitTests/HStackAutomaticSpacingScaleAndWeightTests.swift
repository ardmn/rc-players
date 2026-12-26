#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import RcCreation
  import RcNativePlayerCore
  import SwiftUI
  import Testing

  /// What turns a gap into pixels, and what it takes from the width weighted members share.
  @MainActor @Suite struct HStackAutomaticSpacingScaleAndWeightTests: HStackAutomaticSpacingSuite {
    private static let retinaScale = 2

    @available(macOS 13.0, *)
    @Test func displayScaleTwoDoublesTheGapInPixels() throws {
      let gaps = try SpacingPixels.swiftUIDistances {
        Palette.square(0)
        Palette.square(1)
      }

      let painted = try SpacingPixels.remoteDocument(scale: Self.retinaScale) {
        RemoteHStack {
          Palette.remoteSquare(0)
          Palette.remoteSquare(1)
        }
      }

      let square = try #require(painted.extent(of: [0]))
      #expect(square.maxX - square.minX == Self.side * CGFloat(Self.retinaScale))
      let mismatches = painted.mismatches(
        units: units([0], [1]), gaps: gaps, scale: CGFloat(Self.retinaScale))
      #expect(mismatches == [])
    }

    @available(macOS 13.0, *)
    @Test func displayScaleThreeWritesAGapOfThreePixelsAPoint() throws {
      let displayScale = 3
      let gaps = try SpacingPixels.swiftUIDistances {
        Palette.square(0)
        Palette.square(1)
      }
      let gap = try #require(gaps.first)

      let painted = try SpacingPixels.remoteDocument(scale: displayScale) {
        RemoteHStack {
          Palette.remoteSquare(0)
          Palette.remoteSquare(1)
        }
      }

      let first = try #require(painted.extent(of: [0]))
      let second = try #require(painted.extent(of: [1]))
      #expect(second.minX - first.maxX == gap * CGFloat(displayScale))
    }

    /// AndroidX's `RowLayout` takes the fixed members and gaps off the width before the weights
    /// share the rest.
    @available(macOS 13.0, *)
    @Test(arguments: [
      NativeSwiftMeasureVersion.enforceConstraints, NativeSwiftMeasureVersion.compositional,
    ])
    func weightedMembersShareWhatTheGapsLeave(measureVersion: Int) throws {
      let rowWidth: Float = 200
      let lastWidth: Float = 40
      let firstWeight = 1.0
      let secondWeight = 3.0
      let gaps = try SpacingPixels.swiftUIDistances {
        Palette.square(0)
        Palette.square(1)
        Palette.square(2)
      }

      let painted = try SpacingPixels.remoteDocument(measureVersion: measureVersion) {
        RemoteHStack {
          Palette.remoteBar(0).flexWeight(firstWeight)
          Palette.remoteBar(1).flexWeight(secondWeight)
          RemoteColor.hex(Palette.rgb(2))
            .frame(width: RemoteFloat(lastWidth), height: RemoteFloat(SpacingMember.side))
        }
        .frame(width: RemoteFloat(rowWidth))
      }

      let widths = try (0...2).map { colour in
        let extent = try #require(painted.extent(of: [colour]))
        return extent.maxX - extent.minX
      }
      let shared = CGFloat(rowWidth - lastWidth) - gaps.reduce(0, +)
      let unit = shared / CGFloat(firstWeight + secondWeight)
      let expected: [CGFloat] = [unit * firstWeight, unit * secondWeight, CGFloat(lastWidth)]
      #expect(widths == expected)
      #expect(painted.mismatches(units: units([0], [1], [2]), gaps: gaps) == [])
    }
  }
#endif
