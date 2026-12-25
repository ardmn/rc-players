#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import RcCreation
  import SwiftUI
  import Testing

  /// Sides of a stack that change while playing: a view, a spacer or an inset at its edge.
  @MainActor @Suite struct HStackAutomaticSpacingPlayTimeSideTests: HStackAutomaticSpacingSuite {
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

    private static func shownSquare(_ colour: Int, isShown: Bool) -> some RemoteView {
      RemoteIf(RemoteBool(RemoteVariable("isShown\(colour)", default: isShown))) {
        SpacingPalette.remoteSquare(colour)
      }
    }
  }
#endif
