import RcCreation
import RcCreationAppleUI
import Testing

/// A style that changes the theme for its control leaves the theme of the views around it.
@Suite struct ControlStyleThemeTests {
  private static let styleGap = 3.0

  /// Draws a control's label with a padding a host may change, and a square beside it.
  private struct ThemedStyle: RemoteStyle {
    static let paddingName = "stylesPadding"
    static let startPadding = 5.0

    static func body(label: some RemoteView) -> some RemoteView {
      RemoteHStack {
        label.padding()
        SpacingReader.square()
      }
      .themed(.stackSpacing, RemoteFloat(styleGap))
      .themed(
        .defaultPadding, RemoteFloat(RemoteVariable(paddingName, default: startPadding)))
    }

    func makeBody(configuration: DialConfiguration) -> some RemoteView {
      Self.body(label: configuration.label)
    }
  }

  private struct ThemedButtonStyle: RemoteButtonStyle {
    func makeBody(configuration: Configuration) -> some RemoteView {
      ThemedStyle.body(label: configuration.label)
    }
  }

  /// The style's row ends at its square; the outer row's gap follows, then the outer square.
  private static func emptyLengths(padding: Double, outerGap: Double) -> [Double] {
    [padding, padding + styleGap, outerGap, 0]
  }

  @Test func aStylesLengthsAndTheOuterRowsGapFollowTheirOwnVariables() throws {
    let session = try LiveLengthSession {
      RemoteHStack {
        Dial { SpacingReader.square() }.controlStyle(ThemedStyle())
        SpacingReader.square()
      }
      .themed(.stackSpacing, LiveLengthSession.variable())
    }
    let startGap = LiveLengthSession.startLength
    // Other than the starting values and each other, so that a swap of the two shows.
    let writtenPadding = ThemedStyle.startPadding + 1
    let writtenGap = startGap + writtenPadding

    let atStart = try session.lengths().empty
    #expect(session.write(writtenPadding, for: ThemedStyle.paddingName))
    let afterThePadding = try session.lengths().empty
    #expect(session.write(writtenGap))
    let afterBoth = try session.lengths().empty

    #expect(
      atStart == Self.emptyLengths(padding: ThemedStyle.startPadding, outerGap: startGap))
    #expect(afterThePadding == Self.emptyLengths(padding: writtenPadding, outerGap: startGap))
    #expect(afterBoth == Self.emptyLengths(padding: writtenPadding, outerGap: writtenGap))
  }

  private static let spacersLeastLength = 7.0

  @Test func aSpacerInTheLabelOfAControlKeepsItsLeastLengthInsideTheStylesPadding() throws {
    try expectTheLeastLengthInsideThePadding {
      Dial { RemoteSpacer(minLength: Self.spacersLeastLength) }.controlStyle(ThemedStyle())
    }
  }

  @Test func aSpacerInTheLabelOfAButtonKeepsItsLeastLengthInsideTheStylesPadding() throws {
    try expectTheLeastLengthInsideThePadding {
      RemoteButton(action: ControlKind.action) {
        RemoteSpacer(minLength: Self.spacersLeastLength)
      }
      .buttonStyle(ThemedButtonStyle())
    }
  }

  /// A spacer as the label is at least its own length and the paddings on both of its sides. SwiftUI
  /// has no gap beside a spacer (`HStackAutomaticSpacingSpacerTests`).
  private func expectTheLeastLengthInsideThePadding(
    sourceLocation: SourceLocation = #_sourceLocation,
    @RemoteViewBuilder of control: () -> some RemoteView
  ) throws {
    let session = try LiveLengthSession(content: control)
    let writtenPadding = 7.0

    let atStart = try session.lengths().empty
    #expect(
      session.write(writtenPadding, for: ThemedStyle.paddingName), sourceLocation: sourceLocation)
    let afterThePadding = try session.lengths().empty

    let (sides, atTheEnd) = (2.0, 0.0)
    #expect(
      atStart == [Self.spacersLeastLength + sides * ThemedStyle.startPadding, atTheEnd],
      sourceLocation: sourceLocation)
    #expect(
      afterThePadding == [Self.spacersLeastLength + sides * writtenPadding, atTheEnd],
      sourceLocation: sourceLocation)
  }
}
