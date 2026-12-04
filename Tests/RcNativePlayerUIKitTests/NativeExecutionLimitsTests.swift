import Foundation
import Testing

@testable import RcNativePlayerUIKit

@Suite struct NativeExecutionLimitsTests {
  @Test func anInBudgetFrameNeverCallsTheOverageHandler() throws {
    let strategy = RemoteComposeNativeExecutionStrategy(
      limits: .init(maximumTextBytes: 5, maximumFrameWork: 7)
    ) { excess in
      Issue.record("unexpected decision for \(excess)")
      return false
    }
    var budget = NativeFrameBudget()

    try budget.recordNode(depth: 1, strategy: strategy)
    try budget.recordCommand(pathElementCount: 0, strings: [nil, "hello"], strategy: strategy)

    #expect(budget.textBytes == 5)
    #expect(budget.work == 7)
  }

  @Test func customStrategyCanPermitOnlyTextExcess() throws {
    var budget = NativeFrameBudget()
    let limits = RemoteComposeNativeExecutionLimits(maximumTextBytes: 4, maximumFrameWork: 5)
    let strategy = RemoteComposeNativeExecutionStrategy(limits: limits) { excess in
      excess == .textBytes(actual: 5, maximum: 4)
    }

    try budget.recordStrings(["hello"], strategy: strategy)
    expect(.frameWorkExceeded(actual: 6, maximum: 5)) {
      try budget.recordWork(1, strategy: strategy)
    }
  }

  @Test func trustedPermitsBothOveragesButStillRejectsExcessiveNesting() throws {
    var budget = NativeFrameBudget()
    let limits = RemoteComposeNativeExecutionLimits(
      maximumNestingDepth: 1, maximumTextBytes: 4, maximumFrameWork: 5)

    try budget.recordCommand(
      pathElementCount: 0, strings: ["hello"], strategy: .trusted(limits: limits))
    expect(.nestingTooDeep(actual: 2, maximum: 1)) {
      try budget.recordNode(depth: 2, strategy: .trusted(limits: limits))
    }
  }

  @Test func aNewFrameChargesTheHostStringAgainAndStartsWithFreshWork() throws {
    let limits = RemoteComposeNativeExecutionLimits(maximumTextBytes: 3, maximumFrameWork: 5)
    let hostString = "abc"
    var first = NativeFrameBudget(hostStrings: [hostString])
    var second = NativeFrameBudget(hostStrings: [hostString])

    try first.recordStrings([hostString], strategy: .init(limits: limits))
    expect(.frameWorkExceeded(actual: 6, maximum: 5)) {
      try first.recordStrings([hostString], strategy: .init(limits: limits))
    }
    try second.recordStrings([hostString], strategy: .init(limits: limits))
    expect(.textTooLong(actual: 4, maximum: 3)) {
      try second.recordStrings(["d"], strategy: .init(limits: limits))
    }
  }

  @Test func anEventUsesTheBudgetOfItsFrame() throws {
    var budget = NativeFrameBudget()
    let limits = RemoteComposeNativeExecutionLimits(maximumTextBytes: 4)
    let strategy = RemoteComposeNativeExecutionStrategy(limits: limits) { excess in
      excess == .textBytes(actual: 5, maximum: 4)
    }

    try budget.recordStrings(["abc"], strategy: strategy)
    try budget.recordEvent(strings: ["de"], strategy: strategy)

    #expect(budget.textBytes == 5)
  }

  @Test func executionLimits() throws {
    try RemoteComposeNativeExecutionStrategy().validateLimits()
    expect(.invalidLimits) {
      try RemoteComposeNativeExecutionStrategy(limits: .init(maximumNodeCount: 0)).validateLimits()
    }

    var nodes = NativeFrameBudget()
    let oneNode = RemoteComposeNativeExecutionLimits(maximumNodeCount: 1)
    try nodes.recordNode(depth: 1, strategy: .init(limits: oneNode))
    expect(.tooManyNodes(actual: 2, maximum: 1)) {
      try nodes.recordNode(depth: 1, strategy: .init(limits: oneNode))
    }

    var nesting = NativeFrameBudget()
    expect(.nestingTooDeep(actual: 3, maximum: 2)) {
      try nesting.recordNode(
        depth: 3, strategy: .init(limits: RemoteComposeNativeExecutionLimits(maximumNestingDepth: 2)))
    }

    var commands = NativeFrameBudget()
    let commandLimit = RemoteComposeNativeExecutionLimits(
      maximumDrawCommandCount: 1, maximumPathElementCount: 1)
    try commands.recordCommand(pathElementCount: 1, strings: ["ok"], strategy: .init(limits: commandLimit))
    expect(.tooManyDrawCommands(actual: 2, maximum: 1)) {
      try commands.recordCommand(pathElementCount: 0, strategy: .init(limits: commandLimit))
    }

    var paths = NativeFrameBudget()
    expect(.tooManyPathElements(actual: 2, maximum: 1)) {
      try paths.recordCommand(
        pathElementCount: 2, strategy: .init(limits: RemoteComposeNativeExecutionLimits(maximumPathElementCount: 1)))
    }

    var text = NativeFrameBudget()
    expect(.textTooLong(actual: 4, maximum: 3)) {
      try text.recordCommand(
        pathElementCount: 0, strings: ["éé"], strategy: .init(limits: RemoteComposeNativeExecutionLimits(maximumTextBytes: 3)))
    }
    var repeatedText = NativeFrameBudget()
    try repeatedText.recordStrings(
      ["abc"], strategy: .init(limits: RemoteComposeNativeExecutionLimits(maximumTextBytes: 5)))
    expect(.textTooLong(actual: 6, maximum: 5)) {
      try repeatedText.recordStrings(
        ["abc"], strategy: .init(limits: RemoteComposeNativeExecutionLimits(maximumTextBytes: 5)))
    }
    var aggregateText = NativeFrameBudget()
    expect(.frameWorkExceeded(actual: 5, maximum: 4)) {
      try aggregateText.recordCommand(
        pathElementCount: 0, strings: ["text"], strategy: .init(limits: RemoteComposeNativeExecutionLimits(maximumFrameWork: 4)))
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
    expect(.canvasTooLarge(actual: 101, maximum: 100)) {
      try numbers.validateCanvasDimensions(
        [101], limits: RemoteComposeNativeExecutionLimits(maximumCanvasDimension: 100))
    }
    expect(.invalidCanvasDimension(actual: 0)) {
      let positiveHeight = 100.0
      try numbers.validateDocumentDimensions([0, positiveHeight], limits: .init())
    }
    expect(.invalidGradientStop(componentID: 9, actual: -0.1)) {
      try numbers.validateGradientStops([-0.1, 1], componentID: 9)
    }
    let strictCoordinates = RemoteComposeNativeExecutionLimits(maximumCoordinateMagnitude: 0.5)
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
        pathElementCount: 2, strategy: .init(limits: RemoteComposeNativeExecutionLimits(maximumFrameWork: 2)))
    }
    var gradients = NativeFrameBudget()
    expect(.frameWorkExceeded(actual: 6, maximum: 5)) {
      try gradients.recordCommand(
        pathElementCount: 0, additionalWork: 5, strategy: .init(limits: RemoteComposeNativeExecutionLimits(maximumFrameWork: 5)))
    }
    var events = NativeFrameBudget()
    try events.recordEvent(strings: ["name"], strategy: .init())
    expect(.textTooLong(actual: 8, maximum: 7)) {
      try events.recordEvent(strings: ["text"], strategy: .init(limits: RemoteComposeNativeExecutionLimits(
        maximumTextBytes: 7)))
    }
    var eventWork = NativeFrameBudget()
    expect(.frameWorkExceeded(actual: 4, maximum: 3)) {
      try eventWork.recordEvent(
        additionalWork: 3, strategy: .init(limits: RemoteComposeNativeExecutionLimits(maximumFrameWork: 3)))
    }
    var actionWork = NativeFrameBudget()
    try actionWork.recordWork(2, strategy: .init(limits: RemoteComposeNativeExecutionLimits(maximumFrameWork: 2)))
    expect(.frameWorkExceeded(actual: 3, maximum: 2)) {
      try actionWork.recordWork(
        1, strategy: .init(limits: RemoteComposeNativeExecutionLimits(maximumFrameWork: 2)))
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
