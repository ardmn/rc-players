#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import RcCreation
  import SwiftUI
  import Testing

  /// Spacers: in the row, and as all a stack in the row holds.
  @MainActor @Suite struct HStackAutomaticSpacingSpacerTests: HStackAutomaticSpacingSuite {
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
