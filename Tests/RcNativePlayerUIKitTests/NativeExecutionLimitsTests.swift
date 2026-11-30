import CoreGraphics
import Foundation
import Testing

@testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

@Suite struct NativeExecutionLimitsTests {
  @Test func executionLimits() throws {
    try NativeFrameBudget.validate(.default)
    expect(.invalidLimits) {
      try NativeFrameBudget.validate(
        RemoteComposeNativeExecutionLimits(maximumNodeCount: 0))
    }

    var nodes = NativeFrameBudget()
    let oneNode = RemoteComposeNativeExecutionLimits(maximumNodeCount: 1)
    try nodes.recordNode(depth: 1, limits: oneNode)
    expect(.tooManyNodes(actual: 2, maximum: 1)) {
      try nodes.recordNode(depth: 1, limits: oneNode)
    }

    var nesting = NativeFrameBudget()
    expect(.nestingTooDeep(actual: 3, maximum: 2)) {
      try nesting.recordNode(
        depth: 3, limits: RemoteComposeNativeExecutionLimits(maximumNestingDepth: 2))
    }

    var commands = NativeFrameBudget()
    let commandLimit = RemoteComposeNativeExecutionLimits(
      maximumDrawCommandCount: 1, maximumPathElementCount: 1)
    try commands.recordCommand(pathElementCount: 1, strings: ["ok"], limits: commandLimit)
    expect(.tooManyDrawCommands(actual: 2, maximum: 1)) {
      try commands.recordCommand(pathElementCount: 0, limits: commandLimit)
    }

    var paths = NativeFrameBudget()
    expect(.tooManyPathElements(actual: 2, maximum: 1)) {
      try paths.recordCommand(
        pathElementCount: 2,
        limits: RemoteComposeNativeExecutionLimits(maximumPathElementCount: 1))
    }

    var text = NativeFrameBudget()
    expect(.textTooLong(actual: 4, maximum: 3)) {
      try text.recordCommand(
        pathElementCount: 0, strings: ["éé"],
        limits: RemoteComposeNativeExecutionLimits(maximumTextBytes: 3))
    }
    var repeatedText = NativeFrameBudget()
    try repeatedText.recordStrings(
      ["abc"], limits: RemoteComposeNativeExecutionLimits(maximumTextBytes: 5))
    expect(.textTooLong(actual: 6, maximum: 5)) {
      try repeatedText.recordStrings(
        ["abc"], limits: RemoteComposeNativeExecutionLimits(maximumTextBytes: 5))
    }
    var aggregateText = NativeFrameBudget()
    expect(.frameWorkExceeded(actual: 5, maximum: 4)) {
      try aggregateText.recordCommand(
        pathElementCount: 0, strings: ["text"],
        limits: RemoteComposeNativeExecutionLimits(maximumFrameWork: 4))
    }

    let numbers = NativeFrameBudget()
    expect(.canvasTooLarge(actual: 101, maximum: 100)) {
      try numbers.validateCanvasDimensions(
        [101], limits: RemoteComposeNativeExecutionLimits(maximumCanvasDimension: 100))
    }
    expect(.invalidCanvasDimension(actual: 0)) {
      try numbers.validateDocumentDimensions([0, 100], limits: .default)
    }
    // A non-finite size is an invalid dimension on every path; `nonFiniteValue` is never thrown.
    expect(.invalidCanvasDimension(actual: .infinity)) {
      try numbers.validateCanvasDimensions([.infinity], limits: .default)
    }
    var work = NativeFrameBudget()
    expect(.frameWorkExceeded(actual: 3, maximum: 2)) {
      try work.recordCommand(
        pathElementCount: 2,
        limits: RemoteComposeNativeExecutionLimits(maximumFrameWork: 2))
    }
    var gradients = NativeFrameBudget()
    expect(.frameWorkExceeded(actual: 6, maximum: 5)) {
      try gradients.recordCommand(
        pathElementCount: 0, additionalWork: 5,
        limits: RemoteComposeNativeExecutionLimits(maximumFrameWork: 5))
    }
    var events = NativeFrameBudget()
    try events.recordEvent(strings: ["name"], limits: .default)
    expect(.textTooLong(actual: 8, maximum: 7)) {
      try events.recordEvent(strings: ["text"], limits: RemoteComposeNativeExecutionLimits(
        maximumTextBytes: 7))
    }
    var eventWork = NativeFrameBudget()
    expect(.frameWorkExceeded(actual: 4, maximum: 3)) {
      try eventWork.recordEvent(
        additionalWork: 3, limits: RemoteComposeNativeExecutionLimits(maximumFrameWork: 3))
    }
    var actionWork = NativeFrameBudget()
    try actionWork.recordWork(2, limits: RemoteComposeNativeExecutionLimits(maximumFrameWork: 2))
    expect(.frameWorkExceeded(actual: 3, maximum: 2)) {
      try actionWork.recordWork(
        1, limits: RemoteComposeNativeExecutionLimits(maximumFrameWork: 2))
    }
  }

  // MARK: - Resolved values are normalised, never refused

  /// The coordinate limit the normalisation tests hold values to.
  static let coordinateLimit: CGFloat = 10
  /// The canvas limit the exact-size tests hold sizes to, apart from ``coordinateLimit``.
  static let canvasLimit: CGFloat = 100
  static let limits = RemoteComposeNativeExecutionLimits(
    maximumCanvasDimension: Double(canvasLimit),
    maximumCoordinateMagnitude: Double(coordinateLimit))

  /// A resolved layout float and the coordinate it lays out at: NaN reads 0, as Java's `(int)` cast
  /// in AndroidX reads it, and the rest is held to ±``coordinateLimit``.
  static let layoutCoordinates: [(resolved: Float, laidOut: CGFloat)] = [
    (.nan, 0), (.infinity, coordinateLimit), (-.infinity, -coordinateLimit), (-3, -3),
    (1e9, coordinateLimit), (-Float(coordinateLimit) - 1, -coordinateLimit),
  ]

  @Test func aLayoutCoordinateReadsNaNAsZeroAndIsHeldToTheLimit() {
    for (resolved, laidOut) in Self.layoutCoordinates {
      let coordinate = Self.limits.layoutCoordinate(resolved)

      #expect(coordinate == laidOut, "\(resolved)")
    }
  }

  /// A parent clamps an exact size further, as AndroidX's `BaseModernMeasurePolicy.measure` does;
  /// a NaN size reads 0.
  @Test func anExactSizeIsHeldToTheCanvasLimitAndNaNReadsZero() {
    let exact = NativeSwiftDimensionType.exact

    #expect(Self.limits.layoutDimension(1e9, type: exact) == Self.canvasLimit)
    #expect(Self.limits.layoutDimension(-.infinity, type: exact) == -Self.canvasLimit)
    let withinTheCanvas = Self.canvasLimit / 2
    #expect(Self.limits.layoutDimension(Float(withinTheCanvas), type: exact) == withinTheCanvas)
    #expect(Self.limits.layoutDimension(.nan, type: NativeSwiftDimensionType.exactDp) == 0)
  }

  /// A fill's NaN fraction is a bare `fillMaxWidth()`, so it reaches the layout as NaN.
  @Test func aFillFractionKeepsItsNaN() {
    let fraction = Self.limits.layoutDimension(.nan, type: NativeSwiftDimensionType.fill)

    #expect(fraction.isNaN)
  }

  @Test func aWeightIsHeldToTheCoordinateLimit() {
    let weight = Self.limits.layoutDimension(1e9, type: NativeSwiftDimensionType.weight)

    #expect(weight == Self.coordinateLimit)
  }

  /// A draw coordinate keeps NaN, which some commands carry as "unset", for `isDrawable` to judge.
  @Test func aDrawCoordinateKeepsNaNAndIsHeldToTheLimit() {
    #expect(Self.limits.drawCoordinate(.nan).isNaN)
    #expect(Self.limits.drawCoordinate(.infinity) == Self.coordinateLimit)
    #expect(Self.limits.drawCoordinate(-1e9) == -Self.coordinateLimit)
  }

  // MARK: - What Skia draws

  typealias Draws = NativeTestDrawCommands

  @Test func aFiniteRectIsDrawable() {
    #expect(Self.limits.isDrawable(Draws.rect(0, 0, 5, 5)))
  }

  /// Skia draws nothing for a non-finite shape (`SkCanvas::quickReject`).
  @Test func aRectWithANonFiniteEdgeIsNotDrawable() {
    #expect(!Self.limits.isDrawable(Draws.rect(0, .nan, 5, 5)))
    #expect(!Self.limits.isDrawable(Draws.rect(0, 0, .infinity, 5)))
  }

  /// Only a stroke reads the width: Skia rejects a stroke's infinite bounds, and a fill's are its
  /// shape's.
  @Test func anInfiniteStrokeWidthStopsAStrokeButNotAFill() {
    let fill = Draws.rect(0, 0, 5, 5, strokeWidth: .infinity)
    let stroke = Draws.rect(0, 0, 5, 5, strokeWidth: .infinity, isStroke: true)

    #expect(Self.limits.isDrawable(fill))
    #expect(!Self.limits.isDrawable(stroke))
  }

  @Test func aCommandWithANonFinitePathPointIsNotDrawable() {
    let rect = Draws.rect(0, 0, 5, 5, path: [-.infinity, 0])

    #expect(!Self.limits.isDrawable(rect))
  }

  private func expect(
    _ expected: RemoteComposeNativeLimitError,
    sourceLocation: SourceLocation = #_sourceLocation,
    operation: () throws -> Void
  ) {
    do {
      try operation()
      Issue.record("expected \(expected)", sourceLocation: sourceLocation)
    } catch let error as RemoteComposeNativeLimitError {
      #expect(
        error == expected, "expected \(expected), got \(error)", sourceLocation: sourceLocation)
    } catch {
      Issue.record("unexpected error: \(error)", sourceLocation: sourceLocation)
    }
  }
}
