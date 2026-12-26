#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import RcCreation
  import SwiftUI
  import Testing

  /// One rule per test, both sides written as a developer writes them: how neighbouring views are
  /// spaced, and how the row's own arguments change that.
  @MainActor @Suite struct HStackAutomaticSpacingRuleTests: HStackAutomaticSpacingSuite {
    @available(macOS 13.0, *)
    @Test func twoNeighboursAreSpacedAsInSwiftUI() throws {
      let gaps = try SpacingPixels.swiftUIDistances {
        Palette.square(0)
        Palette.square(1)
      }

      let painted = try SpacingPixels.remoteDocument {
        RemoteHStack {
          Palette.remoteSquare(0)
          Palette.remoteSquare(1)
        }
      }

      #expect(painted.mismatches(units: units([0], [1]), gaps: gaps) == [])
    }

    @available(macOS 13.0, *)
    @Test func aFlexibleMemberIsSpacedAsInSwiftUI() throws {
      let gaps = try SpacingPixels.swiftUIDistances {
        Palette.square(0)
        Palette.color(1).frame(maxWidth: .infinity).frame(height: Self.side)
        Palette.square(2)
      }

      let painted = try SpacingPixels.remoteDocument {
        RemoteHStack {
          Palette.remoteSquare(0)
          RemoteColor.hex(Palette.rgb(1)).frame(height: RemoteFloat(SpacingMember.side))
            .flexWeight(1)
          Palette.remoteSquare(2)
        }
      }

      #expect(painted.mismatches(units: units([0], [1], [2]), gaps: gaps) == [])
    }

    @available(macOS 13.0, *)
    @Test func aMemberLeftOutByIfFalseLeavesOneGap() throws {
      let isPresent = false
      let gaps = try SpacingPixels.swiftUIDistances {
        if isPresent { Palette.square(0) }
        Palette.square(1)
        if isPresent { Palette.square(2) }
        Palette.square(3)
      }

      let painted = try SpacingPixels.remoteDocument {
        RemoteHStack {
          if isPresent { Palette.remoteSquare(0) }
          Palette.remoteSquare(1)
          if isPresent { Palette.remoteSquare(2) }
          Palette.remoteSquare(3)
        }
      }

      #expect(painted.mismatches(units: units([1], [3]), gaps: gaps) == [])
    }

    @available(macOS 13.0, *)
    @Test func aCustomViewBodyAndForEachSpaceTheirViewsAsInSwiftUI() throws {
      let gaps = try SpacingPixels.swiftUIDistances {
        TwoSquares()
        ForEach(2..<4, id: \.self) { Palette.square($0) }
      }

      let painted = try SpacingPixels.remoteDocument {
        RemoteHStack {
          TwoRemoteSquares()
          RemoteForEach(2..<4) { Palette.remoteSquare($0) }
        }
      }

      #expect(painted.mismatches(units: units([0], [1], [2], [3]), gaps: gaps) == [])
    }

    @available(macOS 13.0, *)
    @Test func aModifierOnATwoViewBodyKeepsBothItsGaps() throws {
      let gaps = try SpacingPixels.swiftUIDistances {
        TwoSquares().frame(height: Self.side)
        Palette.square(2)
      }

      let painted = try SpacingPixels.remoteDocument {
        RemoteHStack {
          TwoRemoteSquares().frame(height: RemoteFloat(SpacingMember.side))
          Palette.remoteSquare(2)
        }
      }

      #expect(painted.mismatches(units: units([0], [1], [2]), gaps: gaps) == [])
    }

    /// SwiftUI's explicit spacing is the gap itself.
    @available(macOS 13.0, *)
    @Test func explicitZeroSpacingStaysZero() throws {
      let painted = try SpacingPixels.remoteDocument {
        RemoteHStack(spacing: 0) {
          Palette.remoteSquare(0)
          Palette.remoteSquare(1)
        }
      }

      #expect(painted.mismatches(units: units([0], [1]), gaps: [0]) == [])
    }

    /// The harness's proof on RcCreation paint: a row written with SwiftUI's gaps passes.
    @available(macOS 13.0, *)
    @Test func aRowWrittenWithSwiftUIsGapPassesTheComparison() throws {
      let gaps = try SpacingPixels.swiftUIDistances {
        Palette.square(0)
        Palette.square(1)
        Palette.square(2)
      }
      let swiftUIGap = try #require(gaps.first)

      let painted = try SpacingPixels.remoteDocument {
        RemoteHStack(spacing: Double(swiftUIGap)) {
          Palette.remoteSquare(0)
          Palette.remoteSquare(1)
          Palette.remoteSquare(2)
        }
      }

      #expect(painted.mismatches(units: units([0], [1], [2]), gaps: gaps) == [])
    }

    @Test func aSoleMemberHasNoGap() throws {
      let unspaced = try SpacingPixels.remoteDocument {
        RemoteHStack(spacing: 0) { Palette.remoteSquare(0) }
      }
      let expected = try #require(unspaced.extent(of: [0]))

      let painted = try SpacingPixels.remoteDocument {
        RemoteHStack { Palette.remoteSquare(0) }
      }

      let actual = try #require(painted.extent(of: [0]))
      #expect(actual == expected)
    }

    @available(macOS 13.0, *)
    @Test func aHiddenMemberIsSpacedAsInSwiftUI() throws {
      let gaps = try SpacingPixels.swiftUIDistances {
        Palette.square(0)
        Palette.square(1).hidden()
        Palette.square(2)
      }

      let painted = try SpacingPixels.remoteDocument {
        RemoteHStack {
          Palette.remoteSquare(0)
          Palette.remoteSquare(1).hidden()
          Palette.remoteSquare(2)
        }
      }

      let hidden = SpacingUnit(unpaintedWidth: Self.side)
      let members = [SpacingUnit(colours: [0]), hidden, SpacingUnit(colours: [2])]
      #expect(painted.mismatches(units: members, gaps: gaps) == [])
    }

    /// Space-between shares what the members leave of the width, with no gap added to it.
    @Test func spaceBetweenSharesTheLeftoverWithNoGapAdded() throws {
      let memberCount = 3
      let leftover = CGFloat(SpacingPixels.width) - CGFloat(memberCount) * Self.side
      let share = leftover / CGFloat(memberCount - 1)

      let painted = try SpacingPixels.remoteDocument {
        RemoteHStack(distribution: .spaceBetween) {
          Palette.remoteSquare(0)
          Palette.remoteSquare(1)
          Palette.remoteSquare(2)
        }
        .frame(maxWidth: .infinity)
      }

      #expect(painted.mismatches(units: units([0], [1], [2]), gaps: [share, share]) == [])
    }

    @available(macOS 13.0, *)
    @Test func aCenterDistributedRowSpacesItsMembers() throws {
      let gaps = try SpacingPixels.swiftUIDistances {
        Palette.square(0)
        Palette.square(1)
      }

      let painted = try SpacingPixels.remoteDocument {
        RemoteHStack(distribution: .center) {
          Palette.remoteSquare(0)
          Palette.remoteSquare(1)
        }
        .frame(maxWidth: .infinity)
      }

      #expect(painted.mismatches(units: units([0], [1]), gaps: gaps) == [])
    }

    @available(macOS 13.0, *)
    @Test func aTrailingDistributedRowSpacesItsMembers() throws {
      let gaps = try SpacingPixels.swiftUIDistances {
        Palette.square(0)
        Palette.square(1)
      }

      let painted = try SpacingPixels.remoteDocument {
        RemoteHStack(distribution: .trailing) {
          Palette.remoteSquare(0)
          Palette.remoteSquare(1)
        }
        .frame(maxWidth: .infinity)
      }

      #expect(painted.mismatches(units: units([0], [1]), gaps: gaps) == [])
    }
  }

  private struct TwoSquares: View {
    var body: some View {
      SpacingPalette.square(0)
      SpacingPalette.square(1)
    }
  }

  private struct TwoRemoteSquares: RemoteView {
    var body: some RemoteView {
      SpacingPalette.remoteSquare(0)
      SpacingPalette.remoteSquare(1)
    }
  }
#endif
