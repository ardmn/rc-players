#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import RcCreation
  import SwiftUI
  import Testing

  /// Members that a play-time value shows or hides, in a column or beside the squares.
  @MainActor @Suite struct HStackAutomaticSpacingPlayTimeMemberTests: HStackAutomaticSpacingSuite {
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
  }
#endif
