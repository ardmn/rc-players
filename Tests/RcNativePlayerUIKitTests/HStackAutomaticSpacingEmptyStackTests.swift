#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import RcCreation
  import SwiftUI
  import Testing

  /// Members that hold no view, and members that are gone.
  @MainActor @Suite struct HStackAutomaticSpacingEmptyStackTests: HStackAutomaticSpacingSuite {
    @available(macOS 13.0, *)
    @Test(arguments: EmptyStack.allCases)
    func anEmptyStackHasNoGapBesideIt(stack: EmptyStack) throws {
      let gaps = try SpacingPixels.swiftUIDistancesBetweenSquares { stack.swiftUI }

      let painted = try SpacingPixels.remoteBetweenSquares { stack.remote }

      let members = [units([0]), [SpacingUnit(unpaintedWidth: 0)], units([1])].flatMap { $0 }
      #expect(painted.mismatches(units: members, gaps: gaps) == [])
    }

    @available(macOS 13.0, *)
    @Test(arguments: EmptyStack.allCases)
    func aColumnHoldingOnlyAnEmptyStackHasNoGapBesideIt(stack: EmptyStack) throws {
      let gaps = try SpacingPixels.swiftUIDistancesBetweenSquares { VStack { stack.swiftUI } }

      let painted = try SpacingPixels.remoteBetweenSquares { RemoteVStack { stack.remote } }

      let members = [units([0]), [SpacingUnit(unpaintedWidth: 0)], units([1])].flatMap { $0 }
      #expect(painted.mismatches(units: members, gaps: gaps) == [])
    }

    @available(macOS 13.0, *)
    @Test(arguments: EmptyStack.allCases)
    func aZStackLooksPastAnEmptyStackBesideASquare(stack: EmptyStack) throws {
      let gaps = try SpacingPixels.swiftUIDistancesBetweenSquares {
        ZStack {
          Palette.square(2)
          stack.swiftUI
        }
      }

      let painted = try SpacingPixels.remoteBetweenSquares {
        RemoteZStack {
          Palette.remoteSquare(2)
          stack.remote
        }
      }

      #expect(painted.mismatches(units: units([0], [2], [1]), gaps: gaps) == [])
    }

    @available(macOS 13.0, *)
    @Test func aZStackHoldingAnEmptyRowIsSpacedAsInSwiftUI() throws {
      let gaps = try SpacingPixels.swiftUIDistances {
        Palette.square(0)
        ZStack {
          Palette.square(1)
          HStack {}
        }
        Palette.square(2)
      }

      let painted = try SpacingPixels.remoteDocument {
        RemoteHStack {
          Palette.remoteSquare(0)
          RemoteZStack {
            Palette.remoteSquare(1)
            RemoteHStack {}
          }
          Palette.remoteSquare(2)
        }
      }

      #expect(painted.mismatches(units: units([0], [1], [2]), gaps: gaps) == [])
    }

    @available(macOS 13.0, *)
    @Test func aGoneRowUnderASquareInAColumnKeepsItsGaps() throws {
      let gaps = try SpacingPixels.swiftUIDistancesBetweenSquares { VStack { Palette.square(2) } }

      let painted = try SpacingPixels.remoteBetweenSquares {
        RemoteVStack {
          Palette.remoteSquare(2)
          RemoteHStack {
            Palette.remoteSquare(3)
            RemoteSpacer()
          }
          .visibility(.gone)
        }
      }

      #expect(painted.mismatches(units: units([0], [2], [1]), gaps: gaps) == [])
    }

    @available(macOS 13.0, *)
    @Test func aGoneMemberLeavesOneGapBetweenItsNeighbours() throws {
      let gaps = try SpacingPixels.swiftUIDistancesBetweenSquares {}

      let painted = try SpacingPixels.remoteBetweenSquares {
        Palette.remoteSquare(2).visibility(.gone)
      }

      #expect(painted.mismatches(units: units([0], [1]), gaps: gaps) == [])
    }

    /// SwiftUI has one gap between the squares, as no view is between them.
    @available(macOS 13.0, *)
    @Test func aPaddedIfWhoseBranchesAreGoneLeavesOneGap() throws {
      let gone = Palette.remoteSquare(2).visibility(.gone)
      let isShown = RemoteBool(RemoteVariable("isShown", default: true))

      let row = { (spacing: Double?) in
        try SpacingPixels.remoteDocument {
          RemoteHStack(spacing: spacing) {
            Palette.remoteSquare(0)
            RemoteIf(isShown) {
              gone
            } else: {
              gone
            }.padding(RemoteFloat(Float(Self.explicitSpacing)))
            Palette.remoteSquare(1)
          }
        }
      }

      let spaced = try #require(try row(nil).extent(of: [1]))
      let unspaced = try #require(try row(0).extent(of: [1]))

      let gaps = try SpacingPixels.swiftUIDistancesBetweenSquares {}
      #expect(gaps.count == 1)
      #expect(spaced.minX - unspaced.minX == gaps.first)
    }
  }
#endif
