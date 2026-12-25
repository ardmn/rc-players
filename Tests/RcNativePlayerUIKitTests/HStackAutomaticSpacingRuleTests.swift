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
    private static let explicitSpacing = 4.0
    /// The palette colours of the two squares, of a member between them and of the closing bar.
    private static let comparedColours = 0..<6
    private static let barColour = 5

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

      #expect(painted.mismatches(units: units([0, 1], [2]), gaps: gaps) == [])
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

      #expect(painted.mismatches(units: units([0], [1], [2]), gaps: gaps) == [])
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
        RemoteScrollView(.horizontal, pageCount: pageCount) {
          RemoteHStack {
            Palette.remoteSquare(0)
            Palette.remoteSquare(1)
          }
        }
      }

      #expect(painted.mismatches(units: units([0], [1]), gaps: gaps) == [])
    }

    @available(macOS 13.0, *)
    @Test func aSettingsRowWithAFilledTitleRowKeepsTheGapBeforeItsChevron() throws {
      let gaps = try SpacingPixels.swiftUIDistances {
        Palette.square(0)
        HStack {
          SwiftUIText(colour: 2)
          Spacer().frame(height: Self.side).background(Palette.color(3))
        }
        .frame(maxWidth: .infinity)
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
          .frame(maxWidth: .infinity)
          .flexWeight(1)
          Palette.remoteSquare(1)
        }
      }

      #expect(painted.mismatches(units: units([0], [2, 3], [1]), gaps: gaps) == [])
    }

    @available(macOS 13.0, *)
    @Test(arguments: FramedMember.allCases)
    func aPaddedOrFramedMemberIsSpacedAsInSwiftUI(member: FramedMember) throws {
      let mismatches = try Self.mismatchesWithSwiftUIGaps(swiftUI: member.swiftUI) {
        member.remote
      }

      #expect(mismatches == [])
    }

    /// An inset read while playing may be zero, so it gives no gap: SwiftUI's at 4 is a limitation.
    @available(macOS 13.0, *)
    @Test(arguments: [0.0, 4.0])
    func aRowEndingInASpacerWithAPlayTimeTrailingInsetHasSwiftUIsGaps(inset: Double) throws {
      let member = HStack {
        SpacingPalette.square(2)
        Spacer()
      }
      .padding(.trailing, CGFloat(inset)).background(Palette.color(4))

      let mismatches = try Self.mismatchesWithSwiftUIGaps(swiftUI: member) {
        RemoteHStack {
          Palette.remoteSquare(2)
          RemoteSpacer()
        }
        .padding(.trailing, RemoteFloat(RemoteVariable("inset", default: inset)))
        .background(.hex(Palette.rgb(4)))
        .flexWeight(1)
      }

      withKnownIssue("No gap beside a side that changes while playing") {
        #expect(mismatches == [])
      } when: {
        inset > 0
      }
    }

    @available(macOS 13.0, *)
    @Test(arguments: [true, false])
    func aFilledRowWithASpacerUnderAPlayTimeIfIsSpacedOnBothSides(isShown: Bool) throws {
      let member = HStack {
        SpacingPalette.square(2)
        if isShown { Spacer() }
      }
      .frame(maxWidth: .infinity).background(Palette.color(4))

      let mismatches = try Self.mismatchesWithSwiftUIGaps(swiftUI: member) {
        RemoteHStack {
          Palette.remoteSquare(2)
          RemoteIf(RemoteBool(RemoteVariable("isShown", default: isShown))) { RemoteSpacer() }
        }
        .frame(maxWidth: .infinity).background(.hex(Palette.rgb(4))).flexWeight(1)
      }

      #expect(mismatches == [])
    }

    @available(macOS 13.0, *)
    @Test(arguments: [true, false])
    func aColumnHoldingAFilledRowUnderAPlayTimeIfIsSpacedOnBothSides(isShown: Bool) throws {
      let member = VStack {
        if isShown {
          HStack {
            SpacingPalette.square(2)
            Spacer()
          }
          .frame(maxWidth: .infinity)
        }
        SpacingPalette.square(3)
      }
      .background(Palette.color(4))

      let mismatches = try Self.mismatchesWithSwiftUIGaps(swiftUI: member) {
        RemoteVStack {
          RemoteIf(RemoteBool(RemoteVariable("isShown", default: isShown))) {
            RemoteHStack {
              Palette.remoteSquare(2)
              RemoteSpacer()
            }
          }
          .frame(maxWidth: .infinity)
          Palette.remoteSquare(3)
        }
        .background(.hex(Palette.rgb(4))).flexWeight(1)
      }

      #expect(mismatches == [])
    }

    @available(macOS 13.0, *)
    @Test(arguments: [true, false])
    func aColumnOfOneSquarePerBranchIsSpacedOnBothSides(isShown: Bool) throws {
      let member = VStack {
        if isShown { SpacingPalette.square(2) } else { SpacingPalette.square(3) }
      }

      let mismatches = try Self.mismatchesWithSwiftUIGaps(swiftUI: member) {
        RemoteVStack {
          RemoteIf(RemoteBool(RemoteVariable("isShown", default: isShown))) {
            Palette.remoteSquare(2)
          } else: {
            Palette.remoteSquare(3)
          }
        }
      }

      #expect(mismatches == [])
    }

    /// Two views that take turns: each `visible(if:)` counts on its own.
    @available(macOS 13.0, *)
    @Test(arguments: [true, false])
    func aColumnOfTwoViewsThatTakeTurnsHasSwiftUIsGaps(isFirst: Bool) throws {
      let member = VStack { SpacingPalette.square(isFirst ? 2 : 3) }
      let flag = RemoteBool(RemoteVariable("isFirst", default: isFirst))

      let mismatches = try Self.mismatchesWithSwiftUIGaps(swiftUI: member) {
        RemoteVStack {
          Palette.remoteSquare(2).visible(if: flag)
          Palette.remoteSquare(3).visible(if: !flag)
        }
      }

      withKnownIssue("No gap beside a member that may be absent") {
        #expect(mismatches == [])
      }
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

    /// The plain style adds no view of its own, so SwiftUI looks through it to the empty label.
    @available(macOS 13.0, *)
    @Test func aColumnEndingInAButtonWithAnEmptyLabelHasSwiftUIsGaps() throws {
      let member = VStack {
        SpacingPalette.square(2)
        Button(action: {}, label: {}).buttonStyle(.plain)
      }

      let mismatches = try Self.mismatchesWithSwiftUIGaps(swiftUI: member) {
        RemoteVStack {
          Palette.remoteSquare(2)
          RemoteButton(action: .host(id: 1)) {}
        }
      }

      #expect(mismatches == [])
    }

    @available(macOS 13.0, *)
    @Test(arguments: ButtonLabel.allCases)
    func aPlainButtonIsSpacedByItsLabelAsInSwiftUI(label: ButtonLabel) throws {
      let mismatches = try Self.mismatchesWithSwiftUIGaps(swiftUI: label.swiftUIButton) {
        label.remoteButton
      }

      #expect(mismatches == [])
    }

    @available(macOS 13.0, *)
    @Test(arguments: ButtonLabel.allCases)
    func aColumnEndingInAPlainButtonIsSpacedAsInSwiftUI(label: ButtonLabel) throws {
      let member = VStack {
        SpacingPalette.square(2)
        label.swiftUIButton
      }

      let mismatches = try Self.mismatchesWithSwiftUIGaps(swiftUI: member) {
        RemoteVStack {
          Palette.remoteSquare(2)
          label.remoteButton
        }
      }

      #expect(mismatches == [])
    }

    /// The label leaves while playing, and the button stays as an empty stack.
    @available(macOS 13.0, *)
    @Test func aColumnEndingInAButtonWhoseLabelIsHiddenHasNoGapBesideIt() throws {
      let member = VStack {
        SpacingPalette.square(2)
        ButtonLabel.none.swiftUIButton
      }

      let mismatches = try Self.mismatchesWithSwiftUIGaps(swiftUI: member) {
        RemoteVStack {
          Palette.remoteSquare(2)
          RemoteButton(action: .host(id: 1)) {
            RemoteIf(RemoteBool(RemoteVariable("isShown", default: false))) {
              Palette.remoteSquare(3)
            }
          }
        }
      }

      #expect(mismatches == [])
    }

    @available(macOS 13.0, *)
    @Test func aButtonThatIsGoneLeavesTheGapOfItsNeighbours() throws {
      let mismatches = try Self.mismatchesWithSwiftUIGaps(swiftUI: EmptyView()) {
        RemoteButton(action: .host(id: 1)) { Palette.remoteSquare(3) }.visibility(.gone)
      }

      #expect(mismatches == [])
    }

    @available(macOS 13.0, *)
    @Test func aGoneButtonWithALabelOfTwoViewsLeavesTheGapOfItsNeighbours() throws {
      let mismatches = try Self.mismatchesWithSwiftUIGaps(swiftUI: EmptyView()) {
        RemoteButton(action: .host(id: 1)) {
          Palette.remoteSquare(2)
          Palette.remoteSquare(3)
        }.visibility(.gone)
      }

      #expect(mismatches == [])
    }

    @available(macOS 13.0, *)
    @Test func aButtonWithALabelOfTwoViewsIsSpacedAsInSwiftUI() throws {
      // SwiftUI lays a label of several views out as a row.
      let labelGaps = try SpacingPixels.swiftUIDistances {
        Palette.square(2)
        Palette.square(3)
      }
      let gaps = try SpacingPixels.swiftUIDistances {
        Palette.square(0)
        Button(
          action: {},
          label: {
            Palette.square(2)
            Palette.square(3)
          }
        )
        .buttonStyle(.plain)
        Palette.square(1)
      }

      let painted = try SpacingPixels.remoteDocument {
        RemoteHStack {
          Palette.remoteSquare(0)
          RemoteButton(action: .host(id: 1)) {
            Palette.remoteSquare(2)
            Palette.remoteSquare(3)
          }
          Palette.remoteSquare(1)
        }
      }

      #expect(painted.mismatches(units: units([0], [2, 3], [1]), gaps: gaps) == [])
      #expect(painted.mismatches(units: units([2], [3]), gaps: labelGaps) == [])
    }

    /// The condition is the button's, not its label's: the column's other view keeps the gap.
    @available(macOS 13.0, *)
    @Test(arguments: ShownLabel.allCases)
    func aColumnEndingInAButtonShownWhilePlayingKeepsItsGaps(label: ShownLabel) throws {
      let side = RemoteFloat(SpacingMember.side)
      let member = VStack {
        SpacingPalette.square(2)
        Button(action: {}, label: { SpacingPalette.square(3) }).buttonStyle(.plain)
      }

      let mismatches = try Self.mismatchesWithSwiftUIGaps(swiftUI: member) {
        RemoteVStack {
          Palette.remoteSquare(2)
          RemoteButton(action: .host(id: 1)) {
            switch label {
            case .square: Palette.remoteSquare(3)
            case .canvas:
              RemoteCanvas { context, size in
                context.fill(.rect(size.bounds), with: .hex(Palette.rgb(3)))
              }
              .frame(width: side, height: side)
            case .button: RemoteButton(action: .host(id: 2)) { Palette.remoteSquare(3) }
            }
          }
          .visible(if: RemoteBool(RemoteVariable("isShown", default: true)))
        }
      }

      #expect(mismatches == [])
    }

    /// Beside a view in a column, an empty button counts only by its side: a frame or a padding
    /// makes that side a view's.
    @available(macOS 13.0, *)
    @Test(arguments: ButtonModifier.allCases)
    func aColumnEndingInAModifiedEmptyButtonIsSpacedAsInSwiftUI(modifier: ButtonModifier) throws {
      let member = VStack {
        SpacingPalette.square(2)
        modifier.swiftUI(ButtonLabel.none.swiftUIButton)
      }

      let mismatches = try Self.mismatchesWithSwiftUIGaps(swiftUI: member) {
        RemoteVStack {
          Palette.remoteSquare(2)
          modifier.remote(ButtonLabel.none.remoteButton)
        }
      }

      #expect(mismatches == [])
    }

    /// A button style of the author's own is the view its body is, without a stack around it.
    @available(macOS 13.0, *)
    @Test func aStyleThatDrawsNothingLeavesTheGapOfItsNeighbours() throws {
      struct SwiftUILabelOnly: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View { configuration.label }
      }
      let member = Button(action: {}, label: { EmptyView() }).buttonStyle(SwiftUILabelOnly())

      let mismatches = try Self.mismatchesWithSwiftUIGaps(swiftUI: member) {
        ButtonLabel.none.remoteButton.buttonStyle(RemoteLabelOnly())
      }

      #expect(mismatches == [])
    }

    @available(macOS 13.0, *)
    @Test(arguments: SpacerZStack.allCases)
    func aZStackOfSpacersIsSpacedAsInSwiftUI(stack: SpacerZStack) throws {
      let mismatches = try Self.mismatchesWithSwiftUIGaps(swiftUI: stack.swiftUI) {
        stack.remote.flexWeight(1)
      }

      #expect(mismatches == [])
    }

    /// SwiftUI spaces a row around an erased spacer as a view; the writer sees the spacer in it.
    @available(macOS 13.0, *)
    @Test func aFramedRowOfAnErasedSpacerHasSwiftUIsGaps() throws {
      let width = 2 * Self.side
      let member = HStack { AnyView(Spacer()) }.frame(width: width).background(Palette.color(4))

      let mismatches = try Self.mismatchesWithSwiftUIGaps(swiftUI: member) {
        RemoteHStack { AnyRemoteView(RemoteSpacer()) }.frame(width: RemoteFloat(Float(width)))
          .background(.hex(Palette.rgb(4)))
      }

      withKnownIssue("No gap beside a framed row whose one view is an erased spacer") {
        #expect(mismatches == [])
      }
    }

    /// An explicit row's own gap is padding it writes, which must not space the spacer it is on.
    @available(macOS 13.0, *)
    @Test(arguments: [true, false])
    func anExplicitRowStartingWithAnIfAndASpacerIsSpacedAsInSwiftUI(isShown: Bool) throws {
      let member = HStack(spacing: CGFloat(Self.explicitSpacing)) {
        if isShown { SpacingPalette.square(2) }
        Spacer()
        SpacingPalette.color(3).frame(maxWidth: .infinity).frame(height: Self.side)
      }

      let mismatches = try Self.mismatchesWithSwiftUIGaps(swiftUI: member) {
        RemoteHStack(spacing: Self.explicitSpacing) {
          RemoteIf(RemoteBool(RemoteVariable("isShown", default: isShown))) {
            Palette.remoteSquare(2)
          }
          RemoteSpacer()
          RemoteColor.hex(Palette.rgb(3)).frame(height: RemoteFloat(SpacingMember.side))
            .flexWeight(1)
        }
        .flexWeight(1)
      }

      withKnownIssue("No gap beside a side that changes while playing") {
        #expect(mismatches == [])
      } when: {
        isShown
      }
    }

    /// Where the automatic row of a square, a member and a square paints unlike the same row with
    /// SwiftUI's own two gaps written out, for every palette colour. A flexible bar closes both
    /// rows, so that a gap moves the second square even beside an unpainted flexible member.
    @available(macOS 13.0, *)
    private static func mismatchesWithSwiftUIGaps(
      swiftUI: some View, @RemoteViewBuilder remote: () -> some RemoteStackContent
    ) throws -> [String] {
      var gaps = try SpacingPixels.swiftUIDistancesBetweenSquares { swiftUI }
      // A member that is no view leaves the squares side by side, with one gap.
      if gaps.count == 1 { gaps.append(0) }
      try #require(gaps.count == 2)
      let barGap = try #require(
        SpacingPixels.swiftUIDistancesBetweenSquares {}.first)
      let member = remote()
      let bar = RemoteColor.hex(Palette.rgb(barColour))
        .frame(height: RemoteFloat(SpacingMember.side))
        .flexWeight(1)
      let row = { (gaps: [CGFloat]) throws -> SpacingPixels in
        try SpacingPixels.remoteDocument {
          RemoteHStack(spacing: 0) {
            Palette.remoteSquare(0)
            if gaps[0] > 0 { RemoteSpacer(length: RemoteFloat(Float(gaps[0]))) }
            member
            if gaps[1] > 0 { RemoteSpacer(length: RemoteFloat(Float(gaps[1]))) }
            Palette.remoteSquare(1)
            RemoteSpacer(length: RemoteFloat(Float(barGap)))
            bar
          }
        }
      }
      let expected = try row(gaps)
      let painted = try SpacingPixels.remoteDocument {
        RemoteHStack {
          Palette.remoteSquare(0)
          member
          Palette.remoteSquare(1)
          bar
        }
      }
      let extent = { (pixels: SpacingPixels, colour: Int) in
        pixels.extent(of: [colour]).map { "\($0.minX)...\($0.maxX)" } ?? "unpainted"
      }
      // The comparison must see the second square, and a gap must move something it sees.
      #expect(extent(expected, 1) != "unpainted")
      if gaps.contains(where: { $0 > 0 }) {
        let unspaced = try row([0, 0])
        #expect(comparedColours.contains { extent(expected, $0) != extent(unspaced, $0) })
      }
      return comparedColours.compactMap { colour in
        guard extent(painted, colour) != extent(expected, colour) else { return nil }
        return "colour \(colour) at \(extent(painted, colour)), expected "
          + "\(extent(expected, colour)) with gaps \(gaps)"
      }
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

  /// The rows of the specification's table of paddings and frames, each a member between two
  /// squares. A stack's only view keeps its own type, as SwiftUI spaces an `AnyView` differently.
  /// Colours 2 and 3 are the member's views and 4 its background, which changes no spacing.
  enum FramedMember: CaseIterable {
    case rowEndingInSpacer, fixedHeightRow, zeroPaddedRow, verticallyPaddedRow
    case leadingPaddedRow, filledRow, fixedWidthRow, trailingPaddedRow
    case fixedWidthEmptyRow, fixedHeightEmptyRow, leadingPaddedEmptyRow
    case fixedWidthSpacer, leadingPaddedSpacer, zeroPaddedFixedWidthSpacer
    case leadingPaddedFixedWidthSpacer, fixedWidthLeadingPaddedSpacer
    case leadingPaddedFixedHeightSpacer
    case columnOfAFixedHeightSpacer, columnOfAFixedLengthSpacer, zStackOfAFixedLengthSpacer
    case zStackOfAFixedHeightSpacer, zStackOfAZeroPaddedSpacer, zStackOfAZeroPaddedEmptyRow
    case zStackOfABackgroundSpacer, zStackOfAPlainSpacer
    case filledRowOfASpacer, filledZStackOfASpacer, columnOfAFilledRowOfASpacer
    case columnOfAFilledZStackOfASpacer, rowOfASpacerFramedTwice
    case filledRowOfTwoSpacers, filledZStackOfTwoSpacers

    private static let width: Float = 60
    private static let height: Float = 40
    private static let inset: Float = 4
    private static let spacerLength = SpacingMember.fixedSpacerLength

    @available(macOS 13.0, *)
    @MainActor @ViewBuilder var swiftUI: some View {
      let width = CGFloat(Self.width)
      let height = CGFloat(Self.height)
      let inset = CGFloat(Self.inset)
      let row = HStack {
        SpacingPalette.square(2)
        Spacer()
      }
      let background = SpacingPalette.color(4)
      let square = SpacingPalette.square(2)
      switch self {
      case .rowEndingInSpacer: row.background(background)
      case .fixedHeightRow: row.frame(height: height).background(background)
      case .zeroPaddedRow: row.padding(0).background(background)
      case .verticallyPaddedRow: row.padding(.vertical, inset).background(background)
      case .leadingPaddedRow: row.padding(.leading, inset).background(background)
      case .filledRow: row.frame(maxWidth: .infinity).background(background)
      case .fixedWidthRow: row.frame(width: width).background(background)
      case .trailingPaddedRow: row.padding(.trailing, inset).background(background)
      case .fixedWidthEmptyRow: HStack {}.frame(width: width)
      case .fixedHeightEmptyRow: HStack {}.frame(height: height)
      case .leadingPaddedEmptyRow: HStack {}.padding(.leading, inset)
      case .fixedWidthSpacer: Spacer().frame(width: width).background(background)
      case .leadingPaddedSpacer: Spacer().padding(.leading, inset).background(background)
      case .zeroPaddedFixedWidthSpacer:
        Spacer().padding(0).frame(width: width).background(background)
      case .leadingPaddedFixedWidthSpacer:
        Spacer().padding(.leading, inset).frame(width: width).background(background)
      case .fixedWidthLeadingPaddedSpacer:
        Spacer().frame(width: width).padding(.leading, inset).background(background)
      case .leadingPaddedFixedHeightSpacer:
        Spacer().padding(.leading, inset).frame(height: height).background(background)
      case .columnOfAFixedHeightSpacer:
        VStack {
          Spacer().frame(height: height)
          square
        }
        .background(background)
      case .columnOfAFixedLengthSpacer:
        VStack {
          square
          Spacer().frame(height: Self.spacerLength)
        }
      case .zStackOfAFixedLengthSpacer:
        ZStack {
          Spacer().frame(width: Self.spacerLength)
          square
        }
      case .zStackOfAFixedHeightSpacer:
        ZStack {
          Spacer().frame(height: height)
          square
        }
        .background(background)
      case .zStackOfAZeroPaddedSpacer:
        ZStack {
          Spacer().padding(0)
          square
        }
        .background(background)
      case .zStackOfAZeroPaddedEmptyRow:
        ZStack {
          HStack {}.padding(0)
          square
        }
      case .zStackOfABackgroundSpacer:
        ZStack {
          Spacer().background(SpacingPalette.color(3))
          square
        }
        .background(background)
      case .zStackOfAPlainSpacer:
        ZStack {
          Spacer()
          square
        }
        .background(background)
      case .filledRowOfASpacer:
        HStack { Spacer() }.frame(maxWidth: .infinity).background(background)
      case .filledZStackOfASpacer:
        ZStack { Spacer() }.frame(maxWidth: .infinity).background(background)
      case .columnOfAFilledRowOfASpacer:
        VStack {
          HStack { Spacer() }.frame(maxWidth: .infinity)
        }
        .background(background)
      case .columnOfAFilledZStackOfASpacer:
        VStack {
          ZStack { Spacer() }.frame(maxWidth: .infinity)
        }
        .background(background)
      case .rowOfASpacerFramedTwice:
        HStack { Spacer() }.frame(height: height).frame(width: width).background(background)
      case .filledRowOfTwoSpacers:
        HStack {
          Spacer()
          Spacer()
        }
        .frame(maxWidth: .infinity).background(background)
      case .filledZStackOfTwoSpacers:
        ZStack {
          Spacer()
          Spacer()
        }
        .frame(maxWidth: .infinity).background(background)
      }
    }

    /// The same member; a flex weight stands for the width SwiftUI gives it in a row.
    @MainActor @RemoteViewBuilder var remote: some RemoteStackContent {
      let width = RemoteFloat(Self.width)
      let height = RemoteFloat(Self.height)
      let inset = RemoteFloat(Float(Self.inset))
      let length = RemoteFloat(Float(Self.spacerLength))
      let row = RemoteHStack {
        SpacingPalette.remoteSquare(2)
        RemoteSpacer()
      }
      let background = RemoteColor.hex(SpacingPalette.rgb(4))
      let square = SpacingPalette.remoteSquare(2)
      switch self {
      case .rowEndingInSpacer: row.background(background).flexWeight(1)
      case .fixedHeightRow: row.frame(height: height).background(background).flexWeight(1)
      case .zeroPaddedRow: row.padding(0).background(background).flexWeight(1)
      case .verticallyPaddedRow:
        row.padding(.vertical, inset).background(background).flexWeight(1)
      case .leadingPaddedRow: row.padding(.leading, inset).background(background).flexWeight(1)
      case .filledRow: row.frame(maxWidth: .infinity).background(background).flexWeight(1)
      case .fixedWidthRow: row.frame(width: width).background(background)
      case .trailingPaddedRow: row.padding(.trailing, inset).background(background).flexWeight(1)
      case .fixedWidthEmptyRow: RemoteHStack {}.frame(width: width)
      case .fixedHeightEmptyRow: RemoteHStack {}.frame(height: height)
      case .leadingPaddedEmptyRow: RemoteHStack {}.padding(.leading, inset)
      case .fixedWidthSpacer: RemoteSpacer().frame(width: width).background(background)
      case .leadingPaddedSpacer: RemoteSpacer().padding(.leading, inset).background(background)
      case .zeroPaddedFixedWidthSpacer:
        RemoteSpacer().padding(0).frame(width: width).background(background)
      case .leadingPaddedFixedWidthSpacer:
        RemoteSpacer().padding(.leading, inset).frame(width: width).background(background)
      case .fixedWidthLeadingPaddedSpacer:
        RemoteSpacer().frame(width: width).padding(.leading, inset).background(background)
      case .leadingPaddedFixedHeightSpacer:
        RemoteSpacer().padding(.leading, inset).frame(height: height).background(background)
      case .columnOfAFixedHeightSpacer:
        RemoteVStack {
          RemoteSpacer().frame(height: height)
          square
        }
        .background(background)
      case .columnOfAFixedLengthSpacer:
        RemoteVStack {
          square
          RemoteSpacer(length: length)
        }
      case .zStackOfAFixedLengthSpacer:
        RemoteZStack {
          RemoteSpacer(length: length)
          square
        }
      case .zStackOfAFixedHeightSpacer:
        RemoteZStack {
          RemoteSpacer().frame(height: height)
          square
        }
        .background(background).flexWeight(1)
      case .zStackOfAZeroPaddedSpacer:
        RemoteZStack {
          RemoteSpacer().padding(0)
          square
        }
        .background(background).flexWeight(1)
      case .zStackOfAZeroPaddedEmptyRow:
        RemoteZStack {
          RemoteHStack {}.padding(0)
          square
        }
      case .zStackOfABackgroundSpacer:
        RemoteZStack {
          RemoteSpacer().background(.hex(SpacingPalette.rgb(3)))
          square
        }
        .background(background).flexWeight(1)
      case .zStackOfAPlainSpacer:
        RemoteZStack {
          RemoteSpacer()
          square
        }
        .background(background).flexWeight(1)
      case .filledRowOfASpacer:
        RemoteHStack { RemoteSpacer() }.frame(maxWidth: .infinity).background(background)
          .flexWeight(1)
      case .filledZStackOfASpacer:
        RemoteZStack { RemoteSpacer() }.frame(maxWidth: .infinity).background(background)
          .flexWeight(1)
      case .columnOfAFilledRowOfASpacer:
        RemoteVStack {
          RemoteHStack { RemoteSpacer() }.frame(maxWidth: .infinity)
        }
        .background(background).flexWeight(1)
      case .columnOfAFilledZStackOfASpacer:
        RemoteVStack {
          RemoteZStack { RemoteSpacer() }.frame(maxWidth: .infinity)
        }
        .background(background).flexWeight(1)
      case .rowOfASpacerFramedTwice:
        RemoteHStack { RemoteSpacer() }.frame(height: height).frame(width: width)
          .background(background)
      case .filledRowOfTwoSpacers:
        RemoteHStack {
          RemoteSpacer()
          RemoteSpacer()
        }
        .frame(maxWidth: .infinity).background(background).flexWeight(1)
      case .filledZStackOfTwoSpacers:
        RemoteZStack {
          RemoteSpacer()
          RemoteSpacer()
        }
        .frame(maxWidth: .infinity).background(background).flexWeight(1)
      }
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
  /// What a plain button is made around, when that is no view SwiftUI spaces.
  @MainActor enum ButtonLabel: CaseIterable {
    case none, emptyRow, spacer

    @ViewBuilder private var swiftUI: some View {
      switch self {
      case .none: EmptyView()
      case .emptyRow: HStack {}
      case .spacer: Spacer()
      }
    }

    var swiftUIButton: some View {
      Button(action: {}, label: { swiftUI }).buttonStyle(.plain)
    }

    private var remote: AnyRemoteView {
      switch self {
      case .none: AnyRemoteView(EmptyRemoteView())
      case .emptyRow: AnyRemoteView(RemoteHStack {})
      case .spacer: AnyRemoteView(RemoteSpacer())
      }
    }

    var remoteButton: RemoteButton<AnyRemoteView> {
      RemoteButton(action: .host(id: 1)) { remote }
    }
  }

  /// The label of a button that is shown while playing.
  enum ShownLabel: CaseIterable {
    case square, canvas, button
  }

  /// What a button is changed by from the outside.
  @available(macOS 13.0, *)
  @MainActor enum ButtonModifier: CaseIterable {
    case none, frameWidth, frameHeight, padding, leadingPadding

    private static let inset: CGFloat = 4

    @ViewBuilder func swiftUI(_ button: some View) -> some View {
      switch self {
      case .none: button
      case .frameWidth: button.frame(width: CGFloat(SpacingMember.side))
      case .frameHeight: button.frame(height: CGFloat(SpacingMember.side))
      case .padding: button.padding(Self.inset)
      case .leadingPadding: button.padding(.leading, Self.inset)
      }
    }

    func remote(_ button: some RemoteView) -> AnyRemoteView {
      switch self {
      case .none: AnyRemoteView(button)
      case .frameWidth: AnyRemoteView(button.frame(width: RemoteFloat(SpacingMember.side)))
      case .frameHeight: AnyRemoteView(button.frame(height: RemoteFloat(SpacingMember.side)))
      case .padding: AnyRemoteView(button.padding(RemoteFloat(Float(Self.inset))))
      case .leadingPadding: AnyRemoteView(button.padding(.leading, RemoteFloat(Float(Self.inset))))
      }
    }
  }

  /// Z-stacks that hold spacers and columns of one spacer, with and without a view SwiftUI spaces.
  @MainActor enum SpacerZStack: CaseIterable {
    case spacerAndColumn, columnAndSpacer, emptyRowAndColumn, spacerAndNestedColumn
    case columnAlone, twoColumns, spacerAndFramedColumn, spacerAndColumnOfTwo

    @ViewBuilder var swiftUI: some View {
      switch self {
      case .spacerAndColumn:
        ZStack {
          Spacer()
          VStack { Spacer() }
        }
      case .columnAndSpacer:
        ZStack {
          VStack { Spacer() }
          Spacer()
        }
      case .emptyRowAndColumn:
        ZStack {
          HStack {}
          VStack { Spacer() }
        }
      case .spacerAndNestedColumn:
        ZStack {
          Spacer()
          HStack { VStack { Spacer() } }
        }
      case .columnAlone:
        ZStack { VStack { Spacer() } }
      case .twoColumns:
        ZStack {
          VStack { Spacer() }
          VStack { Spacer() }
        }
      case .spacerAndFramedColumn:
        ZStack {
          Spacer()
          VStack { Spacer() }.frame(height: CGFloat(SpacingMember.side))
        }
      case .spacerAndColumnOfTwo:
        ZStack {
          Spacer()
          VStack {
            Spacer()
            Spacer()
          }
        }
      }
    }

    var remote: AnyRemoteView {
      let column = RemoteVStack { RemoteSpacer() }
      switch self {
      case .spacerAndColumn:
        return AnyRemoteView(
          RemoteZStack {
            RemoteSpacer()
            column
          })
      case .columnAndSpacer:
        return AnyRemoteView(
          RemoteZStack {
            column
            RemoteSpacer()
          })
      case .emptyRowAndColumn:
        return AnyRemoteView(
          RemoteZStack {
            RemoteHStack {}
            column
          })
      case .spacerAndNestedColumn:
        return AnyRemoteView(
          RemoteZStack {
            RemoteSpacer()
            RemoteHStack { column }
          })
      case .columnAlone:
        return AnyRemoteView(RemoteZStack { column })
      case .twoColumns:
        return AnyRemoteView(
          RemoteZStack {
            column
            column
          })
      case .spacerAndFramedColumn:
        return AnyRemoteView(
          RemoteZStack {
            RemoteSpacer()
            column.frame(height: RemoteFloat(SpacingMember.side))
          })
      case .spacerAndColumnOfTwo:
        return AnyRemoteView(
          RemoteZStack {
            RemoteSpacer()
            RemoteVStack {
              RemoteSpacer()
              RemoteSpacer()
            }
          })
      }
    }
  }
#endif
