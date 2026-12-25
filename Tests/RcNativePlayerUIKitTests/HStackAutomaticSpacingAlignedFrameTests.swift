#if canImport(AppKit) && !targetEnvironment(macCatalyst)
  import RcCreation
  import SwiftUI
  import Testing

  /// A button inside an aligned frame, which is a box of its own: each modifier still counts once
  /// for the button's gaps, wherever the frame stands among them.
  @MainActor @Suite struct HStackAutomaticSpacingAlignedFrameTests: HStackAutomaticSpacingSuite {
    nonisolated private static let width = 60.0
    nonisolated private static let height = 40.0
    nonisolated private static let inset = 4.0

    enum Label: CaseIterable {
      case square, squareInAnAlignedFrame, spacer, rowOfASpacer, rowOfASpacerWithAWidth
    }

    enum Modifiers: CaseIterable {
      case alignedHeight, widthInside, widthOutside, paddingInside, paddingOutside, twoAlignedFrames

      var setTheWidth: Bool {
        switch self {
        case .widthInside, .widthOutside, .twoAlignedFrames: true
        case .alignedHeight, .paddingInside, .paddingOutside: false
        }
      }
    }

    /// Every label in every frame, but a bare spacer only where the frame sets its width: anywhere
    /// else it leaves no room for the square after the button.
    nonisolated static let scenes = Label.allCases.flatMap { label in
      Modifiers.allCases.compactMap { modifiers -> (Label, Modifiers)? in
        let isBareSpacer = label == .spacer || label == .rowOfASpacer
        return isBareSpacer && !modifiers.setTheWidth ? nil : (label, modifiers)
      }
    }

    @available(macOS 13.0, *)
    @Test(arguments: scenes)
    func aButtonInAnAlignedFrameIsSpacedAsInSwiftUI(label: Label, modifiers: Modifiers) throws {
      let (width, height) = (RemoteFloat(Self.width), RemoteFloat(Self.height))
      let square = SpacingPalette.square(3)
      let remoteSquare = SpacingPalette.remoteSquare(3)

      // SwiftUI spaces a spacer chosen by a view builder's `switch` differently.
      let mismatches =
        switch label {
        case .square:
          try Self.mismatches(modifiers, button { square }, remoteButton { remoteSquare })
        case .squareInAnAlignedFrame:
          try Self.mismatches(
            modifiers, button { square.frame(height: Self.height, alignment: .top) },
            remoteButton { remoteSquare.frame(height: height, alignment: .top) })
        case .spacer:
          try Self.mismatches(modifiers, button { Spacer() }, remoteButton { RemoteSpacer() })
        case .rowOfASpacer:
          try Self.mismatches(
            modifiers, button { HStack { Spacer() } },
            remoteButton { RemoteHStack { RemoteSpacer() } })
        case .rowOfASpacerWithAWidth:
          try Self.mismatches(
            modifiers, button { HStack { Spacer() }.frame(width: Self.width) },
            remoteButton { RemoteHStack { RemoteSpacer() }.frame(width: width) })
        }

      #expect(mismatches == [])
    }

    /// The square above keeps the column a view, whether the button is there or not.
    @available(macOS 13.0, *)
    @Test func aColumnEndingInAFramedButtonShownWhilePlayingKeepsItsGaps() throws {
      let member = VStack {
        SpacingPalette.square(2)
        button { SpacingPalette.square(3) }.frame(height: Self.height, alignment: .center)
      }
      let isShown = RemoteBool(RemoteVariable("isShown", default: true))

      let mismatches = try Self.mismatchesWithSwiftUIGaps(swiftUI: member) {
        RemoteVStack {
          SpacingPalette.remoteSquare(2)
          remoteButton { SpacingPalette.remoteSquare(3) }.visible(if: isShown)
            .frame(height: RemoteFloat(Self.height), alignment: .center)
        }
      }

      #expect(mismatches == [])
    }

    private func button(@ViewBuilder label: () -> some View) -> some View {
      Button(action: {}, label: label).buttonStyle(.plain)
    }

    private func remoteButton(@RemoteViewBuilder label: () -> some RemoteView) -> some RemoteView {
      RemoteButton(action: .host(id: 1), label: label)
    }

    /// Where the row with `remote` differs from SwiftUI's with `button`, both inside `modifiers`.
    @available(macOS 13.0, *)
    private static func mismatches(
      _ modifiers: Modifiers, _ button: some View, _ remote: some RemoteView
    ) throws -> [String] {
      let (remoteWidth, remoteHeight) = (RemoteFloat(width), RemoteFloat(height))
      let remoteInset = RemoteFloat(inset)
      return switch modifiers {
      case .alignedHeight:
        try mismatchesWithSwiftUIGaps(swiftUI: button.frame(height: height, alignment: .center)) {
          remote.frame(height: remoteHeight, alignment: .center)
        }
      case .widthInside:
        try mismatchesWithSwiftUIGaps(
          swiftUI: button.frame(width: width).frame(height: height, alignment: .center)
        ) { remote.frame(width: remoteWidth).frame(height: remoteHeight, alignment: .center) }
      case .widthOutside:
        try mismatchesWithSwiftUIGaps(
          swiftUI: button.frame(height: height, alignment: .center).frame(width: width)
        ) { remote.frame(height: remoteHeight, alignment: .center).frame(width: remoteWidth) }
      case .paddingInside:
        try mismatchesWithSwiftUIGaps(
          swiftUI: button.padding(inset).frame(height: height, alignment: .center)
        ) { remote.padding(remoteInset).frame(height: remoteHeight, alignment: .center) }
      case .paddingOutside:
        try mismatchesWithSwiftUIGaps(
          swiftUI: button.frame(height: height, alignment: .center).padding(inset)
        ) { remote.frame(height: remoteHeight, alignment: .center).padding(remoteInset) }
      case .twoAlignedFrames:
        try mismatchesWithSwiftUIGaps(
          swiftUI: button.frame(width: width, alignment: .leading)
            .frame(height: height, alignment: .center)
        ) {
          remote.frame(width: remoteWidth, alignment: .leading)
            .frame(height: remoteHeight, alignment: .center)
        }
      }
    }
  }
#endif
