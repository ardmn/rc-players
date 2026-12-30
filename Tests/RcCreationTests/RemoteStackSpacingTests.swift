import Foundation
@_spi(RemoteComposeController) import RcNativePlayerCore
import RcWireOperations
import Testing

@testable import RcCreation

/// A spacer keeps SwiftUI's minimum length along its stack.
@Suite struct RemoteStackSpacingTests {
  /// SwiftUI's `Spacer()` minimum length when `minLength` is `nil`: the system's default spacing
  /// (Apple, `Spacer.init(minLength:)`), 8 points in a rendered `HStack` on iOS 27.2 and macOS 27,
  /// and on both axes of a `ZStack { Spacer() }` measured on macOS 27.
  private static let swiftUISpacerMinLength: Float = 8
  private static let retinaDisplayScale = 2.0
  /// An explicit minimum length unlike any SwiftUI default.
  private static let explicitLength: Float = 6
  /// An exact frame length below every minimum these tests use, as the SwiftUI probes' 4-pt frame.
  private static let lengthBelowTheMinimum: Float = 4
  /// ``lengthBelowTheMinimum`` as a frame length.
  private static let frameBelowTheMinimum = RemoteFloat(lengthBelowTheMinimum)
  /// A spacer's minimum as SwiftUI's default (`nil`) and as an explicit length.
  private static let minimumLengths: [Double?] = [nil, Double(explicitLength)]
  /// A padding or row gap on one side of a spacer, in points: any length that is not 0.
  private static let spacerPaddingLength: Float = 2
  /// ``spacerPaddingLength`` as a padding.
  private static let spacerPadding = RemoteFloat(spacerPaddingLength)
  /// The side of every test document, in points: room for each layout here.
  private static let documentSide = 200.0

  @Test func aSpacerKeepsTheDefaultMinimumAlongItsStack() throws {
    let row = RemoteHStack { RemoteSpacer() }
    let column = RemoteVStack { RemoteSpacer() }

    #expect(try spacerMinimum(row) == (Self.swiftUISpacerMinLength, 0))
    #expect(try spacerMinimum(column) == (0, Self.swiftUISpacerMinLength))
  }

  @Test func aSpacerKeepsAnExplicitMinimum() throws {
    let rowWithExplicitMinimum = RemoteHStack {
      RemoteSpacer(minLength: Double(Self.explicitLength))
    }

    #expect(try spacerMinimum(rowWithExplicitMinimum) == (Self.explicitLength, 0))
  }

  @Test func aSpacerWithAZeroMinimumHasNone() throws {
    let rowWithZeroMinimum = RemoteHStack { RemoteSpacer(minLength: 0) }

    #expect(try spacerMinimum(rowWithZeroMinimum) == (0, 0))
  }

  @Test func aSpacerMinimumIsWrittenInDocumentPixels() throws {
    // A display scale other than 1, so points and pixels differ.
    let zStack = RemoteZStack { RemoteSpacer(minLength: Double(Self.explicitLength)) }
    let pixels = Self.explicitLength * Float(Self.retinaDisplayScale)

    let minimum = try spacerMinimum(zStack, displayScale: Self.retinaDisplayScale)

    #expect(minimum == (pixels, pixels))
  }

  @Test func aDocumentWithAMinimumDeclaresPixelDensityBehavior() throws {
    let zStack = RemoteZStack { RemoteSpacer() }

    #expect(try densityBehavior(zStack) == Int(HeaderConstants.densityBehaviorPixels))
  }

  @Test func aDocumentWithoutAMinimumKeepsTheDefaultDensityBehavior() throws {
    let noMinimum = RemoteHStack { RemoteSpacer(minLength: 0) }

    #expect(try densityBehavior(noMinimum) == Int(HeaderConstants.densityBehaviorLegacy))
  }

  @Test func aSpacerMinimumLeavesItsMaximumOpenAsAndroidXDoes() throws {
    // AndroidX `widthIn`'s open maximum: `Float.MAX_VALUE`
    // (`WidthInModifier.kt:34` at eea249910d72).
    let androidXOpenMaximum = Float.greatestFiniteMagnitude
    let row = RemoteHStack { RemoteSpacer() }
    let column = RemoteVStack { RemoteSpacer() }

    let operations =
      try WireDocument.load(from: document(row).encode()).operations
      + WireDocument.load(from: document(column).encode()).operations
    let maxima = operations.compactMap { operation -> Float? in
      switch operation {
      case .widthInModifierOperation(let width): width.max
      case .heightInModifierOperation(let height): height.max
      default: nil
      }
    }

    #expect(maxima == [androidXOpenMaximum, androidXOpenMaximum])
  }

  @Test func aSpacerInitializerReferenceTakesNoArguments() throws {
    let makeSpacer: () -> RemoteSpacer = RemoteSpacer.init

    #expect(try spacerMinimum(RemoteHStack { makeSpacer() }) == (Self.swiftUISpacerMinLength, 0))
  }

  /// `ZStack { Spacer() }` and a bare `Spacer()` are 8 × 8 in SwiftUI at the tightest proposal.
  @Test func aSpacerOutsideAStackKeepsItsMinimumOnBothAxes() throws {
    let zStack = RemoteZStack { RemoteSpacer() }

    #expect(try spacerMinimum(zStack) == (Self.swiftUISpacerMinLength, Self.swiftUISpacerMinLength))
  }

  /// A `ZStack` is the spacer's nearest stack even inside a row: `HStack(spacing: 0) { red 20 × 4;
  /// ZStack { Spacer() } }` is 28 × 8 in SwiftUI.
  @Test func aSpacerInAZStackInARowKeepsItsMinimumOnBothAxes() throws {
    let zStackInRow = RemoteHStack { RemoteZStack { RemoteSpacer() } }
    let bothAxes = WrittenMinimums(
      widths: [Self.swiftUISpacerMinLength], heights: [Self.swiftUISpacerMinLength])

    #expect(try writtenMinimums(zStackInRow) == bothAxes)
  }

  /// SwiftUI's `if` adds no view, so a spacer in a branch is its row's spacer: a 4-pt row of
  /// `HStack { square; if flag { Spacer() } else { Spacer() } }` stays 4 pt high.
  @Test func aSpacerInAPlayTimeConditionalKeepsItsMinimumOnlyAlongItsStack() throws {
    let isOn = RemoteVariable("isOn", default: false)
    let row = RemoteHStack {
      RemoteIf(RemoteBool(isOn)) {
        RemoteSpacer()
      } else: {
        RemoteSpacer()
      }
    }

    #expect(
      try writtenMinimums(row)
        == .init(widths: [Self.swiftUISpacerMinLength, Self.swiftUISpacerMinLength], heights: []))
  }

  /// A `switch` adds no view either: `VStack { bar; switch on { case true: Spacer(); case false:
  /// Spacer() }; bar }` with 0-wide, 10-pt bars is 0 × 28 in SwiftUI.
  @Test func aSpacerInAPlayTimeSwitchInAColumnKeepsItsMinimumOnlyAlongIt() throws {
    let isOn = RemoteVariable("isOn", default: false)
    let column = RemoteVStack {
      RemoteSwitch(isOn) { isOn in
        if isOn { RemoteSpacer() } else { RemoteSpacer() }
      }
    }

    #expect(
      try writtenMinimums(column)
        == .init(widths: [], heights: [Self.swiftUISpacerMinLength, Self.swiftUISpacerMinLength]))
  }

  /// SwiftUI's `padding` adds no stack, so a padded conditional's spacer is still its row's.
  @Test func aSpacerInAPaddedConditionalKeepsItsMinimumOnlyAlongItsStack() throws {
    // A padding of any length: it makes the writer box the view it pads.
    let anyPadding: RemoteFloat = 1
    let isOn = RemoteVariable("isOn", default: false)
    let paddedRow = RemoteHStack {
      RemoteIf(RemoteBool(isOn)) { RemoteSpacer() }.padding(anyPadding)
    }

    #expect(
      try writtenMinimums(paddedRow) == .init(widths: [Self.swiftUISpacerMinLength], heights: []))
  }

  /// A rounded background draws on boxes around a conditional; SwiftUI applies it to the branch,
  /// and `Spacer().background(_:in:)` in a row is still the row's spacer.
  @Test func aConditionalSpacerOnARoundedBackgroundKeepsItsMinimumOnlyAlongItsStack() throws {
    // A corner radius of any length: a rounded background draws on boxes the writer adds.
    let anyCornerRadius = 2.0
    let isOn = RemoteVariable("isOn", default: false)
    let row = RemoteHStack {
      RemoteIf(RemoteBool(isOn)) { RemoteSpacer() }
        .background(.red, in: .roundedRectangle(cornerRadius: anyCornerRadius))
    }

    #expect(try writtenMinimums(row) == .init(widths: [Self.swiftUISpacerMinLength], heights: []))
  }

  /// SwiftUI's `frame(width:height:)` fixes the size: `HStack { bar; Spacer().frame(width: 4); bar }`
  /// with 10-pt bars is 24 pt wide, with `minLength: 6` too.
  @Test(arguments: minimumLengths)
  func anExactFrameAlongARowReplacesTheMinimum(minLength: Double?) throws {
    let row = RemoteHStack {
      RemoteSpacer(minLength: minLength).frame(width: Self.frameBelowTheMinimum)
    }

    #expect(try writtenMinimums(row) == .init(widths: [], heights: []))
  }

  /// `VStack { bar; Spacer().frame(height: 4); bar }` with 10-pt bars is 24 pt high in SwiftUI,
  /// with `minLength: 6` too.
  @Test(arguments: minimumLengths)
  func anExactFrameAlongAColumnReplacesTheMinimum(minLength: Double?) throws {
    let column = RemoteVStack {
      RemoteSpacer(minLength: minLength).frame(height: Self.frameBelowTheMinimum)
    }

    #expect(try writtenMinimums(column) == .init(widths: [], heights: []))
  }

  /// `VStack { bar; Spacer().frame(maxWidth: .infinity).frame(height: 4); bar }` with 10-pt bars
  /// is 24 pt high in SwiftUI, as with the frames swapped: an exact frame anywhere fixes the size.
  @Test func anExactFrameAroundAFillFrameReplacesTheMinimum() throws {
    let column = RemoteVStack {
      RemoteSpacer().frame(maxWidth: .infinity).frame(height: Self.frameBelowTheMinimum)
    }

    #expect(try writtenMinimums(column) == .init(widths: [], heights: []))
  }

  /// `HStack { bar; Spacer().frame(maxHeight: .infinity).frame(width: 4); bar }` with 10-pt bars
  /// is 24 pt wide in SwiftUI, as with the frames swapped: an exact frame anywhere fixes the size.
  @Test func anExactFrameAroundAFillFrameReplacesTheMinimumAlongARow() throws {
    let row = RemoteHStack {
      RemoteSpacer().frame(maxHeight: .infinity).frame(width: Self.frameBelowTheMinimum)
    }

    #expect(try writtenMinimums(row) == .init(widths: [], heights: []))
  }

  /// `VStack { bar; Spacer().frame(width: 4); bar }` with 10-pt bars is 4 × 28 in SwiftUI: the
  /// minimum along the column stays.
  @Test func anExactFrameAcrossAColumnKeepsTheMinimumAlongIt() throws {
    let column = RemoteVStack { RemoteSpacer().frame(width: Self.frameBelowTheMinimum) }

    #expect(
      try writtenMinimums(column) == .init(widths: [], heights: [Self.swiftUISpacerMinLength]))
  }

  /// `HStack { bar; Spacer().frame(maxWidth: .infinity); bar }` with 10-pt bars is 28 pt wide at
  /// the tightest proposal in SwiftUI: a fill frame does not fix the size.
  @Test func aFillFrameAlongARowKeepsTheMinimum() throws {
    let row = RemoteHStack { RemoteSpacer().frame(maxWidth: .infinity) }

    #expect(try writtenMinimums(row) == .init(widths: [Self.swiftUISpacerMinLength], heights: []))
  }

  /// `ZStack { Spacer().frame(width: 4) }` is 4 × 8 in SwiftUI: the frame fixes its axis only.
  @Test func anExactWidthOutsideAStackKeepsTheMinimumOnTheHeight() throws {
    let zStack = RemoteZStack { RemoteSpacer().frame(width: Self.frameBelowTheMinimum) }

    #expect(
      try writtenMinimums(zStack) == .init(widths: [], heights: [Self.swiftUISpacerMinLength]))
  }

  /// `ZStack { Spacer().frame(width: 4, height: 4) }` is 4 × 4 in SwiftUI, so the document writes
  /// no minimum and keeps the default density behavior.
  @Test func anExactFrameOnBothAxesOutsideAStackLeavesNoMinimum() throws {
    let zStack = RemoteZStack {
      RemoteSpacer().frame(width: Self.frameBelowTheMinimum, height: Self.frameBelowTheMinimum)
    }

    #expect(try writtenMinimums(zStack) == .init(widths: [], heights: []))
    #expect(try densityBehavior(zStack) == Int(HeaderConstants.densityBehaviorLegacy))
  }

  /// `HStack { bar; if on { Spacer().frame(width: 4) }; bar }` with 10-pt bars is 24 pt wide in
  /// SwiftUI: the branch's frame fixes the spacer as it does outside a conditional.
  @Test func anExactFrameOnAConditionalSpacerReplacesTheMinimum() throws {
    let isOn = RemoteVariable("isOn", default: false)
    let row = RemoteHStack {
      RemoteIf(RemoteBool(isOn)) { RemoteSpacer().frame(width: Self.frameBelowTheMinimum) }
    }

    #expect(try writtenMinimums(row) == .init(widths: [], heights: []))
  }

  /// A frame on the conditional sizes the box the row measures, which every player takes as its
  /// first `Width` (AndroidX `LayoutComponent.java:409` at eea249910d72).
  @Test func anExactFrameOnAConditionalSizesTheBoxItsRowMeasures() throws {
    let isOn = RemoteVariable("isOn", default: false)
    let row = RemoteHStack {
      RemoteIf(RemoteBool(isOn)) { RemoteSpacer() }.frame(width: Self.frameBelowTheMinimum)
    }

    let box = try firstChild(of: row)

    #expect(box.widthType == NativeSwiftDimensionType.exact)
    #expect(box.widthValue == Self.lengthBelowTheMinimum)
  }

  /// 100-pt `HStack(spacing: 0) { red 10; Spacer(minLength: 56); green 1; Spacer(minLength: 0);
  /// blue 10 }`: SwiftUI starts blue at x=90, AndroidX View at 106.5 with the minimum, 90 without.
  @Test func twoSpacersInARowWriteNoMinimum() throws {
    let row = RemoteHStack {
      RemoteSpacer(minLength: Double(Self.explicitLength))
      RemoteSpacer(minLength: 0)
    }

    #expect(try writtenMinimums(row) == .init(widths: [], heights: []))
  }

  /// In a 100-pt `HStack(spacing: 0) { red 45; Spacer(); green.frame(height: 4); blue 45 }`
  /// SwiftUI starts blue at x=55. AndroidX View with the spacer's 8-pt minimum started it at x=58
  /// and clipped 3 pt; without one, at x=55.
  @Test func aSpacerBesideAFlexWeightInARowWritesNoMinimum() throws {
    let row = RemoteHStack {
      RemoteSpacer()
      RemoteColor.green.flexWeight(1)
    }

    #expect(try writtenMinimums(row) == .init(widths: [], heights: []))
  }

  /// `ColumnLayout` sizes weighted children as `RowLayout` does, so a column's spacer beside a
  /// flex weight writes no minimum either.
  @Test func aSpacerBesideAFlexWeightInAColumnWritesNoMinimum() throws {
    let column = RemoteVStack {
      RemoteSpacer()
      RemoteColor.green.flexWeight(1)
    }

    #expect(try writtenMinimums(column) == .init(widths: [], heights: []))
  }

  /// 100-pt `HStack(spacing: 0) { red 30; Spacer().frame(width: 20); green 1; Spacer(); blue 45 }`:
  /// SwiftUI starts blue at x=59, so the framed spacer leaves the other its 8-pt minimum.
  @Test func anExactFrameAlongARowLeavesTheOtherSpacerItsMinimum() throws {
    let row = RemoteHStack {
      RemoteSpacer().frame(width: Self.frameBelowTheMinimum)
      RemoteSpacer()
    }

    #expect(try writtenMinimums(row) == .init(widths: [Self.swiftUISpacerMinLength], heights: []))
  }

  /// An exact frame across a column leaves its spacer flexible along it, sharing the column.
  @Test func anExactFrameAcrossAColumnKeepsTheSpacerFlexible() throws {
    let column = RemoteVStack {
      RemoteSpacer().frame(width: Self.frameBelowTheMinimum)
      RemoteSpacer()
    }

    #expect(try writtenMinimums(column) == .init(widths: [], heights: []))
  }

  /// A spacer in a play-time conditional is a flexible member of its row, as in SwiftUI's `if`.
  @Test func aSpacerBesideAPlayTimeConditionalSpacerWritesNoMinimum() throws {
    let isOn = RemoteVariable("isOn", default: false)
    let row = RemoteHStack {
      RemoteSpacer()
      RemoteIf(RemoteBool(isOn)) { RemoteSpacer() }
    }

    #expect(try writtenMinimums(row) == .init(widths: [], heights: []))
  }

  /// A nested stack's members are that stack's, not its row's: the row's spacer is still the row's
  /// only flexible member, and the column's spacer shares the column with a flex weight.
  @Test func aNestedStackCountsOnlyItsOwnFlexibleMembers() throws {
    let row = RemoteHStack {
      RemoteSpacer()
      RemoteVStack {
        RemoteSpacer()
        RemoteColor.green.flexWeight(1)
      }
    }

    #expect(try writtenMinimums(row) == .init(widths: [Self.swiftUISpacerMinLength], heights: []))
  }

  /// What a weighted view holds does not change its share, so a stack does not ask.
  @Test func theBodyOfAWeightedViewIsReadOnce() throws {
    final class ReadCounter: @unchecked Sendable { var reads = 0 }
    struct CountedView: RemoteView {
      let counter: ReadCounter
      var body: some RemoteView {
        counter.reads += 1
        return RemoteColor.green
      }
    }
    let inRow = ReadCounter()
    let inColumn = ReadCounter()

    _ = try writtenMinimums(RemoteHStack { CountedView(counter: inRow).flexWeight(1) })
    _ = try writtenMinimums(RemoteVStack { CountedView(counter: inColumn).flexWeight(1) })

    #expect(inRow.reads == 1)
    #expect(inColumn.reads == 1)
  }

  /// 20-pt `HStack(spacing: 0) { red 5; Spacer(minLength: 8).padding(.horizontal, 2); blue 5 }`:
  /// SwiftUI starts blue at x=17; AndroidX View, measuring the padded box, needs a 12-pt minimum.
  @Test func aWeightedSpacerMinimumIncludesItsPaddingAlongTheRow() throws {
    let row = RemoteHStack {
      RemoteSpacer(minLength: Double(Self.swiftUISpacerMinLength))
        .frame(height: Self.frameBelowTheMinimum)
        .padding(.horizontal, Self.spacerPadding)
    }

    #expect(
      try writtenMinimums(row)
        == .init(widths: [Self.swiftUISpacerMinLength + 2 * Self.spacerPaddingLength], heights: []))
  }

  /// `ColumnLayout` compares a weighted child's `HeightIn` with its whole box as `RowLayout` does.
  @Test func aWeightedSpacerMinimumIncludesItsPaddingAlongTheColumn() throws {
    let column = RemoteVStack {
      RemoteSpacer().padding(.vertical, Self.spacerPadding)
    }

    #expect(
      try writtenMinimums(column)
        == .init(widths: [], heights: [Self.swiftUISpacerMinLength + 2 * Self.spacerPaddingLength]))
  }

  /// In a 20-pt `HStack(spacing: 2) { red 5; Spacer(minLength: 8); blue 5 }` SwiftUI starts blue
  /// at x=17. The writer puts the row's gap inside the spacer's box as leading padding.
  @Test func aWeightedSpacerMinimumIncludesTheRowGap() throws {
    let row = RemoteHStack(spacing: Double(Self.spacerPaddingLength)) {
      RemoteColor.red.frame(width: Self.frameBelowTheMinimum)
      RemoteSpacer()
    }

    #expect(
      try writtenMinimums(row)
        == .init(widths: [Self.swiftUISpacerMinLength + Self.spacerPaddingLength], heights: []))
  }

  /// SwiftUI's `frame(height:)` leaves the padded spacer's width alone, 12 pt, so the padding
  /// inside it still counts.
  @Test func aWeightedSpacerMinimumIncludesPaddingInsideAFrameAcrossItsRow() throws {
    let row = RemoteHStack {
      RemoteSpacer()
        .padding(.horizontal, Self.spacerPadding)
        .frame(height: Self.frameBelowTheMinimum)
    }

    #expect(
      try writtenMinimums(row)
        == .init(widths: [Self.swiftUISpacerMinLength + 2 * Self.spacerPaddingLength], heights: []))
  }

  /// A spacer in a play-time conditional is not weighted, and AndroidX adds a box's padding
  /// outside its minimum (`LayoutComponent.java:700` at eea249910d72).
  @Test func aSpacerInAPlayTimeConditionalLeavesOutItsPadding() throws {
    let isOn = RemoteVariable("isOn", default: false)
    let row = RemoteHStack {
      RemoteIf(RemoteBool(isOn)) { RemoteSpacer().padding(.horizontal, Self.spacerPadding) }
    }

    #expect(try writtenMinimums(row) == .init(widths: [Self.swiftUISpacerMinLength], heights: []))
  }

  /// Padding across the row sits beside the spacer, not along it.
  @Test func aWeightedSpacerMinimumLeavesOutPaddingAcrossItsRow() throws {
    let row = RemoteHStack { RemoteSpacer().padding(.vertical, Self.spacerPadding) }

    #expect(try writtenMinimums(row) == .init(widths: [Self.swiftUISpacerMinLength], heights: []))
  }

  /// The host may change the padding while the document plays.
  @Test(arguments: [0, Double(swiftUISpacerMinLength)], [1, retinaDisplayScale])
  func aWeightedSpacerMinimumFollowsAPaddingOfTheHost(
    minLength: Double, displayScale: Double
  ) throws {
    try expectMinimumFollowsPadding(minLength: minLength, displayScale: displayScale) { $0 }
  }

  /// The sum of two such paddings, written out, is longer than an expression may be.
  @Test(arguments: [1, retinaDisplayScale])
  func aWeightedSpacerMinimumFollowsALongExpressionOfPadding(displayScale: Double) throws {
    let additions = 7
    try expectMinimumFollowsPadding(
      minLength: Double(Self.swiftUISpacerMinLength), displayScale: displayScale
    ) { inset in (0..<additions).reduce(inset) { sum, _ in sum + 1 } }
  }

  /// Plays a spacer with `padding` of a variable on both sides, then changes the variable.
  private func expectMinimumFollowsPadding(
    minLength: Double, displayScale: Double, sourceLocation: SourceLocation = #_sourceLocation,
    padding: (RemoteFloat) -> RemoteFloat
  ) throws {
    let start = Double(Self.spacerPaddingLength)
    let inset = RemoteVariable("inset", default: start)
    let row = RemoteHStack {
      RemoteSpacer(minLength: minLength).padding(.horizontal, padding(RemoteFloat(inset)))
    }
    let session = try NativeSwiftDocumentSession.open(
      data: document(row, displayScale: displayScale).encodedData())

    for written in [start, 2 * start] {
      #expect(session.setFloat(Float(written), for: inset.name))
      let row = try #require(children(of: try session.snapshot().root).first)
      let spacer = try #require(children(of: row).first)
      let side = try #require(padding(RemoteFloat(written)).constant)

      #expect(
        spacer.minimumWidth == (Float(minLength) + 2 * side) * Float(displayScale),
        "a padding of \(side)", sourceLocation: sourceLocation)
    }
  }

  /// Outside a stack AndroidX adds a box's padding outside its minimum
  /// (`LayoutComponent.java:700` at eea249910d72), so the minimum is the spacer's own.
  @Test func aSpacerOutsideAStackLeavesOutItsPadding() throws {
    let zStack = RemoteZStack { RemoteSpacer().padding(Self.spacerPadding) }

    #expect(try spacerMinimum(zStack) == (Self.swiftUISpacerMinLength, Self.swiftUISpacerMinLength))
  }

  /// The axes a flexible spacer keeps its minimum on, for every stack axis and exact frame, as
  /// SwiftUI sizes `Spacer()` in an `HStack`, a `VStack` and a `ZStack` (no stack axis).
  @Test func aSpacerMinimumHoldsAlongItsStackOnAxesNoExactFrameFixes() {
    typealias Axes = (width: Bool, height: Bool)
    let none: Axes = (false, false)
    let width: Axes = (true, false)
    let height: Axes = (false, true)
    let both: Axes = (true, true)
    let table: [(nearestStackAxisIsWidth: Bool?, exactFrame: Axes, expected: Axes)] = [
      (true, none, width), (true, width, none), (true, height, width), (true, both, none),
      (false, none, height), (false, width, height), (false, height, none), (false, both, none),
      (nil, none, both), (nil, width, height), (nil, height, width), (nil, both, none),
    ]

    for expectation in table {
      let minimum = RemoteWriter.spacerMinimum(
        minLength: .points(Double(Self.explicitLength)),
        nearestStackAxisIsWidth: expectation.nearestStackAxisIsWidth, flexibleMembersInStack: 1,
        exactFrame: expectation.exactFrame, weightedBoxPadding: .init())

      #expect(
        (minimum.width != nil, minimum.height != nil) == expectation.expected, "\(expectation)")
    }
  }

  /// A stack's second flexible member removes the minimum on every axis, for a row and a column.
  @Test(arguments: [true, false])
  func aSpacerMinimumIsWrittenOnlyForItsStacksSoleFlexibleMember(stackAxisIsWidth: Bool) {
    let minimum = RemoteWriter.spacerMinimum(
      minLength: .points(Double(Self.explicitLength)), nearestStackAxisIsWidth: stackAxisIsWidth,
      flexibleMembersInStack: 2, exactFrame: (false, false), weightedBoxPadding: .init())

    #expect(minimum.width == nil && minimum.height == nil)
  }

  /// 1.2 and 0.1 are added before the sum is rounded to a `Float`, which gives 1.3.
  @Test func aMinimumAndItsPaddingAreRoundedOnce() throws {
    let row = RemoteHStack(spacing: 0) { RemoteSpacer(minLength: 1.2).padding(.leading, 0.1) }

    #expect(try spacerMinimum(row) == (1.3, 0))
  }

  /// Too short for a `Float`, it is a minimum of nothing all the same.
  @Test func aMinimumThatRoundsToNothingIsWritten() throws {
    let row = RemoteHStack(spacing: 0) { RemoteSpacer(minLength: 1e-50) }

    #expect(try writtenMinimums(row) == WrittenMinimums(widths: [0], heights: []))
  }

  /// No `WidthIn` minimum can be negative or not finite, so such a minimum is refused rather than
  /// dropped, as a scroll view's initial offset is.
  @Test(arguments: [-Double.leastNonzeroMagnitude, .nan, .infinity, -.infinity])
  func aNegativeOrNonFiniteMinimumIsRejected(minLength: Double) {
    let invalidMinimum = RemoteHStack { RemoteSpacer(minLength: minLength) }

    let error = #expect(throws: RemoteEncodingError.self) { try document(invalidMinimum).encode() }

    guard case .invalidSpacerMinLength? = error else {
      Issue.record("Expected invalidSpacerMinLength, got \(String(describing: error))")
      return
    }
  }

  /// `container` as a document's only view.
  private func document(_ container: some RemoteView, displayScale: Double = 1) -> RemoteDocument {
    RemoteDocument(
      width: Self.documentSide, height: Self.documentSide, displayScale: displayScale
    ) { container }
  }

  /// The least width and height the spacer in the document's only container may take, in
  /// document pixels.
  private func spacerMinimum(_ container: some RemoteView, displayScale: Double = 1) throws
    -> (width: Float, height: Float)
  {
    let spacer = try firstChild(of: container, displayScale: displayScale)
    return (spacer.minimumWidth, spacer.minimumHeight)
  }

  /// The native snapshot of the first component inside the document's only container.
  private func firstChild(of container: some RemoteView, displayScale: Double = 1) throws
    -> NativeSwiftNodeSnapshot
  {
    let session = try NativeSwiftDocumentSession.open(
      data: document(container, displayScale: displayScale).encodedData())
    let root = try #require(children(of: try session.snapshot().root).first)
    return try #require(children(of: root).first)
  }

  /// The minimum widths and heights the document writes, in document pixels.
  private struct WrittenMinimums: Equatable {
    let widths: [Float]
    let heights: [Float]
  }

  /// The `WidthIn` and `HeightIn` minimums `container`'s document writes, in order.
  private func writtenMinimums(_ container: some RemoteView) throws -> WrittenMinimums {
    let operations = try WireDocument.load(from: document(container).encode()).operations
    let widths = operations.compactMap { operation -> Float? in
      guard case .widthInModifierOperation(let width) = operation else { return nil }
      return width.min
    }
    let heights = operations.compactMap { operation -> Float? in
      guard case .heightInModifierOperation(let height) = operation else { return nil }
      return height.min
    }
    return WrittenMinimums(widths: widths, heights: heights)
  }

  /// The density behavior the document's header declares.
  private func densityBehavior(_ container: some RemoteView) throws -> Int {
    let session = try NativeSwiftDocumentSession.open(data: document(container).encodedData())
    return try session.snapshot().densityBehavior
  }

  private func children(of node: NativeSwiftNodeSnapshot) -> [NativeSwiftNodeSnapshot] {
    node.children.flatMap { child in child.kind == .content ? children(of: child) : [child] }
  }
}
