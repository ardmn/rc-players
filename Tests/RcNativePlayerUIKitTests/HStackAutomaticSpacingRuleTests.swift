#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import AppKit
  import RcCreation
  import RcNativePlayerCore
  import SwiftUI
  import Testing

  /// One rule per test, both sides written as a developer writes them. A container SwiftUI widens
  /// to the row's leftover has a flex weight, without which it pushes its next sibling off.
  @MainActor @Suite struct HStackAutomaticSpacingRuleTests {
    private typealias Palette = SpacingPalette
    private static let side = CGFloat(SpacingMember.side)
    private static let retinaScale = 2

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
    @Test func aSpacerHasNoGapBesideIt() throws {
      let gaps = try SpacingPixels.swiftUIDistances {
        Palette.square(0)
        Palette.square(1)
        Spacer().frame(height: Self.side).background(Palette.color(2))
        Palette.square(3)
      }

      let painted = try SpacingPixels.remoteDocument {
        RemoteHStack {
          Palette.remoteSquare(0)
          Palette.remoteSquare(1)
          RemoteSpacer().frame(height: RemoteFloat(SpacingMember.side))
            .background(.hex(Palette.rgb(2)))
          Palette.remoteSquare(3)
        }
      }

      #expect(painted.mismatches(units: units([0], [1], [2], [3]), gaps: gaps) == [])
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
    @Test func aNestedRowEndingInASpacerHasNoGapAfterIt() throws {
      let gaps = try SpacingPixels.swiftUIDistances {
        HStack {
          Palette.square(0)
          Spacer().frame(height: Self.side).background(Palette.color(1))
        }
        Palette.square(2)
      }

      let painted = try SpacingPixels.remoteDocument {
        RemoteHStack {
          RemoteHStack {
            Palette.remoteSquare(0)
            RemoteSpacer().frame(height: RemoteFloat(SpacingMember.side))
              .background(.hex(Palette.rgb(1)))
          }
          .flexWeight(1)
          Palette.remoteSquare(2)
        }
      }

      #expect(painted.mismatches(units: units([0, 1], [2]), gaps: gaps) == [])
    }

    @available(macOS 13.0, *)
    @Test func aNestedRowStartingWithASpacerKeepsTheGapAfterIt() throws {
      let gaps = try SpacingPixels.swiftUIDistances {
        HStack {
          Spacer().frame(height: Self.side).background(Palette.color(0))
          Palette.square(1)
        }
        Palette.square(2)
      }

      let painted = try SpacingPixels.remoteDocument {
        RemoteHStack {
          RemoteHStack {
            RemoteSpacer().frame(height: RemoteFloat(SpacingMember.side))
              .background(.hex(Palette.rgb(0)))
            Palette.remoteSquare(1)
          }
          .flexWeight(1)
          Palette.remoteSquare(2)
        }
      }

      #expect(painted.mismatches(units: units([0, 1], [2]), gaps: gaps) == [])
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
    @Test func aColumnWhoseFirstRowEndsInASpacerKeepsOnlyTheGapBeforeIt() throws {
      let gaps = try SpacingPixels.swiftUIDistances {
        Palette.square(0)
        VStack {
          HStack {
            SwiftUIText(colour: 2)
            Spacer().frame(height: Self.side).background(Palette.color(3))
          }
          SwiftUIText(colour: 4)
        }
        Palette.square(1)
      }

      let painted = try SpacingPixels.remoteDocument {
        RemoteHStack {
          Palette.remoteSquare(0)
          RemoteVStack {
            RemoteHStack {
              RemoteSolidText(colour: 2)
              RemoteSpacer().frame(height: RemoteFloat(SpacingMember.side))
                .background(.hex(Palette.rgb(3)))
            }
            RemoteSolidText(colour: 4)
          }
          .flexWeight(1)
          Palette.remoteSquare(1)
        }
      }

      #expect(painted.mismatches(units: units([0], [2, 3, 4], [1]), gaps: gaps) == [])
    }

    @available(macOS 13.0, *)
    @Test func aColumnHoldingAnEmptyRowHasNoGapOnEitherSide() throws {
      let gaps = try SpacingPixels.swiftUIDistances {
        Palette.square(0)
        VStack {
          HStack {}
          Palette.square(2)
        }
        Palette.square(1)
      }

      let painted = try SpacingPixels.remoteDocument {
        RemoteHStack {
          Palette.remoteSquare(0)
          RemoteVStack {
            RemoteHStack {}
            Palette.remoteSquare(2)
          }
          Palette.remoteSquare(1)
        }
      }

      #expect(painted.mismatches(units: units([0], [2], [1]), gaps: gaps) == [])
    }

    @available(macOS 13.0, *)
    @Test func aZStackWithARowEndingInASpacerOnTopKeepsOnlyTheGapBeforeIt() throws {
      let gaps = try SpacingPixels.swiftUIDistances {
        Palette.square(0)
        ZStack {
          Palette.square(2)
          HStack {
            Palette.square(3)
            Spacer().frame(height: Self.side).background(Palette.color(4))
          }
        }
        Palette.square(1)
      }

      let painted = try SpacingPixels.remoteDocument {
        RemoteHStack {
          Palette.remoteSquare(0)
          RemoteZStack {
            Palette.remoteSquare(2)
            RemoteHStack {
              Palette.remoteSquare(3)
              RemoteSpacer().frame(height: RemoteFloat(SpacingMember.side))
                .background(.hex(Palette.rgb(4)))
            }
          }
          .flexWeight(1)
          Palette.remoteSquare(1)
        }
      }

      #expect(painted.mismatches(units: units([0], [2, 3, 4], [1]), gaps: gaps) == [])
    }

    @available(macOS 13.0, *)
    @Test func aColumnOfASquareAndASpacerIsSpacedOnBothSides() throws {
      let gaps = try SpacingPixels.swiftUIDistances {
        Palette.square(0)
        VStack {
          Palette.square(2)
          Spacer().frame(width: Self.side).background(Palette.color(3))
        }
        Palette.square(1)
      }

      let painted = try SpacingPixels.remoteDocument {
        RemoteHStack {
          Palette.remoteSquare(0)
          RemoteVStack {
            Palette.remoteSquare(2)
            RemoteSpacer().frame(width: RemoteFloat(SpacingMember.side))
              .background(.hex(Palette.rgb(3)))
          }
          Palette.remoteSquare(1)
        }
      }

      #expect(painted.mismatches(units: units([0], [2, 3], [1]), gaps: gaps) == [])
    }

    @available(macOS 13.0, *)
    @Test func aRowEndingInASpacerUnderARoundedBackgroundKeepsOnlyTheGapBeforeIt() throws {
      let gaps = try SpacingPixels.swiftUIDistances {
        Palette.square(0)
        HStack {
          SwiftUIText(colour: 2)
          Spacer().frame(height: Self.side).background(Palette.color(3))
        }
        .background(
          Palette.color(4), in: RoundedRectangle(cornerRadius: SpacingMember.cornerRadius))
        Palette.square(1)
      }

      let painted = try SpacingPixels.remoteDocument {
        RemoteHStack {
          Palette.remoteSquare(0)
          RemoteHStack {
            RemoteSolidText(colour: 2)
            RemoteSpacer().frame(height: RemoteFloat(SpacingMember.side))
              .background(.hex(Palette.rgb(3)))
          }
          .background(
            .hex(Palette.rgb(4)),
            in: .roundedRectangle(cornerRadius: SpacingMember.cornerRadius)
          )
          .flexWeight(1)
          Palette.remoteSquare(1)
        }
      }

      #expect(painted.mismatches(units: units([0], [2, 3, 4], [1]), gaps: gaps) == [])
    }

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
    @Test func aButtonWithATextLabelIsSpacedOnBothSides() throws {
      let gaps = try SpacingPixels.swiftUIDistances {
        Palette.square(0)
        Button(action: {}, label: { SwiftUIText(colour: 2) })
          .buttonStyle(.plain)
        Palette.square(1)
      }

      let painted = try SpacingPixels.remoteDocument {
        RemoteHStack {
          Palette.remoteSquare(0)
          RemoteButton(action: .host(id: 1)) { RemoteSolidText(colour: 2) }
            .buttonStyle(RemoteLabelOnly())
          Palette.remoteSquare(1)
        }
      }

      #expect(painted.mismatches(units: units([0], [2], [1]), gaps: gaps) == [])
    }

    @available(macOS 13.0, *)
    @Test func aButtonWhoseLabelStartsAndEndsWithASpacerHasNoGapBesideIt() throws {
      let gaps = try SpacingPixels.swiftUIDistances {
        Palette.square(0)
        Button(
          action: {},
          label: {
            HStack {
              Spacer().frame(height: Self.side).background(Palette.color(2))
              SwiftUIText(colour: 3)
              Spacer().frame(height: Self.side).background(Palette.color(4))
            }
          }
        )
        .buttonStyle(.plain)
        Palette.square(1)
      }

      let painted = try SpacingPixels.remoteDocument {
        RemoteHStack {
          Palette.remoteSquare(0)
          RemoteButton(action: .host(id: 1)) {
            RemoteHStack {
              RemoteSpacer().frame(height: RemoteFloat(SpacingMember.side))
                .background(.hex(Palette.rgb(2)))
              RemoteSolidText(colour: 3)
              RemoteSpacer().frame(height: RemoteFloat(SpacingMember.side))
                .background(.hex(Palette.rgb(4)))
            }
          }
          .buttonStyle(RemoteLabelOnly())
          .flexWeight(1)
          Palette.remoteSquare(1)
        }
      }

      #expect(painted.mismatches(units: units([0], [2, 3, 4], [1]), gaps: gaps) == [])
    }

    @available(macOS 13.0, *)
    @Test func anIconBesideATitleAndAPlayTimeSubtitleIsSpacedAsInSwiftUI() throws {
      let gaps = try SpacingPixels.swiftUIDistances {
        Palette.square(0)
        VStack {
          SwiftUIText(colour: 2)
          SwiftUIText(colour: 3)
        }
        Palette.square(1)
      }

      let painted = try SpacingPixels.remoteDocument {
        RemoteHStack {
          Palette.remoteSquare(0)
          RemoteVStack {
            RemoteSolidText(colour: 2)
            RemoteSolidText(colour: 3)
              .visible(if: RemoteBool(RemoteVariable("subtitleShown", default: true)))
          }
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

    /// The specification's known limitation: the framed row's spacer edge stays at 0.
    @available(macOS 13.0, *)
    @Test func aFilledRowEndingInASpacerIsSpacedAsInSwiftUI() throws {
      let gaps = try SpacingPixels.swiftUIDistances {
        HStack {
          SwiftUIText(colour: 0)
          Spacer().frame(height: Self.side).background(Palette.color(1))
        }
        .frame(maxWidth: .infinity)
        Palette.square(2)
      }

      let painted = try SpacingPixels.remoteDocument {
        RemoteHStack {
          RemoteHStack {
            RemoteSolidText(colour: 0)
            RemoteSpacer().frame(height: RemoteFloat(SpacingMember.side))
              .background(.hex(Palette.rgb(1)))
          }
          .frame(maxWidth: .infinity)
          .flexWeight(1)
          Palette.remoteSquare(2)
        }
      }

      withKnownIssue("A framed row ending in a spacer loses the gap after it") {
        #expect(painted.mismatches(units: units([0, 1], [2]), gaps: gaps) == [])
      }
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

    /// A settings row as a client writes it: icon, title, `Spacer`, button.
    @available(macOS 13.0, *)
    @Test func aSettingsRowOfIconTitleSpacerAndButtonIsSpacedAsInSwiftUI() throws {
      let gaps = try SpacingPixels.swiftUIDistances {
        Palette.square(0)
        SwiftUIText(colour: 1)
        Spacer().frame(height: Self.side).background(Palette.color(2))
        Button(action: {}, label: { SwiftUIText(colour: 3) })
          .buttonStyle(.plain)
      }

      let painted = try SpacingPixels.remoteDocument {
        RemoteHStack {
          Palette.remoteSquare(0)
          RemoteSolidText(colour: 1)
          RemoteSpacer().frame(height: RemoteFloat(SpacingMember.side))
            .background(.hex(Palette.rgb(2)))
          RemoteButton(action: .host(id: 1)) { RemoteSolidText(colour: 3) }
            .buttonStyle(RemoteLabelOnly())
        }
      }

      #expect(painted.mismatches(units: units([0], [1], [2], [3]), gaps: gaps) == [])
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
    @Test func aZStackHoldingAFramedSpacerIsSpacedAsInSwiftUI() throws {
      let gaps = try SpacingPixels.swiftUIDistances {
        Palette.square(0)
        ZStack {
          Palette.square(1)
          Spacer().frame(width: SpacingMember.fixedSpacerLength)
        }
        Palette.square(2)
      }

      let painted = try SpacingPixels.remoteDocument {
        RemoteHStack {
          Palette.remoteSquare(0)
          RemoteZStack {
            Palette.remoteSquare(1)
            RemoteSpacer(length: RemoteFloat(Float(SpacingMember.fixedSpacerLength)))
          }
          Palette.remoteSquare(2)
        }
      }

      withKnownIssue("A framed spacer in a z-stack keeps the gaps SwiftUI drops") {
        #expect(painted.mismatches(units: units([0], [1], [2]), gaps: gaps) == [])
      }
    }

    @available(macOS 13.0, *)
    @Test(arguments: [true, false])
    func aColumnWithASquareUnderAPlayTimeIfKeepsItsGaps(isShown: Bool) throws {
      let gaps = try SpacingPixels.swiftUIDistancesAroundColumn {
        if isShown { Palette.square(3) }
      }

      let painted = try SpacingPixels.remoteColumnBetweenSquares {
        RemoteIf(RemoteBool(RemoteVariable("isShown", default: isShown))) {
          Palette.remoteSquare(3)
        }
      }

      #expect(painted.mismatches(units: units([0], [2, 3], [1]), gaps: gaps) == [])
    }

    @available(macOS 13.0, *)
    @Test(arguments: [true, false])
    func aColumnWithATextUnderAPlayTimeIfKeepsItsGaps(isShown: Bool) throws {
      let gaps = try SpacingPixels.swiftUIDistancesAroundColumn {
        if isShown { SwiftUIText(colour: 3) }
      }

      let painted = try SpacingPixels.remoteColumnBetweenSquares {
        RemoteIf(RemoteBool(RemoteVariable("isShown", default: isShown))) {
          RemoteSolidText(colour: 3)
        }
      }

      #expect(painted.mismatches(units: units([0], [2, 3], [1]), gaps: gaps) == [])
    }

    @available(macOS 13.0, *)
    @Test(arguments: [true, false])
    func aColumnWithASpacerInEachBranchOfAPlayTimeIfKeepsItsGaps(isShown: Bool) throws {
      let gaps = try SpacingPixels.swiftUIDistancesAroundColumn {
        if isShown {
          Spacer().frame(width: Self.side).background(Palette.color(3))
        } else {
          Spacer().frame(width: Self.side).background(Palette.color(4))
        }
      }

      let painted = try SpacingPixels.remoteColumnBetweenSquares {
        RemoteIf(RemoteBool(RemoteVariable("isShown", default: isShown))) {
          RemoteSpacer().frame(width: RemoteFloat(SpacingMember.side))
            .background(.hex(Palette.rgb(3)))
        } else: {
          RemoteSpacer().frame(width: RemoteFloat(SpacingMember.side))
            .background(.hex(Palette.rgb(4)))
        }
      }

      #expect(painted.mismatches(units: units([0], [2, 3, 4], [1]), gaps: gaps) == [])
    }

    @available(macOS 13.0, *)
    @Test(arguments: [true, false])
    func aColumnWithASpacerUnderAPlayTimeIfKeepsItsGaps(isShown: Bool) throws {
      let gaps = try SpacingPixels.swiftUIDistancesAroundColumn {
        if isShown { Spacer().frame(width: Self.side).background(Palette.color(3)) }
      }

      let painted = try SpacingPixels.remoteColumnBetweenSquares {
        RemoteIf(RemoteBool(RemoteVariable("isShown", default: isShown))) {
          RemoteSpacer().frame(width: RemoteFloat(SpacingMember.side))
            .background(.hex(Palette.rgb(3)))
        }
      }

      #expect(painted.mismatches(units: units([0], [2, 3], [1]), gaps: gaps) == [])
    }

    @available(macOS 13.0, *)
    @Test(arguments: [true, false])
    func aColumnWithASpacerShownByAPlayTimeConditionKeepsItsGaps(isShown: Bool) throws {
      let gaps = try SpacingPixels.swiftUIDistancesAroundColumn {
        if isShown { Spacer().frame(width: Self.side).background(Palette.color(3)) }
      }

      let painted = try SpacingPixels.remoteColumnBetweenSquares {
        RemoteSpacer().frame(width: RemoteFloat(SpacingMember.side))
          .background(.hex(Palette.rgb(3)))
          .visible(if: RemoteBool(RemoteVariable("isShown", default: isShown)))
      }

      #expect(painted.mismatches(units: units([0], [2, 3], [1]), gaps: gaps) == [])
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
    @Test func aRowHoldingOnlyASpacerHasNoGapBesideIt() throws {
      let gaps = try SpacingPixels.swiftUIDistancesBetweenSquares {
        HStack { Spacer().frame(height: Self.side).background(Palette.color(2)) }
      }

      let painted = try SpacingPixels.remoteBetweenSquares {
        RemoteHStack {
          RemoteSpacer().frame(height: RemoteFloat(SpacingMember.side))
            .background(.hex(Palette.rgb(2)))
        }
        .flexWeight(1)
      }

      #expect(painted.mismatches(units: units([0], [2], [1]), gaps: gaps) == [])
    }

    @available(macOS 13.0, *)
    @Test func aZStackHoldingOnlyASpacerHasNoGapBesideIt() throws {
      let gaps = try SpacingPixels.swiftUIDistancesBetweenSquares {
        ZStack { Spacer().background(Palette.color(2)) }
      }

      let painted = try SpacingPixels.remoteBetweenSquares {
        RemoteZStack { RemoteSpacer().background(.hex(Palette.rgb(2))) }.flexWeight(1)
      }

      #expect(painted.mismatches(units: units([0], [2], [1]), gaps: gaps) == [])
    }

    @available(macOS 13.0, *)
    @Test func aColumnHoldingOnlyASpacerIsSpacedOnBothSides() throws {
      let gaps = try SpacingPixels.swiftUIDistancesBetweenSquares {
        VStack { Spacer().frame(width: Self.side).background(Palette.color(2)) }
      }

      let painted = try SpacingPixels.remoteBetweenSquares {
        RemoteVStack {
          RemoteSpacer().frame(width: RemoteFloat(SpacingMember.side))
            .background(.hex(Palette.rgb(2)))
        }
      }

      #expect(painted.mismatches(units: units([0], [2], [1]), gaps: gaps) == [])
    }

    /// The specification's limitation (b): SwiftUI spaces the column while the square is shown.
    @available(macOS 13.0, *)
    @Test(arguments: [true, false])
    func aColumnWithARowOfOnlyAPlayTimeSquareHasSwiftUIsGaps(isShown: Bool) throws {
      let gaps = try SpacingPixels.swiftUIDistancesBetweenSquares {
        VStack {
          Palette.square(2)
          HStack { if isShown { Palette.square(3) } }
        }
      }

      let painted = try SpacingPixels.remoteBetweenSquares {
        RemoteVStack {
          Palette.remoteSquare(2)
          RemoteHStack { Self.shownSquare(3, isShown: isShown) }
        }
      }

      withKnownIssue("A side that changes while playing gets no gap") {
        #expect(painted.mismatches(units: units([0], [2, 3], [1]), gaps: gaps) == [])
      } when: {
        isShown
      }
    }

    @available(macOS 13.0, *)
    @Test func aColumnWithAZStackOfOnlyASpacerUnderASquareHasNoGapBesideIt() throws {
      let gaps = try SpacingPixels.swiftUIDistancesBetweenSquares {
        VStack {
          Palette.square(2)
          ZStack { Spacer().background(Palette.color(3)) }
        }
      }

      let painted = try SpacingPixels.remoteBetweenSquares {
        RemoteVStack {
          Palette.remoteSquare(2)
          RemoteZStack { RemoteSpacer().background(.hex(Palette.rgb(3))) }.flexWeight(1)
        }
        .flexWeight(1)
      }

      #expect(painted.mismatches(units: units([0], [2, 3], [1]), gaps: gaps) == [])
    }

    @available(macOS 13.0, *)
    @Test(arguments: [true, false])
    func aZStackWithARowOfOnlyAPlayTimeSquareKeepsItsGaps(isShown: Bool) throws {
      let gaps = try SpacingPixels.swiftUIDistancesBetweenSquares {
        ZStack {
          Palette.square(2)
          HStack { if isShown { Palette.square(3) } }
        }
      }

      let painted = try SpacingPixels.remoteBetweenSquares {
        RemoteZStack {
          Palette.remoteSquare(2)
          RemoteHStack { Self.shownSquare(3, isShown: isShown) }
        }
      }

      #expect(painted.mismatches(units: units([0], [2, 3], [1]), gaps: gaps) == [])
    }

    @available(macOS 13.0, *)
    @Test(arguments: [true, false])
    func aColumnWithARowEndingInAPlayTimeSquareKeepsItsGaps(isShown: Bool) throws {
      let gaps = try SpacingPixels.swiftUIDistancesBetweenSquares {
        VStack {
          Palette.square(2)
          HStack {
            Palette.square(3)
            if isShown { Palette.square(4) }
          }
        }
      }

      let painted = try SpacingPixels.remoteBetweenSquares {
        RemoteVStack {
          Palette.remoteSquare(2)
          RemoteHStack {
            Palette.remoteSquare(3)
            Self.shownSquare(4, isShown: isShown)
          }
        }
      }

      #expect(painted.mismatches(units: units([0], [2, 3, 4], [1]), gaps: gaps) == [])
    }

    @available(macOS 13.0, *)
    @Test(arguments: [true, false])
    func aColumnWithARowStartingWithAPlayTimeSquareKeepsItsGaps(isShown: Bool) throws {
      let gaps = try SpacingPixels.swiftUIDistancesBetweenSquares {
        VStack {
          Palette.square(2)
          HStack {
            if isShown { Palette.square(3) }
            Palette.square(4)
          }
        }
      }

      let painted = try SpacingPixels.remoteBetweenSquares {
        RemoteVStack {
          Palette.remoteSquare(2)
          RemoteHStack {
            Self.shownSquare(3, isShown: isShown)
            Palette.remoteSquare(4)
          }
        }
      }

      #expect(painted.mismatches(units: units([0], [2, 3, 4], [1]), gaps: gaps) == [])
    }

    @available(macOS 13.0, *)
    @Test(arguments: [true, false])
    func aRowEndingInAPlayTimeSquareKeepsItsGaps(isShown: Bool) throws {
      let gaps = try SpacingPixels.swiftUIDistancesBetweenSquares {
        HStack {
          Palette.square(2)
          if isShown { Palette.square(3) }
        }
      }

      let painted = try SpacingPixels.remoteBetweenSquares {
        RemoteHStack {
          Palette.remoteSquare(2)
          Self.shownSquare(3, isShown: isShown)
        }
      }

      #expect(painted.mismatches(units: units([0], [2, 3], [1]), gaps: gaps) == [])
    }

    @available(macOS 13.0, *)
    @Test func aRowEndingInASpacerBetweenSquaresKeepsOnlyTheGapBeforeIt() throws {
      let gaps = try SpacingPixels.swiftUIDistancesBetweenSquares {
        HStack {
          Palette.square(2)
          Spacer().frame(height: Self.side).background(Palette.color(3))
        }
      }

      let painted = try SpacingPixels.remoteBetweenSquares {
        RemoteHStack {
          Palette.remoteSquare(2)
          RemoteSpacer().frame(height: RemoteFloat(SpacingMember.side))
            .background(.hex(Palette.rgb(3)))
        }
        .flexWeight(1)
      }

      #expect(painted.mismatches(units: units([0], [2, 3], [1]), gaps: gaps) == [])
    }

    /// The specification's limitation (b): without the spacer SwiftUI spaces the row's end.
    @available(macOS 13.0, *)
    @Test(arguments: [true, false])
    func aRowEndingInAPlayTimeSpacerHasSwiftUIsGaps(isShown: Bool) throws {
      let gaps = try SpacingPixels.swiftUIDistancesBetweenSquares {
        HStack {
          Palette.square(2)
          if isShown { Spacer().frame(width: SpacingMember.fixedSpacerLength) }
        }
      }

      let painted = try SpacingPixels.remoteBetweenSquares {
        RemoteHStack {
          Palette.remoteSquare(2)
          RemoteIf(RemoteBool(RemoteVariable("isShown", default: isShown))) {
            RemoteSpacer(length: RemoteFloat(Float(SpacingMember.fixedSpacerLength)))
          }
        }
      }

      let spacerWidth = isShown ? CGFloat(SpacingMember.fixedSpacerLength) : 0
      let members = [
        SpacingUnit(colours: [0]), SpacingUnit(colours: [2]),
        SpacingUnit(unpaintedWidth: spacerWidth), SpacingUnit(colours: [1]),
      ]
      // The spacer is the row's own subview: SwiftUI's two gaps around it are inside the row.
      let rowGaps = [gaps[0], 0, gaps[1]]
      withKnownIssue("A side that changes while playing gets no gap") {
        #expect(painted.mismatches(units: members, gaps: rowGaps) == [])
      } when: {
        !isShown
      }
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

    /// The specification's limitation (a): a gap box could not disappear with the member.
    @available(macOS 13.0, *)
    @Test(arguments: [true, false])
    func aPlayTimeIfInARowHasSwiftUIsGaps(isShown: Bool) throws {
      let gaps = try SpacingPixels.swiftUIDistancesBetweenSquares {
        if isShown { Palette.square(2) }
      }

      let painted = try SpacingPixels.remoteBetweenSquares {
        Self.shownSquare(2, isShown: isShown)
      }

      let members = isShown ? units([0], [2], [1]) : units([0], [1])
      withKnownIssue("No gap beside a member that may be absent") {
        #expect(painted.mismatches(units: members, gaps: gaps) == [])
      }
    }

    /// The specification's limitation (a), for a member hidden by a condition.
    @available(macOS 13.0, *)
    @Test(arguments: [true, false])
    func aMemberShownByAPlayTimeConditionHasSwiftUIsGaps(isShown: Bool) throws {
      let gaps = try SpacingPixels.swiftUIDistancesBetweenSquares {
        if isShown { Palette.square(2) }
      }

      let painted = try SpacingPixels.remoteBetweenSquares {
        Palette.remoteSquare(2)
          .visible(if: RemoteBool(RemoteVariable("isShown", default: isShown)))
      }

      let members = isShown ? units([0], [2], [1]) : units([0], [1])
      withKnownIssue("No gap beside a member that may be absent") {
        #expect(painted.mismatches(units: members, gaps: gaps) == [])
      }
    }

    @available(macOS 13.0, *)
    @Test func anAutomaticRowInAPagedScrollViewSpacesItsMembers() throws {
      let pageCount = 2
      let gaps = try SpacingPixels.swiftUIDistances {
        Palette.square(0)
        Palette.square(1)
      }

      let painted = try SpacingPixels.remoteDocument {
        RemoteScrollView(pageCount: pageCount) {
          RemoteHStack {
            Palette.remoteSquare(0)
            Palette.remoteSquare(1)
          }
        }
      }

      #expect(painted.mismatches(units: units([0], [1]), gaps: gaps) == [])
    }

    private static func shownSquare(_ colour: Int, isShown: Bool) -> some RemoteView {
      RemoteIf(RemoteBool(RemoteVariable("isShown\(colour)", default: isShown))) {
        SpacingPalette.remoteSquare(colour)
      }
    }

    private func units(_ colours: [Int]...) -> [SpacingUnit] {
      colours.map { SpacingUnit(colours: $0) }
    }
  }

  /// Text in its background's colour, so its box is solid.
  private struct SwiftUIText: View {
    let colour: Int

    var body: some View {
      Text(SpacingMember.textContent).foregroundColor(SpacingPalette.color(colour))
        .background(SpacingPalette.color(colour))
    }
  }

  private struct RemoteSolidText: RemoteView {
    let colour: Int

    var body: some RemoteView {
      RemoteText(SpacingMember.textContent).foregroundStyle(.hex(SpacingPalette.rgb(colour)))
        .background(.hex(SpacingPalette.rgb(colour)))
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
