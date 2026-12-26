#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import RcCreation
  import SwiftUI
  import Testing

  /// Scroll views as members, and automatic rows inside them.
  @MainActor @Suite struct HStackAutomaticSpacingScrollViewTests: HStackAutomaticSpacingSuite {
    @available(macOS 13.0, *)
    @Test func anEmptyHorizontalScrollViewIsSpacedOnBothSides() throws {
      let gaps = try SpacingPixels.swiftUIDistances {
        Palette.square(0)
        ScrollView(.horizontal) {}
          .frame(width: Self.side, height: Self.side).background(Palette.color(2))
        Palette.square(1)
      }

      let painted = try SpacingPixels.remoteDocument {
        RemoteHStack {
          Palette.remoteSquare(0)
          RemoteScrollView(.horizontal) {}
            .frame(width: RemoteFloat(SpacingMember.side), height: RemoteFloat(SpacingMember.side))
            .background(.hex(Palette.rgb(2)))
          Palette.remoteSquare(1)
        }
      }

      #expect(painted.mismatches(units: units([0], [2], [1]), gaps: gaps) == [])
    }

    @available(macOS 13.0, *)
    @Test func aHorizontalScrollViewHoldingASpacerIsSpacedOnBothSides() throws {
      let gaps = try SpacingPixels.swiftUIDistances {
        Palette.square(0)
        ScrollView(.horizontal) { Spacer() }
          .frame(width: Self.side, height: Self.side).background(Palette.color(2))
        Palette.square(1)
      }

      let painted = try SpacingPixels.remoteDocument {
        RemoteHStack {
          Palette.remoteSquare(0)
          RemoteScrollView(.horizontal) { RemoteSpacer() }
            .frame(width: RemoteFloat(SpacingMember.side), height: RemoteFloat(SpacingMember.side))
            .background(.hex(Palette.rgb(2)))
          Palette.remoteSquare(1)
        }
      }

      #expect(painted.mismatches(units: units([0], [2], [1]), gaps: gaps) == [])
    }

    @available(macOS 13.0, *)
    @Test func anEmptyVerticalScrollViewIsSpacedOnBothSides() throws {
      let gaps = try SpacingPixels.swiftUIDistances {
        Palette.square(0)
        ScrollView(.vertical) {}
          .frame(width: Self.side, height: Self.side).background(Palette.color(2))
        Palette.square(1)
      }

      let painted = try SpacingPixels.remoteDocument {
        RemoteHStack {
          Palette.remoteSquare(0)
          RemoteScrollView(.vertical) {}
            .frame(width: RemoteFloat(SpacingMember.side), height: RemoteFloat(SpacingMember.side))
            .background(.hex(Palette.rgb(2)))
          Palette.remoteSquare(1)
        }
      }

      #expect(painted.mismatches(units: units([0], [2], [1]), gaps: gaps) == [])
    }

    @available(macOS 13.0, *)
    @Test func aVerticalScrollViewHoldingASpacerIsSpacedOnBothSides() throws {
      let gaps = try SpacingPixels.swiftUIDistances {
        Palette.square(0)
        ScrollView(.vertical) { Spacer() }
          .frame(width: Self.side, height: Self.side).background(Palette.color(2))
        Palette.square(1)
      }

      let painted = try SpacingPixels.remoteDocument {
        RemoteHStack {
          Palette.remoteSquare(0)
          RemoteScrollView(.vertical) { RemoteSpacer() }
            .frame(width: RemoteFloat(SpacingMember.side), height: RemoteFloat(SpacingMember.side))
            .background(.hex(Palette.rgb(2)))
          Palette.remoteSquare(1)
        }
      }

      #expect(painted.mismatches(units: units([0], [2], [1]), gaps: gaps) == [])
    }

    @available(macOS 13.0, *)
    @Test func aPagedHorizontalScrollViewIsSpacedOnBothSides() throws {
      let pageCount = 2
      let gaps = try SpacingPixels.swiftUIDistances {
        Palette.square(0)
        ScrollView(.horizontal) { Palette.square(3) }
          .frame(width: Self.side, height: Self.side).background(Palette.color(2))
        Palette.square(1)
      }

      let painted = try SpacingPixels.remoteDocument {
        RemoteHStack {
          Palette.remoteSquare(0)
          RemoteScrollView(.horizontal, pageCount: pageCount) { Palette.remoteSquare(3) }
            .frame(width: RemoteFloat(SpacingMember.side), height: RemoteFloat(SpacingMember.side))
            .background(.hex(Palette.rgb(2)))
          Palette.remoteSquare(1)
        }
      }

      #expect(painted.mismatches(units: units([0], [2, 3], [1]), gaps: gaps) == [])
    }

    @available(macOS 13.0, *)
    @Test func anAutomaticRowInAHorizontalScrollViewSpacesItsMembers() throws {
      let gaps = try SpacingPixels.swiftUIDistances {
        Palette.square(0)
        Palette.square(1)
      }

      let painted = try SpacingPixels.remoteDocument {
        RemoteScrollView(.horizontal) {
          RemoteHStack {
            Palette.remoteSquare(0)
            Palette.remoteSquare(1)
          }
        }
      }

      #expect(painted.mismatches(units: units([0], [1]), gaps: gaps) == [])
    }

    @available(macOS 13.0, *)
    @Test func anAutomaticRowInAPagedScrollViewSpacesItsMembers() throws {
      let pageCount = 2
      let gaps = try SpacingPixels.swiftUIDistances {
        Palette.square(0)
        Palette.square(1)
      }

      let painted = try SpacingPixels.remoteDocument {
        RemoteScrollView(.horizontal, pageCount: pageCount) {
          RemoteHStack {
            Palette.remoteSquare(0)
            Palette.remoteSquare(1)
          }
        }
      }

      #expect(painted.mismatches(units: units([0], [1]), gaps: gaps) == [])
    }
  }
#endif
