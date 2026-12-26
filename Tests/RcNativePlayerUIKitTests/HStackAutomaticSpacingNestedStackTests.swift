#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import RcCreation
  import SwiftUI
  import Testing

  /// Stacks inside an automatic row. A container SwiftUI widens to the row's leftover has a flex
  /// weight, without which it pushes its next sibling off.
  @MainActor @Suite struct HStackAutomaticSpacingNestedStackTests: HStackAutomaticSpacingSuite {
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
  }
#endif
