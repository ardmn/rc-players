import Foundation
@_spi(RemoteComposeController) import RcNativePlayerCore
import RcWireOperations
import Testing

@testable import RcCreation

/// A spacer keeps SwiftUI's minimum length along its stack.
@Suite struct RemoteStackSpacingTests {
  /// SwiftUI's `Spacer()` minimum length when `minLength` is `nil`: the system's default spacing
  /// (Apple, `Spacer.init(minLength:)`), 8 points in a rendered `HStack` on iOS 27.2 and macOS 27.
  private static let swiftUISpacerMinLength: Float = 8
  /// An explicit minimum length unlike any SwiftUI default.
  private static let explicitLength: Float = 6
  /// A display scale other than 1, so points and pixels differ.
  private static let retinaDisplayScale = 2.0
  /// AndroidX `widthIn`'s open maximum: `Float.MAX_VALUE` (`WidthInModifier.kt:34` at
  /// eea249910d72).
  private static let androidXOpenMaximum = Float.greatestFiniteMagnitude
  /// An exact frame length below every minimum these tests use, as the SwiftUI probes' 4-pt frame.
  private static let lengthBelowTheMinimum: Float = 4
  /// ``lengthBelowTheMinimum`` as a frame length.
  private static let frameBelowTheMinimum = RemoteFloat(lengthBelowTheMinimum)
  /// A spacer's minimum as SwiftUI's default (`nil`) and as an explicit length.
  private static let minimumLengths: [Double?] = [nil, Double(explicitLength)]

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
    let rowWithZeroMinimum = RemoteHStack { RemoteSpacer(minLength: 0) }

    #expect(try spacerMinimum(rowWithExplicitMinimum) == (Self.explicitLength, 0))
    #expect(try spacerMinimum(rowWithZeroMinimum) == (0, 0))
  }

  @Test func aSpacerMinimumIsWrittenInDocumentPixels() throws {
    let spacer = RemoteZStack { RemoteSpacer(minLength: Double(Self.explicitLength)) }
    let pixels = Self.explicitLength * Float(Self.retinaDisplayScale)

    let minimum = try spacerMinimum(spacer, displayScale: Self.retinaDisplayScale)

    #expect(minimum == (pixels, pixels))
  }

  @Test func aDocumentWithAMinimumDeclaresPixelDensityBehavior() throws {
    let spacer = RemoteZStack { RemoteSpacer() }

    #expect(try densityBehavior(spacer) == Int(HeaderConstants.densityBehaviorPixels))
  }

  @Test func aDocumentWithoutAMinimumKeepsTheDefaultDensityBehavior() throws {
    let noMinimum = RemoteHStack { RemoteSpacer(minLength: 0) }

    #expect(try densityBehavior(noMinimum) == Int(HeaderConstants.densityBehaviorLegacy))
  }

  @Test func aSpacerMinimumLeavesItsMaximumOpenAsAndroidXDoes() throws {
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

    #expect(maxima == [Self.androidXOpenMaximum, Self.androidXOpenMaximum])
  }

  @Test func aSpacerInitializerReferenceTakesNoArguments() throws {
    let makeSpacer: () -> RemoteSpacer = RemoteSpacer.init

    #expect(try spacerMinimum(RemoteHStack { makeSpacer() }) == (Self.swiftUISpacerMinLength, 0))
  }

  @Test func aSpacerOutsideAStackKeepsItsMinimumOnBothAxes() throws {
    let spacer = RemoteZStack { RemoteSpacer() }
    let zStackInRow = RemoteHStack { RemoteZStack { RemoteSpacer() } }
    let bothAxes = WrittenMinimums(
      widths: [Self.swiftUISpacerMinLength], heights: [Self.swiftUISpacerMinLength])

    #expect(try spacerMinimum(spacer) == (Self.swiftUISpacerMinLength, Self.swiftUISpacerMinLength))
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
    let paddedRow = RemoteHStack {
      RemoteIf(RemoteBool(isOn)) { RemoteSpacer() }.padding(1)
    }

    #expect(
      try writtenMinimums(row)
        == .init(widths: [Self.swiftUISpacerMinLength, Self.swiftUISpacerMinLength], heights: []))
    #expect(
      try writtenMinimums(paddedRow) == .init(widths: [Self.swiftUISpacerMinLength], heights: []))
  }

  /// A rounded background draws on boxes around a conditional; SwiftUI applies it to the branch,
  /// and `Spacer().background(_:in:)` in a row is still the row's spacer.
  @Test func aConditionalSpacerOnARoundedBackgroundKeepsItsMinimumOnlyAlongItsStack() throws {
    let isOn = RemoteVariable("isOn", default: false)
    let row = RemoteHStack {
      RemoteIf(RemoteBool(isOn)) { RemoteSpacer() }
        .background(.red, in: .roundedRectangle(cornerRadius: 2))
    }

    #expect(try writtenMinimums(row) == .init(widths: [Self.swiftUISpacerMinLength], heights: []))
  }

  /// SwiftUI's `frame(width:height:)` fixes the size: `HStack { bar; Spacer().frame(width: 4); bar }`
  /// with 10-pt bars is 24 pt wide, with `minLength: 20` too.
  @Test(arguments: minimumLengths)
  func anExactFrameAlongARowReplacesTheMinimum(minLength: Double?) throws {
    let row = RemoteHStack {
      RemoteSpacer(minLength: minLength).frame(width: Self.frameBelowTheMinimum)
    }

    #expect(try writtenMinimums(row) == .init(widths: [], heights: []))
  }

  /// `VStack { bar; Spacer().frame(height: 1); bar }` with 10-pt bars is 21 pt high in SwiftUI,
  /// with `minLength: 20` too.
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

    for row in table {
      let axes = RemoteWriter.spacerMinimumAxes(
        nearestStackAxisIsWidth: row.nearestStackAxisIsWidth, exactFrame: row.exactFrame)

      #expect(axes == row.expected, "\(row)")
    }
  }

  @Test(arguments: [Double.nan, .infinity, -.infinity])
  func aNonFiniteMinimumIsRejected(minLength: Double) {
    let nonFiniteMinimum = RemoteHStack { RemoteSpacer(minLength: minLength) }

    #expect(throws: RemoteEncodingError.nonFiniteValue) { try document(nonFiniteMinimum).encode() }
  }

  /// A `WidthIn` minimum cannot be negative, so a negative one is refused rather than taken as 0.
  @Test func aNegativeMinimumIsRejected() {
    let closestToZero = -Double.leastNonzeroMagnitude
    let negativeMinimum = RemoteHStack { RemoteSpacer(minLength: closestToZero) }

    #expect(throws: RemoteEncodingError.invalidSpacerMinLength(closestToZero)) {
      try document(negativeMinimum).encode()
    }
  }

  /// `container` as a document's only view.
  private func document(_ container: some RemoteView, displayScale: Double = 1) -> RemoteDocument {
    RemoteDocument(width: 200, height: 200, displayScale: displayScale) { container }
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
