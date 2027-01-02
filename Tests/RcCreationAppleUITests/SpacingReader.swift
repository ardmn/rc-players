import RcCreation
import RcCreationAppleUI
import RcCreationFoundation

/// A view laid out with lengths of the theme, and the same view with its author's lengths.
enum SpacingReader: Hashable, Sendable {
  case row, rowOfThree, spacerInRow, spacerInColumn, spacerOutsideStack
  case padding, leadingPadding, nilPadding, icon
  case linearGauge, label, headlineLabel, symbolButton
  /// A client's component that reads one length of the theme.
  case client(SpacingField)
  /// Views that read none.
  case spaceBetweenRow, rowWithSpacing, column, spacerWithMinLength, spacerWithLength
  case paddingWithLength, iconWithSize, iconWithSizeModifier

  static let readingViews: [SpacingReader] =
    [
      .row, .rowOfThree, .spacerInRow, .spacerInColumn, .spacerOutsideStack, .padding,
      .leadingPadding, .nilPadding, .icon, .linearGauge, .label, .headlineLabel, .symbolButton,
    ] + SpacingField.allCases.map(SpacingReader.client)

  static let viewsThatReadNothing: [SpacingReader] = [
    .spaceBetweenRow, .rowWithSpacing, .column, .spacerWithMinLength, .spacerWithLength,
    .paddingWithLength, .iconWithSize, .iconWithSizeModifier,
  ]

  static let all = readingViews + viewsThatReadNothing

  /// Those with an author's parameter for the same bytes; the others are read by their boxes.
  static let comparedByBytes = all.filter { !$0.isComparedByBoxes }
  static let comparedByBoxes = all.filter(\.isComparedByBoxes)

  /// The side of a square of plain colour, in points.
  static let squareSide: RemoteFloat = 10
  /// A length an author writes, which no theme here has.
  static let authorsLength = 11.0
  /// `RemoteFont.body` and `.headline`: 17 points at the default text size (Apple HIG, Typography).
  private static let bodyPointSize = 17.0

  var isComparedByBoxes: Bool {
    switch self {
    case .row, .rowOfThree, .linearGauge, .label, .headlineLabel, .symbolButton: true
    default: false
    }
  }

  var fields: [SpacingField] {
    switch self {
    case .row, .rowOfThree, .spacerInRow, .spacerInColumn, .spacerOutsideStack, .linearGauge:
      [.stackSpacing]
    case .padding, .leadingPadding, .nilPadding: [.defaultPadding]
    case .icon: [.iconSize]
    case .label, .headlineLabel, .symbolButton: [.labelIconSpacing, .labelIconScale]
    case .client(let field): [field]
    default: []
    }
  }

  /// Whether an author can write this view's length. A label and a gauge take none.
  var hasAuthorsParameter: Bool {
    switch self {
    case .linearGauge, .label, .headlineLabel, .symbolButton, .client: false
    default: !fields.isEmpty
    }
  }

  static func square() -> some RemoteView {
    RemoteColor.blue.frame(width: squareSide, height: squareSide)
  }

  var view: AnyRemoteView {
    let length = Self.authorsLength
    return switch self {
    case .row: AnyRemoteView(RemoteHStack { Self.twoSquares })
    case .rowOfThree: AnyRemoteView(RemoteHStack { Self.threeSquares })
    case .spacerInRow: AnyRemoteView(Self.rowAround(RemoteSpacer()))
    case .spacerInColumn: AnyRemoteView(Self.columnAround(RemoteSpacer()))
    case .spacerOutsideStack: AnyRemoteView(RemoteZStack { RemoteSpacer() })
    case .padding: AnyRemoteView(Self.square().padding())
    case .leadingPadding: AnyRemoteView(Self.square().padding(.leading))
    case .nilPadding: AnyRemoteView(Self.square().padding(.vertical, nil))
    case .icon: AnyRemoteView(RemoteIcon(.heartFill))
    case .linearGauge:
      AnyRemoteView(
        RemoteGauge(value: 0.5, minimumValueLabel: "0", maximumValueLabel: "1")
          .gaugeStyle(.linearCapacity))
    case .label: AnyRemoteView(RemoteLabel("Favourites", symbol: .starFill))
    case .headlineLabel:
      AnyRemoteView(RemoteLabel("Favourites", symbol: .starFill).font(.headline))
    case .symbolButton:
      AnyRemoteView(
        RemoteButton("Favourites", symbol: .starFill, action: .host("open")).buttonStyle(.plain))
    case .client(let field):
      AnyRemoteView(
        RemoteEnvironmentReader { environment in
          RemoteColor.black.frame(
            width: environment[field.place], height: Self.squareSide)
        })
    case .spaceBetweenRow:
      AnyRemoteView(RemoteHStack(distribution: .spaceBetween) { Self.twoSquares })
    case .rowWithSpacing: AnyRemoteView(RemoteHStack(spacing: length) { Self.twoSquares })
    case .column: AnyRemoteView(RemoteVStack { Self.twoSquares })
    case .spacerWithMinLength: AnyRemoteView(Self.rowAround(RemoteSpacer(minLength: length)))
    case .spacerWithLength:
      AnyRemoteView(Self.rowAround(RemoteSpacer(length: RemoteFloat(length))))
    case .paddingWithLength: AnyRemoteView(Self.square().padding(RemoteFloat(length)))
    case .iconWithSize: AnyRemoteView(RemoteIcon(.heartFill, size: length))
    case .iconWithSizeModifier: AnyRemoteView(RemoteIcon(.heartFill).iconSize(length))
    }
  }

  /// The same tree with `spacing` written by its author; the view itself where it takes no length
  /// of the theme or is compared by boxes.
  func authored(_ spacing: ExpectedSpacing) -> AnyRemoteView {
    let gap = spacing[.stackSpacing]
    let inset = RemoteFloat(spacing[.defaultPadding])
    return switch self {
    case .row: AnyRemoteView(RemoteHStack(spacing: gap) { Self.twoSquares })
    case .rowOfThree: AnyRemoteView(RemoteHStack(spacing: gap) { Self.threeSquares })
    case .spacerInRow: AnyRemoteView(Self.rowAround(RemoteSpacer(minLength: gap)))
    case .spacerInColumn: AnyRemoteView(Self.columnAround(RemoteSpacer(minLength: gap)))
    case .spacerOutsideStack: AnyRemoteView(RemoteZStack { RemoteSpacer(minLength: gap) })
    case .padding: AnyRemoteView(Self.square().padding(inset))
    case .leadingPadding: AnyRemoteView(Self.square().padding(.leading, inset))
    case .nilPadding: AnyRemoteView(Self.square().padding(.vertical, inset))
    case .icon: AnyRemoteView(RemoteIcon(.heartFill, size: spacing[.iconSize]))
    case .client(let field):
      AnyRemoteView(
        RemoteColor.black.frame(width: RemoteFloat(spacing[field]), height: Self.squareSide))
    case .linearGauge, .label, .headlineLabel, .symbolButton, .spaceBetweenRow, .rowWithSpacing,
      .column, .spacerWithMinLength, .spacerWithLength, .paddingWithLength, .iconWithSize,
      .iconWithSizeModifier:
      view
    }
  }

  /// The boxes of a view that is compared by them.
  func expectedBoxes(_ spacing: ExpectedSpacing) -> SpacingBoxes {
    let gap = spacing[.stackSpacing]
    return switch self {
    case .row, .linearGauge: SpacingBoxes(distances: [gap])
    case .rowOfThree: SpacingBoxes(distances: [gap, gap])
    case .label, .headlineLabel, .symbolButton:
      SpacingBoxes(
        distances: [spacing[.labelIconSpacing]],
        symbolSide: Self.bodyPointSize * spacing[.labelIconScale])
    default: SpacingBoxes(distances: [])
    }
  }

  @RemoteViewBuilder private static var twoSquares: some RemoteView {
    square()
    square()
  }

  @RemoteViewBuilder private static var threeSquares: some RemoteView {
    twoSquares
    square()
  }

  /// No gap of the row's own, so that only the spacer reads the theme.
  private static func rowAround(_ spacer: RemoteSpacer) -> some RemoteView {
    RemoteHStack(spacing: 0) {
      square()
      spacer
      square()
    }
  }

  private static func columnAround(_ spacer: RemoteSpacer) -> some RemoteView {
    RemoteVStack {
      square()
      spacer
      square()
    }
  }
}

extension RemoteEdgeSet {
  /// Every set of the four edges, the empty one too.
  static let everySet: [RemoteEdgeSet] = (0...all.rawValue).map(RemoteEdgeSet.init(rawValue:))
}
