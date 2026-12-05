import Foundation
import Testing

@testable import RcNativePlayerUIKit

@Suite struct NativeExecutionLimitsTests {
  @Test func limitsAreValidatedWhenConstructed() throws {
    let standard = RemoteComposeNativeExecutionLimits()
    let customTextBytes = standard.maximumTextBytes / 2
    let configured = try RemoteComposeNativeExecutionLimits(maximumTextBytes: customTextBytes)
    #expect(configured.maximumTextBytes == customTextBytes)
    #expect(configured.maximumDocumentBytes == standard.maximumDocumentBytes)
    #expect(configured.maximumFrameWork == standard.maximumFrameWork)

    typealias Limits = RemoteComposeNativeExecutionLimits
    let invalid: [() throws -> Limits] = [
      { try Limits(maximumDocumentBytes: 0) },
      { try Limits(maximumNodeCount: 0) },
      { try Limits(maximumNestingDepth: 0) },
      { try Limits(maximumDrawCommandCount: 0) },
      { try Limits(maximumPathElementCount: 0) },
      { try Limits(maximumTextBytes: 0) },
      { try Limits(maximumCanvasDimension: .infinity) },
      { try Limits(maximumCanvasDimension: 0) },
      { try Limits(maximumCoordinateMagnitude: .nan) },
      { try Limits(maximumCoordinateMagnitude: -1) },
      { try Limits(maximumFrameWork: 0) },
    ]
    for makeLimits in invalid {
      expect(.invalidLimits) { _ = try makeLimits() }
    }
  }

  @Test func copyReplacesOnlySpecifiedThresholds() throws {
    let expected = try RemoteComposeNativeExecutionLimits(
      maximumDocumentBytes: 1, maximumNodeCount: 2, maximumNestingDepth: 3,
      maximumDrawCommandCount: 4, maximumPathElementCount: 5, maximumTextBytes: 6,
      maximumCanvasDimension: 7, maximumCoordinateMagnitude: 8, maximumFrameWork: 9)
    let configured = try RemoteComposeNativeExecutionLimits().copy(
      maximumDocumentBytes: 1, maximumNodeCount: 2, maximumNestingDepth: 3,
      maximumDrawCommandCount: 4, maximumPathElementCount: 5, maximumTextBytes: 6,
      maximumCanvasDimension: 7, maximumCoordinateMagnitude: 8, maximumFrameWork: 9)
    #expect(configured == expected)
    #expect(try configured.copy() == configured)

    let updated = try configured.copy(maximumTextBytes: 8, maximumFrameWork: 5)
    #expect(updated.maximumTextBytes == 8)
    #expect(updated.maximumFrameWork == 5)
    let restored = try updated.copy(
      maximumTextBytes: expected.maximumTextBytes, maximumFrameWork: expected.maximumFrameWork)
    #expect(restored == expected)
    #expect(configured == expected)
  }

  @Test func copyRejectsInvalidThresholds() {
    let limits = RemoteComposeNativeExecutionLimits()
    expect(.invalidLimits) { _ = try limits.copy(maximumTextBytes: 0) }
    expect(.invalidLimits) { _ = try limits.copy(maximumCanvasDimension: .infinity) }
  }

  @Test func aNewFrameChargesTheHostStringAgainAndStartsWithFreshWork() throws {
    let limits = try RemoteComposeNativeExecutionLimits(maximumTextBytes: 3, maximumFrameWork: 5)
    let hostString = "abc"
    var first = NativeFrameBudget(hostStrings: [hostString])
    var second = NativeFrameBudget(hostStrings: [hostString])
    try first.recordStrings([hostString], limits: limits)
    expect(.frameWorkExceeded(actual: 6, maximum: 5)) {
      try first.recordStrings([hostString], limits: limits)
    }
    try second.recordStrings([hostString], limits: limits)
    expect(.textTooLong(actual: 4, maximum: 3)) {
      try second.recordStrings(["d"], limits: limits)
    }
  }

  @Test func executionLimits() throws {
    var nodes = NativeFrameBudget()
    let oneNode = try RemoteComposeNativeExecutionLimits(maximumNodeCount: 1)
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
    let commandLimit = try RemoteComposeNativeExecutionLimits(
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
    expect(.nonFiniteValue(componentID: 42, field: "path")) {
      try numbers.validateNumbers(
        [.nan], componentID: 42, field: "path", limits: .init())
    }
    expect(
      .coordinateTooLarge(
        componentID: 7, field: "draw", actual: 11, maximum: 10)
    ) {
      try numbers.validateNumbers(
        [11], componentID: 7, field: "draw",
        limits: RemoteComposeNativeExecutionLimits(maximumCoordinateMagnitude: 10))
    }
    try numbers.validateFinite(
      [400], componentID: 7, field: "paint")
    let smallCanvasDimension: Double = 100
    expect(.canvasTooLarge(actual: smallCanvasDimension + 1, maximum: smallCanvasDimension)) {
      try numbers.validateCanvasDimensions(
        [smallCanvasDimension + 1],
        limits: RemoteComposeNativeExecutionLimits(maximumCanvasDimension: smallCanvasDimension))
    }
    expect(.invalidCanvasDimension(actual: 0)) {
      try numbers.validateDocumentDimensions([0, smallCanvasDimension], limits: .init())
    }
    expect(.invalidGradientStop(componentID: 9, actual: -0.1)) {
      try numbers.validateGradientStops([-0.1, 1], componentID: 9)
    }
    let strictCoordinates = try RemoteComposeNativeExecutionLimits(maximumCoordinateMagnitude: 0.5)
    try numbers.validateLayoutDimension(
      value: 1, type: 1, componentID: 9, field: "width", limits: strictCoordinates)
    try numbers.validateLayoutDimension(
      value: 2, type: 3, componentID: 9, field: "width", limits: strictCoordinates)
    expect(.coordinateTooLarge(componentID: 9, field: "width", actual: 1, maximum: 0.5)) {
      try numbers.validateLayoutDimension(
        value: 1, type: 0, componentID: 9, field: "width", limits: strictCoordinates)
    }
    expect(.invalidDimensionValue(componentID: 9, field: "width", actual: -1)) {
      try numbers.validateLayoutDimension(
        value: -1, type: 1, componentID: 9, field: "width", limits: .init())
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
    try events.recordEvent(strings: ["name"], limits: .init())
    expect(.textTooLong(actual: 8, maximum: 7)) {
      try events.recordEvent(
        strings: ["text"],
        limits: RemoteComposeNativeExecutionLimits(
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
