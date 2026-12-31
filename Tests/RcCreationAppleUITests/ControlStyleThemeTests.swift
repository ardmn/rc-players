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

    func makeBody(configuration: DialConfiguration) -> some RemoteView {
      RemoteHStack {
        configuration.label.padding()
        SpacingReader.square()
      }
      .themed(.stackSpacing, RemoteFloat(styleGap))
      .themed(
        .defaultPadding,
        RemoteFloat(RemoteVariable(Self.paddingName, default: Self.startPadding)))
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
    let (writtenPadding, writtenGap) = (7.0, 20.0)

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

  /// A spacer as the label is at least its own length and the paddings on both of its sides. SwiftUI
  /// has no gap beside a spacer (`HStackAutomaticSpacingSpacerTests`).
  @Test func aSpacerInTheLabelKeepsItsLeastLengthInsideTheStylesPadding() throws {
    let spacersLeastLength = 7.0
    let session = try LiveLengthSession {
      Dial { RemoteSpacer(minLength: spacersLeastLength) }.controlStyle(ThemedStyle())
    }
    let writtenPadding = 7.0

    let atStart = try session.lengths().empty
    #expect(session.write(writtenPadding, for: ThemedStyle.paddingName))
    let afterThePadding = try session.lengths().empty

    let (sides, atTheEnd) = (2.0, 0.0)
    #expect(atStart == [spacersLeastLength + sides * ThemedStyle.startPadding, atTheEnd])
    #expect(afterThePadding == [spacersLeastLength + sides * writtenPadding, atTheEnd])
  }
}
