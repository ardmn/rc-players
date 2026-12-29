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
    RemoteColor.hex(0x3366CC).frame(width: squareSide, height: squareSide)
  }

  @RemoteViewBuilder var view: some RemoteView {
    switch self {
    case .row: RemoteHStack { Self.twoSquares }
    case .rowOfThree:
      RemoteHStack {
        Self.twoSquares
        Self.square()
      }
    case .spacerInRow: Self.rowAround(RemoteSpacer())
    case .spacerInColumn: Self.columnAround(RemoteSpacer())
    case .spacerOutsideStack: RemoteZStack { RemoteSpacer() }
    case .padding: Self.square().padding()
    case .leadingPadding: Self.square().padding(.leading)
    case .nilPadding: Self.square().padding(.vertical, nil)
    case .icon: RemoteIcon(.heartFill)
    default: viewWithoutAuthorsParameter
    }
  }

  @RemoteViewBuilder private var viewWithoutAuthorsParameter: some RemoteView {
    let authorsLength = Self.authorsLength
    switch self {
    case .linearGauge:
      RemoteGauge(value: 0.5, minimumValueLabel: "0", maximumValueLabel: "1")
        .gaugeStyle(.linearCapacity)
    case .label: RemoteLabel("Favourites", symbol: .starFill)
    case .headlineLabel: RemoteLabel("Favourites", symbol: .starFill).font(.headline)
    case .symbolButton:
      RemoteButton("Favourites", symbol: .starFill, action: .host("open")).buttonStyle(.plain)
    case .client(let field):
      RemoteEnvironmentReader { environment in
        RemoteColor.black.frame(
          width: RemoteFloat(environment[keyPath: field.path]), height: Self.squareSide)
      }
    case .spaceBetweenRow: RemoteHStack(distribution: .spaceBetween) { Self.twoSquares }
    case .column: RemoteVStack { Self.twoSquares }
    case .rowWithSpacing: RemoteHStack(spacing: authorsLength) { Self.twoSquares }
    case .spacerWithMinLength: Self.rowAround(RemoteSpacer(minLength: authorsLength))
    case .spacerWithLength: Self.rowAround(RemoteSpacer(length: RemoteFloat(authorsLength)))
    case .paddingWithLength: Self.square().padding(RemoteFloat(authorsLength))
    case .iconWithSize: RemoteIcon(.heartFill, size: authorsLength)
    case .iconWithSizeModifier: RemoteIcon(.heartFill).iconSize(authorsLength)
    default: EmptyRemoteView()
    }
  }

  /// The same tree with `spacing` written by its author.
  @RemoteViewBuilder func authored(_ spacing: ExpectedSpacing) -> some RemoteView {
    let gap = spacing[.stackSpacing]
    let inset = RemoteFloat(spacing[.defaultPadding])
    switch self {
    case .row: RemoteHStack(spacing: gap) { Self.twoSquares }
    case .rowOfThree:
      RemoteHStack(spacing: gap) {
        Self.twoSquares
        Self.square()
      }
    case .spacerInRow: Self.rowAround(RemoteSpacer(minLength: gap))
    case .spacerInColumn: Self.columnAround(RemoteSpacer(minLength: gap))
    case .spacerOutsideStack: RemoteZStack { RemoteSpacer(minLength: gap) }
    case .padding: Self.square().padding(inset)
    case .leadingPadding: Self.square().padding(.leading, inset)
    case .nilPadding: Self.square().padding(.vertical, inset)
    case .icon: RemoteIcon(.heartFill, size: spacing[.iconSize])
    case .client(let field):
      RemoteColor.black.frame(width: RemoteFloat(spacing[field]), height: Self.squareSide)
    default: view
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
