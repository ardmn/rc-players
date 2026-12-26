#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import RcCreation
  import SwiftUI
  import Testing

  /// Members under paddings and frames.
  @MainActor @Suite struct HStackAutomaticSpacingModifierTests: HStackAutomaticSpacingSuite {
    @available(macOS 13.0, *)
    @Test(arguments: FramedMember.allCases)
    func aPaddedOrFramedMemberIsSpacedAsInSwiftUI(member: FramedMember) throws {
      let mismatches = try Self.mismatchesWithSwiftUIGaps(swiftUI: member.swiftUI) {
        member.remote
      }

      #expect(mismatches == [])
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
    case alignedFixedHeightRow, alignedFilledRow, alignedFixedWidthRow, alignedFixedWidthEmptyRow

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
      case .alignedFixedHeightRow:
        row.frame(height: height, alignment: .leading).background(background)
      case .alignedFilledRow:
        row.frame(maxWidth: .infinity, alignment: .leading).background(background)
      case .alignedFixedWidthRow:
        row.frame(width: width, alignment: .leading).background(background)
      case .alignedFixedWidthEmptyRow: HStack {}.frame(width: width, alignment: .leading)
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
      case .alignedFixedHeightRow:
        row.frame(height: height, alignment: .leading).background(background).flexWeight(1)
      case .alignedFilledRow:
        row.frame(maxWidth: .infinity, alignment: .leading).background(background).flexWeight(1)
      case .alignedFixedWidthRow:
        row.frame(width: width, alignment: .leading).background(background)
      case .alignedFixedWidthEmptyRow:
        RemoteHStack {}.frame(width: width, alignment: .leading)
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
#endif
