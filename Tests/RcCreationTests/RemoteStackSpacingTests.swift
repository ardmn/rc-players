import Foundation
@_spi(RemoteComposeController) import RcNativePlayerCore
import RcWireOperations
import Testing

@testable import RcCreation

/// A stack without a spacing spaces its children as SwiftUI does, and a spacer keeps SwiftUI's
/// minimum length. Every length is SwiftUI's, as `SwiftUIMetricsProbeTests` measures it.
@Suite struct RemoteStackSpacingTests {
  /// SwiftUI's automatic spacing between two adjacent views that are not text one above another.
  private static let swiftUIStandardSpacing: Float = 8
  /// SwiftUI's automatic gaps beside a body text line in a column on iOS 27.2 at the default text
  /// size, as `LayoutSubview.spacing.distance(to:along:)` reports them.
  private static let swiftUISquareToBodyText: Float = 7.1006
  private static let swiftUIBodyTextToSquare: Float = 11.3091
  private static let swiftUIBodyTextToBodyText: Float = 2
  /// The same gaps on a 2x display, from a `VStack`'s frames at `ImageRenderer.scale` 2 on iOS
  /// 27.2: SwiftUI rounds the room beside a text line and a style's leading up to whole pixels.
  private static let swiftUISquareToBodyTextAt2x: Float = 6.6006
  private static let swiftUIBodyTextToSquareAt2x: Float = 10.8091
  private static let swiftUIFootnoteToFootnoteAt2x: Float = 2.5
  /// The display scale those gaps were measured at.
  private static let measuredDisplayScale = 2.0
  /// The precision the measured gaps are recorded to, in points.
  private static let measurementPrecision: Float = 0.0001
  /// SwiftUI's `Spacer()` minimum length when `minLength` is `nil`.
  private static let swiftUISpacerMinLength: Float = 8
  /// An explicit spacing or minimum length unlike any SwiftUI default.
  private static let explicitLength: Float = 6

  private static let side: RemoteFloat = 10
  /// Any radius: a rounded background with even corners is drawn in one box.
  private static let cornerRadius = 4.0
  /// Any inset that is not zero: SwiftUI's edge rule depends only on whether it is.
  private static let paddingInset: RemoteFloat = 10

  /// A run of conditional members as long as a long feed, past where gaps that each name every
  /// earlier member outgrow the native player's expression budget.
  private static let longRunLength = 400
  /// Enough conditional edges to exceed one float expression when combined in a nested row.
  private static let nestedRunLength = 24
  /// The floats a conditional member may add: its trailing edge's three distances and its gap.
  private static let floatsPerConditionalMember = 4

  /// The long run's first text size, in points: any size near the body text's.
  private static let longRunTextSize = 14.0
  /// How much each text in the long run grows over the one before, in points: small enough that
  /// every size stays near the body text's, and no two texts share an edge.
  private static let longRunTextSizeStep = 0.01

  private static func textSize(_ index: Int) -> Double {
    longRunTextSize + Double(index) * longRunTextSizeStep
  }

  private var square: some RemoteView { RemoteColor.red.frame(width: Self.side, height: Self.side) }

  @Test func twoViewsTakeTheStandardSpacing() throws {
    let stack = RemoteVStack {
      square
      square
    }

    #expect(try stackSpacing(stack) == Self.swiftUIStandardSpacing)
    #expect(try spaceBefore(stack, along: .vertical) == [0, Self.swiftUIStandardSpacing])
  }

  @Test func aSpacerHasNoAutomaticGapOnEitherSide() throws {
    let stack = RemoteHStack {
      square
      RemoteSpacer()
      square
      square
    }

    #expect(try spaceBefore(stack, along: .horizontal) == [0, 0, 0, Self.swiftUIStandardSpacing])
  }

  @Test func aSpacerInACustomViewOrLoopIsStillASpacer() throws {
    struct Gap: RemoteView {
      var body: some RemoteView { RemoteSpacer() }
    }
    let stack = RemoteVStack {
      square
      Gap()
      RemoteForEach(0..<2) { _ in square }
    }

    #expect(try spaceBefore(stack, along: .vertical) == [0, 0, 0, Self.swiftUIStandardSpacing])
  }

  @Test func textLinesInAColumnSitAtSwiftUIsTextGaps() throws {
    let stack = RemoteVStack {
      square
      RemoteText("Title")
      RemoteText("Subtitle")
      square
    }

    let expected = [
      0, Self.swiftUISquareToBodyText, Self.swiftUIBodyTextToBodyText, Self.swiftUIBodyTextToSquare,
    ]
    #expect(isMeasured(try spaceBefore(stack, along: .vertical), expected))
  }

  @Test func textGapsRoundUpToTheDisplaysPixels() throws {
    let stack = RemoteVStack {
      square
      RemoteText("Title")
      RemoteText("Subtitle")
      square
    }
    let footnotes = RemoteVStack {
      RemoteText("Name")
      RemoteText("Value")
    }
    .font(.footnote)

    let scale = Self.measuredDisplayScale
    let expected = [
      0, Self.swiftUISquareToBodyTextAt2x, Self.swiftUIBodyTextToBodyText,
      Self.swiftUIBodyTextToSquareAt2x,
    ]
    let points = try spaceBefore(stack, along: .vertical, displayScale: scale).map {
      $0 / Float(scale)
    }
    #expect(isMeasured(points, expected))
    #expect(
      isMeasured(
        [try stackSpacing(footnotes, displayScale: scale) / Float(scale)],
        [Self.swiftUIFootnoteToFootnoteAt2x]))
  }

  @Test func textSideBySideTakesTheStandardSpacing() throws {
    let stack = RemoteHStack {
      RemoteText("Name")
      RemoteText("Value")
    }

    #expect(try stackSpacing(stack) == Self.swiftUIStandardSpacing)
  }

  @Test func aRowOfTextSpacesAsTextFromTheLineBelow() throws {
    let stack = RemoteVStack {
      RemoteHStack {
        RemoteText("Name")
        RemoteText("Value")
      }
      RemoteText("Caption")
    }

    #expect(isMeasured([try stackSpacing(stack)], [Self.swiftUIBodyTextToBodyText]))
  }

  @Test func aRowsSpacersAddNothingToItsSpacingAcrossIt() throws {
    let stack = RemoteVStack {
      RemoteHStack {
        RemoteText("Name")
        RemoteSpacer()
      }
      RemoteText("Caption")
    }

    #expect(isMeasured([try stackSpacing(stack)], [Self.swiftUIBodyTextToBodyText]))
  }

  @Test func aZStackSpacesAsTheViewsItOverlaps() throws {
    let stack = RemoteVStack {
      RemoteZStack { RemoteText("Name") }
      RemoteText("Caption")
    }

    #expect(isMeasured([try stackSpacing(stack)], [Self.swiftUIBodyTextToBodyText]))
  }

  @Test func aZStackSpacesAsTheMostAnyOfItsViewsAsksFor() throws {
    let column = RemoteVStack {
      RemoteZStack {
        RemoteText("Name")
        square
      }
      RemoteText("Caption")
      RemoteZStack {
        RemoteText("Name")
        square
      }
    }

    let expected = [0, Self.swiftUISquareToBodyText, Self.swiftUIBodyTextToSquare]
    #expect(isMeasured(try spaceBefore(column, along: .vertical), expected))
  }

  @Test func aColumnSpacesFromItsNeighbourByItsMemberOnThatSide() throws {
    let textBelow = RemoteVStack {
      RemoteVStack {
        square
        RemoteText("Last line")
      }
      RemoteText("Next line")
    }
    let squareBelow = RemoteVStack {
      RemoteVStack {
        RemoteText("First line")
        square
      }
      RemoteText("Next line")
    }

    #expect(isMeasured([try stackSpacing(textBelow)], [Self.swiftUIBodyTextToBodyText]))
    #expect(isMeasured([try stackSpacing(squareBelow)], [Self.swiftUISquareToBodyText]))
  }

  @Test func paddedTextSpacesAsAViewAboveText() throws {
    let stack = RemoteVStack {
      RemoteText("Padded").padding(4)
      RemoteText("Plain")
    }

    #expect(isMeasured([try stackSpacing(stack)], [Self.swiftUISquareToBodyText]))
  }

  /// SwiftUI turns only the padded sides standard (macOS `ImageRenderer` of the same column, 2026-12-13):
  /// padding facing away from the next line, or zero padding, keeps the text gap.
  @Test(arguments: [
    (RemoteEdgeSet.bottom, true), (.top, false), (.horizontal, false), (.all, true),
  ])
  func paddingMakesOnlyItsInsetSidesStandard(padded: RemoteEdgeSet, facesNextLine: Bool) throws {
    let stack = RemoteVStack {
      RemoteText("Padded").padding(padded, Self.paddingInset)
      RemoteText("Plain")
    }

    let expected = facesNextLine ? Self.swiftUISquareToBodyText : Self.swiftUIBodyTextToBodyText
    #expect(isMeasured([try stackSpacing(stack)], [expected]))
  }

  @Test func zeroPaddingKeepsTheTextGap() throws {
    let stack = RemoteVStack {
      RemoteText("Padded").padding(0)
      RemoteText("Plain")
    }

    #expect(isMeasured([try stackSpacing(stack)], [Self.swiftUIBodyTextToBodyText]))
  }

  @Test func explicitSpacingAlsoSeparatesSpacers() throws {
    let stack = RemoteHStack(spacing: Double(Self.explicitLength)) {
      square
      RemoteSpacer()
      square
    }

    #expect(
      try spaceBefore(stack, along: .horizontal) == [0, Self.explicitLength, Self.explicitLength])
  }

  @Test func explicitSpacingSeparatesTheViewsAnEnvironmentReaderWrites() throws {
    let column = RemoteVStack(spacing: Double(Self.explicitLength)) {
      RemoteEnvironmentReader { _ in
        square
        square
      }
    }
    let row = RemoteHStack(spacing: Double(Self.explicitLength)) {
      RemoteEnvironmentReader { _ in
        square
        square
      }
    }

    #expect(try stackSpacing(column) == Self.explicitLength)
    #expect(try stackSpacing(row) == Self.explicitLength)
  }

  @Test func anEnvironmentReadersViewsTakeTheExplicitSpacingBesideASpacer() throws {
    let row = RemoteHStack(spacing: Double(Self.explicitLength)) {
      RemoteEnvironmentReader { _ in
        square
        square
      }
      RemoteSpacer()
      square
    }

    #expect(
      try spaceBefore(row, along: .horizontal)
        == [0, Self.explicitLength, Self.explicitLength, Self.explicitLength])
  }

  @Test func anEnvironmentReadersViewsTakeTheAutomaticSpacing() throws {
    let row = RemoteHStack {
      RemoteEnvironmentReader { _ in
        square
        square
      }
      RemoteSpacer()
      square
    }

    #expect(try spaceBefore(row, along: .horizontal) == [0, Self.swiftUIStandardSpacing, 0, 0])
  }

  @Test(arguments: [true, false])
  func anEnvironmentReaderSeesTheEnvironmentAroundIt(readsSpacer: Bool) throws {
    let row = RemoteHStack {
      square
      RemoteEnvironmentReader { environment in
        if environment.readsSpacer { RemoteSpacer() } else { square }
      }
      .environment(\.readsSpacer, readsSpacer)
      square
    }

    let gap = readsSpacer ? 0 : Self.swiftUIStandardSpacing
    #expect(try spaceBefore(row, along: .horizontal) == [0, gap, gap])
  }

  @Test func aSpacerKeepsTheDefaultMinimumAlongItsStack() throws {
    let row = RemoteHStack { RemoteSpacer() }
    let column = RemoteVStack { RemoteSpacer() }

    #expect(try spacerMinimum(row) == (Self.swiftUISpacerMinLength, 0))
    #expect(try spacerMinimum(column) == (0, Self.swiftUISpacerMinLength))
  }

  @Test func aSpacerKeepsAnExplicitMinimum() throws {
    let explicit = RemoteHStack { RemoteSpacer(minLength: Double(Self.explicitLength)) }
    let none = RemoteHStack { RemoteSpacer(minLength: 0) }

    #expect(try spacerMinimum(explicit) == (Self.explicitLength, 0))
    #expect(try spacerMinimum(none) == (0, 0))
  }

  @Test(arguments: [Float(1), 2])
  func spacerMinimumKeepsItsPixelSizeAtDifferentPlaybackDensities(_ density: Float) throws {
    let minimum = Double(Self.explicitLength)
    let document = document(RemoteZStack { RemoteSpacer(minLength: minimum) }, displayScale: 2)
    let session = try NativeSwiftDocumentSession.open(data: document.encodedData())
    session.setHostDensity(density)
    let stack = try #require(children(of: try session.snapshot().root).first)
    let spacer = try #require(children(of: stack).first)
    let pixels = Self.explicitLength * Float(document.displayScale)
    #expect(spacer.minimumWidth == pixels)
    #expect(spacer.minimumHeight == pixels)
    #expect(
      try session.snapshot().densityBehavior == Int(HeaderConstants.densityBehaviorPixels))
  }

  @Test func aSpacerInitializerReferenceTakesNoArguments() throws {
    let makeSpacer: () -> RemoteSpacer = RemoteSpacer.init

    #expect(try spacerMinimum(RemoteHStack { makeSpacer() }) == (Self.swiftUISpacerMinLength, 0))
  }

  @Test func aSpacerOutsideAStackKeepsItsMinimumOnBothAxes() throws {
    let spacer = RemoteZStack { RemoteSpacer() }

    #expect(try spacerMinimum(spacer) == (Self.swiftUISpacerMinLength, Self.swiftUISpacerMinLength))
  }

  @Test func aColumnWithAFlexibleMemberWritesEachGapAsABoxBeforeItsMember() throws {
    let column = RemoteVStack {
      square
      square.flexWeight(1)
      square
    }

    #expect(try stackSpacing(column) == 0)
    #expect(try memberPaddings(column, along: .vertical) == [0, 0, 0])
    #expect(
      try spaceBefore(column, along: .vertical)
        == [0, Self.swiftUIStandardSpacing, Self.swiftUIStandardSpacing])
  }

  @Test func aNegativeSpacingOverlapsTheMembers() throws {
    let stack = RemoteHStack(spacing: -Double(Self.explicitLength)) {
      square
      square
    }

    #expect(try stackSpacing(stack) == -Self.explicitLength)
  }

  @Test func aRowWithAFlexibleMemberKeepsANegativeSpacingInItsLayout() throws {
    let row = RemoteHStack(spacing: -Double(Self.explicitLength)) {
      square
      RemoteSpacer()
      square
    }

    #expect(try stackSpacing(row) == -Self.explicitLength)
    #expect(try memberPaddings(row, along: .horizontal) == [0, 0, 0])
  }

  @Test func aNonFiniteSpacingOrMinimumIsRejected() {
    let nonFiniteSpacing = RemoteHStack(spacing: .nan) { square }
    let nonFiniteMinimum = RemoteHStack { RemoteSpacer(minLength: .nan) }

    #expect(throws: RemoteEncodingError.nonFiniteValue) { try document(nonFiniteSpacing).encode() }
    #expect(throws: RemoteEncodingError.nonFiniteValue) { try document(nonFiniteMinimum).encode() }
  }

  @Test func aModifierOtherThanPaddingKeepsTheTextSpacing() throws {
    let column = RemoteVStack {
      RemoteText("First").background(.red)
      RemoteText("Second")
    }

    #expect(isMeasured([try stackSpacing(column)], [Self.swiftUIBodyTextToBodyText]))
  }

  @Test(arguments: [true, false])
  func theTakenBranchIsTheMember(spacerBranch: Bool) throws {
    let row = RemoteHStack {
      square
      if spacerBranch { RemoteSpacer() } else { square }
    }

    #expect(try stackSpacing(row) == (spacerBranch ? 0 : Self.swiftUIStandardSpacing))
  }

  @Test func aStackReadsAPlainCustomViewsBodyOnce() throws {
    let reads = BodyReads()
    let stack = RemoteHStack {
      CountedText(reads: reads)
      RemoteSpacer()
    }

    _ = try document(stack).encode()

    #expect(reads.count == 1)
  }

  @Test func aStackReadsAModifiedCustomViewsBodyOnce() throws {
    let reads = BodyReads()
    let stack = RemoteHStack {
      square
      CountedText(reads: reads).background(.blue)
      square
    }

    _ = try document(stack).encode()

    #expect(reads.count == 1)
  }

  @Test func aStackReadsACustomBodyInARoundedBackgroundOnce() throws {
    let reads = BodyReads()
    let column = RemoteVStack {
      square
      CountedText(reads: reads)
        .background(.red, in: .roundedRectangle(cornerRadius: Self.cornerRadius))
    }

    _ = try document(column).encode()

    #expect(reads.count == 1)
  }

  @Test func aModifierOnSeveralViewsSpacesEachViewAsAMember() throws {
    let column = RemoteVStack {
      square
      TwoTextLines().foregroundStyle(.red)
    }

    let expected = [0, Self.swiftUISquareToBodyText, Self.swiftUIBodyTextToBodyText]
    #expect(isMeasured(try spaceBefore(column, along: .vertical), expected))
  }

  /// SwiftUI backs each view of a body with its own rounded background, so each is a member.
  @Test func aRoundedBackgroundOnSeveralViewsBacksEachView() throws {
    let column = RemoteVStack {
      square
      TwoTextLines().background(.red, in: .roundedRectangle(cornerRadius: Self.cornerRadius))
    }

    let expected = [0, Self.swiftUISquareToBodyText, Self.swiftUIBodyTextToBodyText]
    let spaces = try spaceBefore(column, along: .vertical)
    withKnownIssue("a rounded background draws one box around several views; tracked separately") {
      #expect(isMeasured(spaces, expected), "spaces \(spaces)")
    }
  }

  @Test(arguments: [5, 20])
  func aLongRunOfConditionalMembersSpacesFromTheLastOneShown(runLength: Int) throws {
    let isShown = (0..<runLength).map { index in index % 3 != 1 }
    let column = RemoteVStack {
      RemoteForEach(0..<runLength) { index in
        RemoteIf(RemoteBool(RemoteVariable("shown\(index)", default: isShown[index]))) {
          if index.isMultiple(of: 2) {
            AnyRemoteView(RemoteText("Line"))
          } else {
            AnyRemoteView(square)
          }
        }
      }
    }

    let shownIsText = isShown.indices.filter { isShown[$0] }.map { $0.isMultiple(of: 2) }
    let expected: [Float] =
      [0]
      + zip(shownIsText, shownIsText.dropFirst()).map { earlier, later -> Float in
        switch (earlier, later) {
        case (true, true): Self.swiftUIBodyTextToBodyText
        case (true, false): Self.swiftUIBodyTextToSquare
        case (false, true): Self.swiftUISquareToBodyText
        case (false, false): Self.swiftUIStandardSpacing
        }
      }
    let gaps = try shownMemberGaps(column)
    #expect(isMeasured(gaps, expected), "gaps \(gaps), SwiftUI \(expected)")
  }

  /// A play-time switch's states are members of the column, as a SwiftUI `switch` is: text in the
  /// selected state takes the text gap, and an unselected state leaves none.
  @Test(arguments: [StackTab.text, .square, .nothing])
  func aSwitchsSelectedStateIsTheMember(selected: StackTab) throws {
    let column = RemoteVStack {
      RemoteText("Above")
      RemoteSwitch(RemoteVariable("tab", default: selected)) { tab in
        switch tab {
        case .text: AnyRemoteView(RemoteText("Below"))
        case .square: AnyRemoteView(square)
        case .nothing: AnyRemoteView(EmptyRemoteView())
        }
      }
      RemoteText("Last")
    }

    let expected: [Float] =
      switch selected {
      case .text: [0, Self.swiftUIBodyTextToBodyText, Self.swiftUIBodyTextToBodyText]
      case .square: [0, Self.swiftUIBodyTextToSquare, Self.swiftUISquareToBodyText]
      case .nothing: [0, Self.swiftUIBodyTextToBodyText]
      }
    let gaps = try shownMemberGaps(column)
    #expect(isMeasured(gaps, expected), "gaps \(gaps), SwiftUI \(expected)")
  }

  /// SwiftUI draws no background around a hidden `if`'s views, and leaves one gap where it sits.
  @Test(arguments: [false, true])
  func aRoundedBackgroundAroundAHiddenConditionShowsNothing(isShown: Bool) throws {
    let column = RemoteVStack {
      square
      RemoteIf(RemoteBool(RemoteVariable("shown", default: isShown))) {
        square
        square
      }
      .background(.red, in: .roundedRectangle(cornerRadius: Self.cornerRadius))
      square
    }

    let gaps = try shownMemberGaps(column)
    let expected: [Float] = Array(repeating: Self.swiftUIStandardSpacing, count: isShown ? 2 : 1)
    #expect(gaps == [0] + expected, "gaps \(gaps)")
  }

  /// A conditional member is one component with a visibility operation and no animation spec, so
  /// AndroidX's players fade it in and out with the default spec (`AnimationSpec.java:40-52`,
  /// `Component.java:776-810`, embedded `RcPlayerVisibility.kt:211`) as the CMP player does.
  @Test func aConditionalMemberFadesWithThePlayersDefaultVisibilityTransition() throws {
    let column = RemoteVStack {
      square
      RemoteIf(RemoteBool(RemoteVariable("shown", default: true))) { square }
      square
    }

    let operations = try WireDocument.load(from: document(column).encode()).operations
    #expect(operations.filter { $0.opCode == .componentVisibilityOperation }.count == 1)
    #expect(!operations.contains { $0.opCode == .animationSpec || $0.opCode == .stateLayout })
  }

  /// A switch over no states adds no member, as a SwiftUI `ForEach` over an empty range, whether
  /// its index is a constant or read at play time.
  @Test(arguments: [true, false])
  func aSwitchWithNoStatesAddsNoMember(constantIndex: Bool) throws {
    let index = constantIndex ? RemoteInt(0) : RemoteInt(RemoteVariable("index", default: 0))
    let column = RemoteVStack {
      square
      RemoteSwitch(index, in: 0..<0) { _ in square }
      square
    }

    #expect(try shownMemberGaps(column) == [0, Self.swiftUIStandardSpacing])
  }

  /// SwiftUI's `if` removes a hidden branch's view whatever visibility the view gives itself, and
  /// a shown branch keeps the view's own visibility, in the one visibility the players keep.
  @Test(arguments: [
    (false, RemoteVisibility.visible, NativeSwiftVisibility.gone),
    (false, .invisible, NativeSwiftVisibility.gone),
    (true, .visible, NativeSwiftVisibility.visible),
    (true, .invisible, NativeSwiftVisibility.invisible),
  ])
  func aBranchsConditionHoldsOverItsViewsOwnVisibility(
    branchShown: Bool, ownVisibility: RemoteVisibility, expected: Int
  ) throws {
    let column = RemoteVStack {
      square
      RemoteIf(RemoteBool(RemoteVariable("branch", default: branchShown))) {
        square.visibility(RemoteVariable("own", default: ownVisibility))
      }
      square
    }

    let branchMember = try stackChildren(column)[1]
    let operations = try WireDocument.load(from: document(column).encode()).operations
    #expect(branchMember.visibility == expected)
    #expect(operations.filter { $0.opCode == .componentVisibilityOperation }.count == 1)
  }

  @Test func aVisibilityVariableChangesSpacingOnlyWhileTheMemberIsGone() throws {
    let visibility = RemoteVariable("middle", default: RemoteVisibility.visible)
    let column = RemoteVStack {
      square
      RemoteIf(RemoteBool(RemoteVariable("branch", default: true))) {
        RemoteText("Middle").visibility(visibility)
      }
      square
    }
    let session = try NativeSwiftDocumentSession.open(data: document(column).encodedData())
    for state in [RemoteVisibility.visible, .gone, .invisible, .visible] {
      #expect(session.setNamedValue(.integer(Int(state.wire)), for: visibility.name))
      let root = try #require(children(of: try session.snapshot().root).first)
      let members = children(of: root)
      let expected = state == .gone ? Self.swiftUIStandardSpacing : Self.swiftUIBodyTextToSquare
      #expect(members[1].visibility == Int(state.wire))
      #expect(isMeasured([root.spacing + members[2].padding.top], [expected]))
    }
  }

  @Test(arguments: [RemoteAxis.horizontal, .vertical])
  func aBranchWritesOneVisibilityForComposedModifiers(axis: RemoteAxis) throws {
    let inner = RemoteVariable("inner", default: RemoteVisibility.visible)
    let outer = RemoteVariable("outer", default: RemoteVisibility.gone)
    let branch = RemoteVariable("branch", default: true)
    let member = RemoteIf(RemoteBool(branch)) {
      square.visibility(inner).background(.blue).visibility(outer)
    }
    let stack =
      axis == .horizontal
      ? AnyRemoteView(RemoteHStack { member }) : AnyRemoteView(RemoteVStack { member })
    let encodedStack = try document(stack).encodedData()
    let operations = try WireDocument.load(from: Array(encodedStack)).operations
    #expect(operations.filter { $0.opCode == .componentVisibilityOperation }.count == 1)

    let session = try NativeSwiftDocumentSession.open(data: encodedStack)
    for (shown, visibility, expected) in [
      (true, RemoteVisibility.visible, NativeSwiftVisibility.visible),
      (true, .invisible, NativeSwiftVisibility.invisible),
      (false, .visible, NativeSwiftVisibility.gone),
      (true, .visible, NativeSwiftVisibility.visible),
    ] {
      #expect(session.setNamedValue(.integer(shown ? 1 : 0), for: branch.name))
      #expect(session.setNamedValue(.integer(Int(visibility.wire)), for: inner.name))
      let root = try #require(children(of: try session.snapshot().root).first)
      let member = try #require(children(of: root).first)
      #expect(member.visibility == expected)
    }
  }

  @Test func aRoundedBackgroundRetainsItsOwnVisibility() throws {
    let column = RemoteVStack {
      square.visibility(.visible)
        .background(.blue, in: .roundedRectangle(cornerRadius: Self.cornerRadius))
        .visibility(.invisible)
    }
    let wrapper = try #require(stackChildren(column).first)
    let background = try #require(children(of: wrapper).first)
    let square = try #require(children(of: background).first)

    #expect(wrapper.visibility == NativeSwiftVisibility.invisible)
    #expect(square.visibility == NativeSwiftVisibility.visible)
  }

  @Test(arguments: [RemoteAxis.horizontal, .vertical], [false, true])
  func aLiveInsetChangesOnlyItsFacingEdge(axis: RemoteAxis, isLeading: Bool) throws {
    let padding = RemoteVariable("inset", default: 0.0)
    var inset = RemoteFloat(padding)
    // The author can use an expression as large as the wire allows for the inset itself.
    for _ in 0..<((WireLimits.maxExpressionSize - 1) / 2) { inset = inset + 0 }
    let leading: RemoteEdgeSet = axis == .horizontal ? .leading : .top
    let trailing: RemoteEdgeSet = axis == .horizontal ? .trailing : .bottom
    let spacer = RemoteSpacer(length: 0)
    let stack: AnyRemoteView
    switch axis {
    case .horizontal:
      stack = AnyRemoteView(
        RemoteHStack {
          if isLeading {
            square
            RemoteHStack { spacer.padding(leading, inset) }
          } else {
            RemoteHStack { spacer.padding(trailing, inset) }
            square
          }
        })
    case .vertical:
      stack = AnyRemoteView(
        RemoteVStack {
          RemoteVStack { RemoteText("First").padding(isLeading ? [] : trailing, inset) }
          RemoteVStack { RemoteText("Second").padding(isLeading ? leading : [], inset) }
        })
    }
    let session = try NativeSwiftDocumentSession.open(data: document(stack).encodedData())
    let plainGap: Float = axis == .horizontal ? 0 : Self.swiftUIBodyTextToBodyText
    let paddedGap: Float =
      axis == .horizontal
      ? Self.swiftUIStandardSpacing
      : isLeading ? Self.swiftUIBodyTextToSquare : Self.swiftUISquareToBodyText
    let subpointInset: Float = 0.25
    let wholePointInset: Float = 5
    for insetValue in [0, subpointInset, wholePointInset, -wholePointInset, 0] {
      #expect(session.setNamedValue(.float(insetValue), for: padding.name))
      let root = try #require(children(of: try session.snapshot().root).first)
      let members = children(of: root)
      let gap =
        root.spacing + (axis == .horizontal ? members[1].padding.left : members[1].padding.top)
      let expected = insetValue == 0 ? plainGap : paddedGap
      #expect(
        isMeasured([gap], [expected]), "inset \(insetValue): expected \(expected), got \(gap)")
    }
  }

  @Test func aGoneMembersGapBoxAlsoLeavesAWeightedColumn() throws {
    let shown = RemoteBool(RemoteVariable("shown", default: false))
    let column = RemoteVStack {
      square.flexWeight(1)
      RemoteText("Middle").visible(if: shown)
      square.flexWeight(1)
    }

    let lengths = try stackChildren(column).filter { $0.visibility != NativeSwiftVisibility.gone }
      .compactMap { gapBoxLength($0, along: .vertical) }
    #expect(lengths == [Self.swiftUIStandardSpacing])
  }

  /// A nested column's edge is that of its first or last member the player shows, as SwiftUI
  /// spaces a stack from its shown subviews: a hidden spacer leaves its neighbour's edge.
  @Test(arguments: [(false, false), (true, false), (false, true), (true, true)])
  func aNestedColumnSpacesFromItsShownEdgeMember(spacerShown: Bool, spacerIsLast: Bool) throws {
    let spacer = RemoteIf(RemoteBool(RemoteVariable("spacer", default: spacerShown))) {
      RemoteSpacer(length: 0)
    }
    let column = RemoteVStack {
      if spacerIsLast {
        RemoteVStack {
          square
          spacer
        }
        square
      } else {
        square
        RemoteVStack {
          spacer
          square
        }
      }
    }

    let expected = spacerShown ? 0 : Self.swiftUIStandardSpacing
    #expect(try spaceBefore(column, along: .vertical) == [0, expected])
  }

  /// Across its axis a row's edge joins only the edges of the members the player shows: a hidden
  /// square leaves the gap between two text lines.
  @Test(arguments: [false, true])
  func aRowSpacesAcrossFromItsShownMembers(squareShown: Bool) throws {
    let column = RemoteVStack {
      RemoteText("Above")
      RemoteHStack {
        RemoteIf(RemoteBool(RemoteVariable("square", default: squareShown))) { square }
        RemoteText("Beside")
      }
    }

    let expected = squareShown ? Self.swiftUIBodyTextToSquare : Self.swiftUIBodyTextToBodyText
    let spaces = try spaceBefore(column, along: .vertical)
    #expect(isMeasured(spaces, [0, expected]), "spaces \(spaces)")
  }

  @Test(arguments: [(false, false), (false, true), (true, false), (true, true)])
  func aNestedRowCombinesManyConditionalEdges(squareShown: Bool, rowBelow: Bool) throws {
    let row = RemoteHStack {
      RemoteText("Beside")
      RemoteForEach(0..<Self.nestedRunLength) { index in
        RemoteIf(RemoteBool(RemoteVariable("square\(index)", default: squareShown && index == 0))) {
          square
        }
      }
    }
    let column = RemoteVStack {
      if rowBelow {
        RemoteText("Above")
        row
      } else {
        row
        RemoteText("Below")
      }
    }

    let shown = rowBelow ? Self.swiftUIBodyTextToSquare : Self.swiftUISquareToBodyText
    let expected = squareShown ? shown : Self.swiftUIBodyTextToBodyText
    #expect(isMeasured(try spaceBefore(column, along: .vertical), [0, expected]))
  }

  /// A nested column whose members are all hidden keeps its place with no spacing of its own, as
  /// SwiftUI's empty stack does: its neighbours touch it.
  @Test func aNestedColumnWithEveryMemberHiddenTouchesItsNeighbours() throws {
    let column = RemoteVStack {
      square
      RemoteVStack {
        RemoteIf(RemoteBool(RemoteVariable("hidden", default: false))) { square }
      }
      square
    }

    #expect(try spaceBefore(column, along: .vertical) == [0, 0, 0])
  }

  /// Hundreds of conditional members whose edges all differ still open in the native player:
  /// each member adds a few floats to the document, not one per member before it.
  @Test func manyConditionalMembersWithDifferentEdgesOpenInTheNativePlayer() throws {
    let column = RemoteVStack {
      RemoteForEach(0..<Self.longRunLength) { index in
        RemoteIf(RemoteBool(RemoteVariable("shown\(index)", default: true))) {
          if index.isMultiple(of: 2) {
            AnyRemoteView(square)
          } else {
            AnyRemoteView(RemoteText("Line").font(.system(size: Self.textSize(index))))
          }
        }
      }
    }

    let encoded = try document(column).encodedData()
    let operations = try WireDocument.load(from: [UInt8](encoded)).operations
    let floats = operations.filter { $0.opCode == .floatExpression }.count
    #expect(floats <= Self.longRunLength * Self.floatsPerConditionalMember)
    #expect(throws: Never.self) { try NativeSwiftDocumentSession.open(data: encoded) }
  }

  @Test(arguments: [RemoteAxis.horizontal, .vertical])
  func aLongRunOfConditionalTextKeepsOneCommonGap(axis: RemoteAxis) throws {
    let text = RemoteForEach(0..<Self.longRunLength) { index in
      RemoteIf(RemoteBool(RemoteVariable("line\(index)", default: true))) {
        RemoteText("Line").font(.system(size: Self.textSize(index)))
      }
    }
    let stack =
      axis == .horizontal
      ? AnyRemoteView(RemoteHStack { text }) : AnyRemoteView(RemoteVStack { text })
    let operations = try WireDocument.load(from: document(stack).encode()).operations
    let expected = axis == .horizontal ? Self.swiftUIStandardSpacing : 0

    #expect(try stackSpacing(stack) == expected)
    #expect(!operations.contains { $0.opCode == .floatExpression })
  }

  // MARK: Reading the documents

  /// `stack` as a document's only view.
  private func document(_ stack: some RemoteView, displayScale: Double = 1) -> RemoteDocument {
    RemoteDocument(width: 200, height: 200, displayScale: displayScale) { stack }
  }

  /// The points the document's only row or column puts between every pair of its children.
  private func stackSpacing(_ stack: some RemoteView, displayScale: Double = 1) throws -> Float {
    let encoded = try document(stack, displayScale: displayScale).encode()
    let spacings = try WireDocument.load(from: encoded).operations.compactMap {
      operation -> Float? in
      switch operation {
      case .rowLayout(let row): row.spacedBy
      case .columnLayout(let column): column.spacedBy
      default: nil
      }
    }
    return try #require(spacings.first)
  }

  /// The padding of each member of the document's only stack on the side facing the previous
  /// member, in points.
  private func memberPaddings(_ stack: some RemoteView, along axis: RemoteAxis) throws -> [Float] {
    try stackChildren(stack).filter { gapBoxLength($0, along: axis) == nil }.map { member in
      axis == .horizontal ? member.padding.left : member.padding.top
    }
  }

  /// The space in front of each member of the document's only stack, in points, however written:
  /// the stack's spacing, the gap boxes before the member, and its padding facing the previous one.
  private func spaceBefore(
    _ stack: some RemoteView, along axis: RemoteAxis, displayScale: Double = 1
  ) throws -> [Float] {
    let spacing = try stackSpacing(stack, displayScale: displayScale)
    var spaces: [Float] = []
    var boxLengths: Float = 0
    for child in try stackChildren(stack, displayScale: displayScale) {
      if let boxLength = gapBoxLength(child, along: axis) {
        boxLengths += boxLength
        continue
      }
      let padding = axis == .horizontal ? child.padding.left : child.padding.top
      spaces.append((spaces.isEmpty ? 0 : spacing) + boxLengths + padding)
      boxLengths = 0
    }
    return spaces
  }

  /// The length of `node` along `axis` when it is a gap box: an empty box of no depth across it.
  private func gapBoxLength(_ node: NativeSwiftNodeSnapshot, along axis: RemoteAxis) -> Float? {
    let isHorizontal = axis == .horizontal
    let alongType = isHorizontal ? node.widthType : node.heightType
    let acrossType = isHorizontal ? node.heightType : node.widthType
    let acrossValue = isHorizontal ? node.heightValue : node.widthValue
    let isEmpty = children(of: node).isEmpty && node.commands.isEmpty && node.backgroundARGB == nil
    let isGapBox =
      isEmpty && alongType == NativeSwiftDimensionType.exact
      && acrossType == NativeSwiftDimensionType.exact && acrossValue == 0
    return isGapBox ? (isHorizontal ? node.widthValue : node.heightValue) : nil
  }

  /// Whether `lengths` are `measured` within the precision the measurements are recorded to.
  private func isMeasured(_ lengths: [Float], _ measured: [Float]) -> Bool {
    lengths.count == measured.count
      && zip(lengths, measured).allSatisfy { length, measured in
        abs(length - measured) <= Self.measurementPrecision
      }
  }

  /// The space in front of each member of the document's only column that the player shows, in
  /// points: its padding facing the previous member and, after the first, the column's spacing.
  private func shownMemberGaps(_ column: some RemoteView) throws -> [Float] {
    let spacing = try stackSpacing(column)
    let shown = try stackChildren(column).filter { member in
      member.visibility == NativeSwiftVisibility.visible
    }
    return shown.indices.map { index in
      (index == 0 ? 0 : spacing) + shown[index].padding.top
    }
  }

  /// The children of the document's only stack.
  private func stackChildren(_ stack: some RemoteView, displayScale: Double = 1) throws
    -> [NativeSwiftNodeSnapshot]
  {
    let session = try NativeSwiftDocumentSession.open(
      data: document(stack, displayScale: displayScale).encodedData())
    let root = try #require(children(of: try session.snapshot().root).first)
    return children(of: root)
  }

  /// The least width and height the spacer in the document's only container may take, in points.
  private func spacerMinimum(_ container: some RemoteView) throws -> (width: Float, height: Float) {
    let session = try NativeSwiftDocumentSession.open(data: document(container).encodedData())
    let root = try #require(children(of: try session.snapshot().root).first)
    let spacer = try #require(children(of: root).first)
    return (spacer.minimumWidth, spacer.minimumHeight)
  }

  private func children(of node: NativeSwiftNodeSnapshot) -> [NativeSwiftNodeSnapshot] {
    node.children.flatMap { child in child.kind == .content ? children(of: child) : [child] }
  }
}

/// How many times the stacks read a ``CountedText``'s body.
private final class BodyReads: @unchecked Sendable { var count = 0 }

/// A custom view that counts the reads of its body.
private struct CountedText: RemoteView {
  let reads: BodyReads

  var body: some RemoteView {
    reads.count += 1
    return RemoteText("Counted")
  }
}

/// A custom view whose body is two text lines, one above the other in a column.
private struct TwoTextLines: RemoteView {
  var body: some RemoteView {
    RemoteText("First")
    RemoteText("Second")
  }
}

/// The states of a switch in a column test.
enum StackTab: RemoteStateValue { case text, square, nothing }

/// Whether a reader in a test writes a spacer rather than a square.
private struct ReadsSpacerKey: RemoteEnvironmentKey {
  static let defaultValue = false
}

extension RemoteEnvironmentValues {
  fileprivate var readsSpacer: Bool {
    get { self[ReadsSpacerKey.self] }
    set { self[ReadsSpacerKey.self] = newValue }
  }
}
