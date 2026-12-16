import Foundation
import Testing

@testable @_spi(Conformance) @_spi(RemoteComposeController) import RcNativePlayerCore

/// Kotlin and AndroidX expression-evaluator, memo and probe tests ported to the one-pass session.
@Suite struct NativeSwiftExpressionResolutionTests {
  private typealias System = NativeSwiftSystemVariables

  /// AndroidX `IntegerExpressionEvaluatorTest.divisionByZero_doesNotThrow`: 5 / 0 and 5 % 0 are 0.
  @Test func integerDivisionByZeroIsZero() throws {
    let (quotientID, remainderID) = (60, 61)
    let dividend = 5
    let values = try ResolutionTestDocument.dataOnlySession { document in
      for (outputID, operation) in [
        (quotientID, NativeSwiftIntegerOperator.div), (remainderID, NativeSwiftIntegerOperator.mod),
      ] {
        document.integerExpression(
          outputID, [.literal(dividend), .literal(0), .operation(operation)])
      }
    }.probeValues(timeSeconds: 0)

    #expect(
      values.integers[quotientID] == 0 && values.integers[remainderID] == 0,
      "\(values.integers[quotientID] as Any) \(values.integers[remainderID] as Any)")
  }

  // MARK: - RcExpressionMemoTest

  /// F43 = [42] * 2 over the float constant F42 = 3.
  private static let (inputID, doubledID) = (42, 43)
  private static let initialInput: Float = 3

  private static func doubledInputSession() throws -> NativeSwiftDocumentSession {
    try ResolutionTestDocument.dataOnlySession { document in
      document.floatConstant(inputID, initialInput)
      document.floatExpression(doubledID, [.variable(inputID), .literal(2), .multiply])
    }
  }

  /// `RcExpressionMemoTest.anInputThatMovedIsEvaluatedAgain`: F43 = [42] * 2 follows a host
  /// write to 42.
  @Test func anExpressionFollowsAnInputThatMoved() throws {
    let movedInput: Float = 5
    let session = try Self.doubledInputSession()
    #expect(try session.probeValues(timeSeconds: 0).floats[Self.doubledID] == Self.initialInput * 2)

    #expect(session.setFloat(movedInput, forID: Self.inputID))
    #expect(try session.probeValues(timeSeconds: 0).floats[Self.doubledID] == movedInput * 2)
  }

  /// `RcExpressionMemoTest.aWriteToTheOutputIsReplacedByTheNextEvaluationAsBefore`: a host write
  /// to F43 = [42] * 2 lasts until the expression runs again, which gives 6.
  @Test func aWriteToAnExpressionsOutputIsReplacedByTheNextEvaluation() throws {
    let session = try Self.doubledInputSession()
    _ = try session.probeValues(timeSeconds: 0)

    #expect(session.setFloat(1, forID: Self.doubledID))
    let doubled = try session.probeValues(timeSeconds: 0).floats[Self.doubledID]
    #expect(doubled == Self.initialInput * 2, "Kotlin 6; Swift \(doubled as Any)")
  }

  /// Kotlin `RcExpressionMemoTest.aNamedFloatOnlyPinsWhenItChangesAndClearingRestoresTheExpression`.
  @Test func aNamedFloatOnlyPinsWhenItChangesAndClearingRestoresTheExpression() throws {
    let name = "doubled"
    let inputID = Self.inputID
    let outputID = Self.doubledID
    let initialInput = Self.initialInput
    let movedInput: Float = 5
    let hostOutput: Float = 22
    let session = try ResolutionTestDocument.dataOnlySession { document in
      document.floatConstant(inputID, initialInput)
      document.floatExpression(outputID, [.variable(inputID), .literal(2), .multiply])
      document.namedVariable(id: outputID, type: NativeSwiftNamedVariableType.float, name: name)
    }

    // Opening computed the output, as AndroidX's load pass does.
    #expect(session.setFloat(initialInput * 2, for: name))
    #expect(try session.probeValues(timeSeconds: 0).floats[outputID] == initialInput * 2)
    #expect(session.setFloat(initialInput * 2, for: name))
    #expect(session.setFloat(movedInput, forID: inputID))
    #expect(try session.probeValues(timeSeconds: 0).floats[outputID] == movedInput * 2)

    #expect(session.setFloat(hostOutput, for: name))
    #expect(session.setFloat(hostOutput, for: name))
    #expect(session.setFloat(initialInput, forID: inputID))
    #expect(try session.probeValues(timeSeconds: 0).floats[outputID] == hostOutput)

    #expect(session.clearNamedValue(name))
    #expect(try session.probeValues(timeSeconds: 0).floats[outputID] == initialInput * 2)

    #expect(session.setFloat(hostOutput, for: name))
    #expect(session.setFloat(hostOutput, forID: outputID))
    #expect(try session.probeValues(timeSeconds: 0).floats[outputID] == initialInput * 2)
  }

  // MARK: - RcFloatExpressionEvaluatorRobustnessTest

  /// `RcFloatExpressionEvaluatorRobustnessTest.anOperatorWithTooFewOperandsReadsZero`.
  @Test func anOperatorWithTooFewOperandsReadsZero() throws {
    let resultID = 50
    let result = Result {
      try ResolutionTestDocument.dataOnlySession { document in
        document.floatExpression(resultID, [.add])
      }.probeValues(timeSeconds: 0)
    }

    try withKnownIssue(
      "an expression with too few operands refuses the document (as AndroidX does)"
    ) {
      let resolved = try result.get().floats[resultID]
      #expect(resolved == 0, "\(resolved as Any)")
    } matching: {
      ResolutionTestDocument.isRefusal($0, "stack underflow")
    }
  }

  /// `RcFloatExpressionEvaluatorRobustnessTest.anEmptyExpressionReadsZero`.
  @Test func anEmptyExpressionReadsZero() throws {
    let resultID = 51
    let result = Result {
      try ResolutionTestDocument.dataOnlySession { document in
        document.floatExpression(resultID, [])
      }.probeValues(timeSeconds: 0)
    }

    try withKnownIssue("an expression with no words refuses the document") {
      let resolved = try result.get().floats[resultID]
      #expect(resolved == 0, "\(resolved as Any)")
    } matching: {
      ResolutionTestDocument.isRefusal($0, "Invalid float expression result")
    }
  }

  /// `RcFloatExpressionEvaluatorRobustnessTest.aLongExpressionDoesNotOverflowTheStack`: 200 ones
  /// and 199 additions give 200.
  @Test func aLongExpressionResolves() throws {
    let resultID = 52
    let ones = 200
    let words =
      [FloatWord](repeating: .literal(1), count: ones)
      + [FloatWord](repeating: .add, count: ones - 1)
    let result = Result {
      try ResolutionTestDocument.dataOnlySession { document in
        document.floatExpression(resultID, words)
      }.probeValues(timeSeconds: 0)
    }

    try withKnownIssue(
      "the evaluator's stack stops at AndroidX's 128 entries; Kotlin's has no limit"
    ) {
      let values = try result.get()
      #expect(values.floats[resultID] == Float(ones), "\(values.floats[resultID] as Any)")
    } matching: {
      ResolutionTestDocument.isRefusal($0, "stack overflow")
    }
  }

  /// A division by a later step's output is not finite on the first pass, so the first resolution
  /// runs the steps again rather than refusing the document.
  @Test func aDivisionByALaterExpressionResolvesOnTheFirstFrame() throws {
    let (quotientID, divisorID) = (50, 51)
    let dividend: Float = 10
    let session = try ResolutionTestDocument.session { document in
      document.floatExpression(quotientID, [.literal(dividend), .variable(divisorID), .divide])
      document.floatExpression(divisorID, [.literal(1), .literal(1), .add])
      document.root { $0.drawRect(widthFrom: quotientID) }
    }

    let widths = try session.snapshot(timeSeconds: 0).drawnWidths
    #expect(widths == [dividend / 2], "\(widths)")
  }

  // MARK: - Transitions of the live store

  /// `NativeSwiftValueOrderTests.cycleDocument`'s I60 = [70] + 1 and F70 = [60] + 1.
  private static let (cycleIntegerID, cycleFloatID) = (60, 70)

  /// `RcValueOrderReferenceTest.aCycleThroughBothViewsAdvancesOncePerPass`: each resolution
  /// starts from what the last one left.
  @Test func aCycleMovesOnByOnePassPerResolution() throws {
    let passes = 3
    let unresolved = -1
    let session = try NativeSwiftDocumentSession.open(
      data: NativeSwiftValueOrderTests.cycleDocument(), toleratingRootlessData: true)

    let resolved = try (0..<passes).map { _ in try session.probeValues(timeSeconds: 0) }
    let integerAndFloatPerPass = resolved.map {
      [
        $0.integers[Self.cycleIntegerID] ?? unresolved,
        Int($0.floats[Self.cycleFloatID] ?? Float(unresolved)),
      ]
    }
    // Opening is the first pass, as AndroidX's load pass (CoreDocument.java:1666).
    let expected = (1...passes).map { pass in
      let integer = 2 * pass + 1
      return [integer, integer + 1]
    }
    #expect(integerAndFloatPerPass == expected, "\(integerAndFloatPerPass)")
  }

  /// A conformance read at the last resolved instant reads what it left: the cycle and calendar
  /// stay.
  @Test func aConformanceReadAtTheResolvedInstantDoesNotMoveTheDocumentOn() throws {
    let anyProbedID = 1
    let session = try NativeSwiftDocumentSession.open(
      data: NativeSwiftValueOrderTests.cycleDocument(), toleratingRootlessData: true)
    let clock = NativeSwiftWallClock(epochMillis: KotlinReference.epochMillis)
    _ = try session.probeValues(timeSeconds: 0, wallClock: clock)

    _ = try session.probeMatrix(id: anyProbedID, timeSeconds: 0)
    _ = try session.probeFloatList(id: anyProbedID, dynamic: true, timeSeconds: 0)
    let values = session.currentValues()
    // Opening and the probe are two passes.
    #expect(
      values.integers[Self.cycleIntegerID] == 3 && values.floats[Self.cycleFloatID] == 4,
      "\(values.integers[Self.cycleIntegerID] as Any)")
    #expect(values.floats[System.year] == Float(ReferenceEpochUTC.year))
  }

  /// A probe after a host write at an already resolved instant resolves again and reads the write.
  @Test func aProbeAfterAHostWriteAtTheSameInstantReadsTheWrite() throws {
    let (inputID, doubledID, listID) = (60, 61, 14)
    let (inputName, writtenInput): (String, Float) = ("USER:x", 5)
    let session = try ResolutionTestDocument.session { document in
      document.floatConstant(inputID, 1)
      document.namedVariable(id: inputID, type: NativeSwiftNamedVariableType.float, name: inputName)
      document.floatExpression(doubledID, [.variable(inputID), .literal(2), .multiply])
      document.floatList(listID, [.variable(doubledID)])
      document.root { _ in }
    }
    _ = try session.snapshot(timeSeconds: 1)
    #expect(try session.probeFloatList(id: listID, dynamic: false, timeSeconds: 1) == [2])

    #expect(session.setFloat(writtenInput, for: inputName))
    let list = try session.probeFloatList(id: listID, dynamic: false, timeSeconds: 1)
    #expect(list == [writtenInput * 2])
  }

  /// A shadowed integer expression over TIME_IN_SEC still runs as its own step, so the document
  /// asks for a wall-clock refresh.
  @Test func aShadowedIntegerExpressionOverTheClockKeepsTheDocumentLive() throws {
    let (clockedID, scaledID) = (60, 70)
    let (scale, shadowingConstant): (Float, Int) = (10, 5)
    /// Any wall clock.
    let anyEpochMillis: Int64 = 1_780_000_000_000
    let session = try ResolutionTestDocument.session { document in
      document.integerExpression(clockedID, [.variable(System.timeInSeconds), .literal(0), .add])
      document.floatExpression(scaledID, [.variable(clockedID), .literal(scale), .multiply])
      document.integerExpression(clockedID, [.literal(shadowingConstant)])
      document.root { _ in }
    }

    let snapshot = try session.snapshot(
      timeSeconds: 0, wallClock: NativeSwiftWallClock(epochMillis: anyEpochMillis))
    #expect(snapshot.needsWallClockRefresh)
  }
}
