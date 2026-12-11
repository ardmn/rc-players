import Foundation
@_spi(RemoteComposeController) import RcNativePlayerCore
import RcWireOperations
import Testing

@testable import RcCreation

/// A stack without a spacing spaces its children as SwiftUI does, and a spacer keeps SwiftUI's
/// minimum length. The two lengths are SwiftUI's, as `SwiftUIMetricsProbeTests` measures them.
@Suite struct RemoteStackSpacingTests {
  /// SwiftUI's automatic spacing between two adjacent views that are not both text lines.
  private static let swiftUIStandardSpacing: Float = 8
  /// SwiftUI's `Spacer()` minimum length when `minLength` is `nil`.
  private static let swiftUISpacerMinLength: Float = 8
  /// An explicit spacing or minimum length unlike any SwiftUI default.
  private static let explicitLength: Float = 6

  private static let side: RemoteFloat = 10
  /// Any radius: a rounded background with even corners is drawn in one box.
  private static let cornerRadius = 4.0

  private var square: some RemoteView { RemoteColor.red.frame(width: Self.side, height: Self.side) }

  @Test func twoViewsTakeTheStandardSpacing() throws {
    let stack = RemoteVStack {
      square
      square
    }

    #expect(try stackSpacing(stack) == Self.swiftUIStandardSpacing)
    #expect(try memberGaps(stack, along: .vertical) == [0, 0])
  }

  @Test func aSpacerHasNoAutomaticGapOnEitherSide() throws {
    let stack = RemoteHStack {
      square
      RemoteSpacer()
      square
      square
    }

    #expect(try memberGaps(stack, along: .horizontal) == [0, 0, 0, Self.swiftUIStandardSpacing])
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

    #expect(try memberGaps(stack, along: .vertical) == [0, 0, 0, Self.swiftUIStandardSpacing])
  }

  @Test func twoTextLinesInAColumnHaveNoAutomaticGap() throws {
    let stack = RemoteVStack {
      RemoteText("Title")
      RemoteText("Subtitle")
      square
    }

    #expect(try memberGaps(stack, along: .vertical) == [0, 0, Self.swiftUIStandardSpacing])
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

    #expect(try stackSpacing(stack) == 0)
  }

  @Test func aRowsSpacersAddNothingToItsSpacingAcrossIt() throws {
    let stack = RemoteVStack {
      RemoteHStack {
        RemoteText("Name")
        RemoteSpacer()
      }
      RemoteText("Caption")
    }

    #expect(try stackSpacing(stack) == 0)
  }

  @Test func aZStackSpacesAsTheViewsItOverlaps() throws {
    let stack = RemoteVStack {
      RemoteZStack { RemoteText("Name") }
      RemoteText("Caption")
    }

    #expect(try stackSpacing(stack) == 0)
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

    #expect(try stackSpacing(textBelow) == 0)
    #expect(try stackSpacing(squareBelow) == Self.swiftUIStandardSpacing)
  }

  @Test func paddedTextTakesTheStandardSpacing() throws {
    let stack = RemoteVStack {
      RemoteText("Padded").padding(4)
      RemoteText("Plain")
    }

    #expect(try stackSpacing(stack) == Self.swiftUIStandardSpacing)
  }

  @Test func explicitSpacingAlsoSeparatesSpacers() throws {
    let stack = RemoteHStack(spacing: Double(Self.explicitLength)) {
      square
      RemoteSpacer()
      square
    }

    #expect(
      try memberGaps(stack, along: .horizontal) == [0, Self.explicitLength, Self.explicitLength])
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
      try memberGaps(row, along: .horizontal)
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

    #expect(try memberGaps(row, along: .horizontal) == [0, Self.swiftUIStandardSpacing, 0, 0])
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

  @Test func aSpacerInitializerReferenceTakesNoArguments() throws {
    let makeSpacer: () -> RemoteSpacer = RemoteSpacer.init

    #expect(try spacerMinimum(RemoteHStack { makeSpacer() }) == (Self.swiftUISpacerMinLength, 0))
  }

  @Test func aSpacerOutsideAStackKeepsItsMinimumOnBothAxes() throws {
    let spacer = RemoteZStack { RemoteSpacer() }

    #expect(try spacerMinimum(spacer) == (Self.swiftUISpacerMinLength, Self.swiftUISpacerMinLength))
  }

  @Test func aColumnWithAFlexibleMemberWritesEachGapOnItsMember() throws {
    let column = RemoteVStack {
      square
      square.flexWeight(1)
      square
    }

    #expect(try stackSpacing(column) == 0)
    #expect(
      try memberGaps(column, along: .vertical)
        == [0, Self.swiftUIStandardSpacing, Self.swiftUIStandardSpacing])
  }

  @Test func aNegativeSpacingOverlapsTheMembers() throws {
    let stack = RemoteHStack(spacing: -Double(Self.explicitLength)) {
      square
      square
    }

    #expect(try stackSpacing(stack) == -Self.explicitLength)
  }

  @Test func aRowWithAFlexibleMemberDropsANegativeSpacing() throws {
    let row = RemoteHStack(spacing: -Double(Self.explicitLength)) {
      square
      RemoteSpacer()
      square
    }

    #expect(try memberGaps(row, along: .horizontal) == [0, 0, 0])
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

    #expect(try stackSpacing(column) == 0)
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

    #expect(try memberGaps(column, along: .vertical) == [0, Self.swiftUIStandardSpacing, 0])
  }

  @Test func aRoundedBackgroundOnSeveralViewsIsOneMember() throws {
    let column = RemoteVStack {
      square
      TwoTextLines().background(.red, in: .roundedRectangle(cornerRadius: Self.cornerRadius))
    }

    #expect(try stackSpacing(column) == Self.swiftUIStandardSpacing)
    #expect(try memberGaps(column, along: .vertical) == [0, 0])
  }

  // MARK: Reading the documents

  /// `stack` as a document's only view.
  private func document(_ stack: some RemoteView) -> RemoteDocument {
    RemoteDocument(width: 200, height: 200) { stack }
  }

  /// The points the document's only row or column puts between every pair of its children.
  private func stackSpacing(_ stack: some RemoteView) throws -> Float {
    let spacings = try WireDocument.load(from: document(stack).encode()).operations.compactMap {
      operation -> Float? in
      switch operation {
      case .rowLayout(let row): row.spacedBy
      case .columnLayout(let column): column.spacedBy
      default: nil
      }
    }
    return try #require(spacings.first)
  }

  /// The gap in front of each child of the document's only stack, in points: the stack's spacing
  /// written as each child's padding on the side facing the previous child.
  private func memberGaps(_ stack: some RemoteView, along axis: RemoteStackAxis) throws -> [Float] {
    let session = try NativeSwiftDocumentSession.open(data: document(stack).encodedData())
    let root = try #require(children(of: try session.snapshot().root).first)
    return children(of: root).map { axis == .horizontal ? $0.padding.left : $0.padding.top }
  }

  /// The space in front of each child of the document's only stack, in points, however written:
  /// the stack's spacing plus the child's padding facing the previous child.
  private func spaceBefore(_ stack: some RemoteView, along axis: RemoteStackAxis) throws
    -> [Float]
  {
    let spacing = try stackSpacing(stack)
    return try memberGaps(stack, along: axis).enumerated().map { index, padding in
      index == 0 ? padding : padding + spacing
    }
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
