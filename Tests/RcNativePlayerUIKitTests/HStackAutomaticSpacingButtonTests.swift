#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import RcCreation
  import SwiftUI
  import Testing

  /// Buttons: each is spaced by what its label and its own modifiers make of it.
  @MainActor @Suite struct HStackAutomaticSpacingButtonTests: HStackAutomaticSpacingSuite {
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
  }
#endif
