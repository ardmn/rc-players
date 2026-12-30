import RcCreation
import RcCreationAppleUI
import RcCreationFoundation

/// A length of the theme that a host may change while the document plays.
enum LiveLength: Sendable {
  case stackSpacing, defaultPadding, labelIconSpacing, dividerThickness

  func set(_ length: RemoteFloat, in theme: inout RemoteBaseTheme) {
    switch self {
    case .stackSpacing: theme.stackSpacing = length
    case .defaultPadding: theme.defaultPadding = length
    case .labelIconSpacing: theme.labelIconSpacing = length
    case .dividerThickness: theme.dividerThickness = length
    }
  }
}

extension RemoteView {
  func themed(_ field: LiveLength, _ length: RemoteFloat) -> AnyRemoteView {
    switch field {
    case .stackSpacing: AnyRemoteView(environment(\.baseTheme.stackSpacing, length))
    case .defaultPadding: AnyRemoteView(environment(\.baseTheme.defaultPadding, length))
    case .labelIconSpacing: AnyRemoteView(environment(\.baseTheme.labelIconSpacing, length))
    case .dividerThickness: AnyRemoteView(environment(\.baseTheme.dividerThickness, length))
    }
  }
}

/// A view that is laid out with one length of the theme.
enum LiveLengthReader: CaseIterable, Sendable {
  case row, rowOfThree, rowInRow, plainButtonInRow, rowWithFlexibleSpacer
  case spacerInRow, spacerInColumn, paddedSpacerInRow, paddedSpacerInColumn, linearGauge
  case horizontalPadding, verticalPadding, leadingPadding, topPadding, nilPadding
  case spacersPaddingInRow, spacersPaddingInColumn
  case label, headlineLabel, symbolButton
  case horizontalDivider, verticalDivider

  static let labels: [LiveLengthReader] = [.label, .headlineLabel, .symbolButton]

  /// The constant padding around a spacer.
  private static let spacersPadding = 5.0
  private static let spacersLeastLength = 7.0
  private static let squareSide = 10.0
  /// `RemoteFont.body` and `.headline` (Apple HIG, Typography) times the system's 1.2.
  private static let symbolSide = 17 * 1.2
  /// The session does not measure text.
  private static let textLength = 0.0

  var field: LiveLength {
    switch self {
    case .row, .rowOfThree, .rowInRow, .plainButtonInRow, .rowWithFlexibleSpacer, .spacerInRow,
      .spacerInColumn, .paddedSpacerInRow, .paddedSpacerInColumn, .linearGauge:
      .stackSpacing
    case .horizontalPadding, .verticalPadding, .leadingPadding, .topPadding, .nilPadding,
      .spacersPaddingInRow, .spacersPaddingInColumn:
      .defaultPadding
    case .label, .headlineLabel, .symbolButton: .labelIconSpacing
    case .horizontalDivider, .verticalDivider: .dividerThickness
    }
  }

  /// The direction the length lies in.
  var axis: PlayedLengths.Axis {
    switch self {
    case .spacerInColumn, .paddedSpacerInColumn, .verticalPadding, .topPadding,
      .spacersPaddingInColumn, .horizontalDivider:
      .vertical
    default: .horizontal
    }
  }

  var view: AnyRemoteView {
    let square = SpacingReader.square()
    return switch self {
    case .row: SpacingReader.row.view
    case .rowOfThree: SpacingReader.rowOfThree.view
    case .rowInRow:
      AnyRemoteView(
        RemoteHStack {
          square
          RemoteHStack {
            square
            square
          }
        })
    case .plainButtonInRow:
      AnyRemoteView(
        RemoteHStack {
          square
          RemoteButton(action: .host("open")) { square }.buttonStyle(.plain)
        })
    case .rowWithFlexibleSpacer:
      AnyRemoteView(
        RemoteHStack {
          square
          RemoteSpacer()
          square
        })
    case .spacerInRow: SpacingReader.spacerInRow.view
    case .spacerInColumn: SpacingReader.spacerInColumn.view
    case .paddedSpacerInRow:
      AnyRemoteView(
        RemoteHStack(spacing: 0) {
          square
          RemoteSpacer().padding(.leading, RemoteFloat(Self.spacersPadding))
          square
        })
    case .paddedSpacerInColumn:
      AnyRemoteView(
        RemoteVStack {
          square
          RemoteSpacer().padding(.top, RemoteFloat(Self.spacersPadding))
          square
        })
    case .linearGauge: SpacingReader.linearGauge.view
    case .horizontalPadding, .verticalPadding: AnyRemoteView(square.padding())
    case .leadingPadding: AnyRemoteView(square.padding(.leading))
    case .topPadding: AnyRemoteView(square.padding(.top))
    case .nilPadding: AnyRemoteView(square.padding(.horizontal, nil))
    case .spacersPaddingInRow:
      AnyRemoteView(
        RemoteHStack(spacing: 0) {
          square
          RemoteSpacer(minLength: Self.spacersLeastLength).padding()
            .padding(.leading, RemoteFloat(Self.spacersPadding))
          square
        })
    case .spacersPaddingInColumn:
      AnyRemoteView(
        RemoteVStack {
          square
          RemoteSpacer(minLength: Self.spacersLeastLength).padding()
            .padding(.top, RemoteFloat(Self.spacersPadding))
          square
        })
    case .label: SpacingReader.label.view
    case .headlineLabel: SpacingReader.headlineLabel.view
    case .symbolButton: SpacingReader.symbolButton.view
    case .horizontalDivider: AnyRemoteView(RemoteVStack { RemoteDivider() })
    case .verticalDivider: AnyRemoteView(RemoteHStack { RemoteDivider(.vertical) })
    }
  }

  /// What a user sees where the theme's length is `length`, in points.
  func expected(_ length: Double) -> PlayedLengths {
    let side = Self.squareSide
    return switch self {
    case .row, .plainButtonInRow, .rowWithFlexibleSpacer, .spacerInRow, .spacerInColumn:
      PlayedLengths(empty: [0, length, 0], painted: [side, side])
    case .rowOfThree, .rowInRow:
      PlayedLengths(empty: [0, length, length, 0], painted: [side, side, side])
    case .paddedSpacerInRow, .paddedSpacerInColumn:
      PlayedLengths(empty: [0, length + Self.spacersPadding, 0], painted: [side, side])
    case .spacersPaddingInRow, .spacersPaddingInColumn:
      PlayedLengths(
        empty: [0, Self.spacersPadding + length + Self.spacersLeastLength + length, 0],
        painted: [side, side])
    case .linearGauge:
      PlayedLengths(empty: [0, length, 0], painted: [Self.textLength, Self.textLength])
    case .horizontalPadding, .verticalPadding, .nilPadding:
      PlayedLengths(empty: [length, length], painted: [side])
    case .leadingPadding, .topPadding: PlayedLengths(empty: [length, 0], painted: [side])
    case .label, .headlineLabel, .symbolButton:
      PlayedLengths(empty: [0, length, 0], painted: [Self.symbolSide, Self.textLength])
    case .horizontalDivider, .verticalDivider: PlayedLengths(empty: [0, 0], painted: [length])
    }
  }
}
