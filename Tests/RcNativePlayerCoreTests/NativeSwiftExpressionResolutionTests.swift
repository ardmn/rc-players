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

  /// Kotlin's `setNamedValue` is `setFloat`, so the next evaluation replaces a named write too
  /// (AndroidX keeps it; Kotlin is the spec).
  @Test func aNamedWriteToAnExpressionsOutputIsReplacedByTheNextEvaluation() throws {
    let sumID = 43
    let (sumName, left, right, namedWrite): (String, Float, Float, Float) = ("sum", 2, 3, 42)
    let session = try ResolutionTestDocument.dataOnlySession { document in
      document.floatExpression(sumID, [.literal(left), .literal(right), .add])
      document.namedVariable(id: sumID, type: NativeSwiftNamedVariableType.float, name: sumName)
    }
    #expect(try session.probeValues(timeSeconds: 0).floats[sumID] == left + right)

    #expect(session.setFloat(namedWrite, for: sumName))
    let sum = try session.probeValues(timeSeconds: 0).floats[sumID]
    #expect(sum == left + right, "Kotlin 5; Swift \(sum as Any)")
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

  /// The document's data pass writes a later divisor before the first frame, so that frame divides
  /// by it: AndroidX `CoreDocument.applyOperations`, CoreDocument.java:1596-1621 at eea249910d72.
  @Test func aDivisionByALaterExpressionReadsTheDataPassValueOnTheFirstFrame() throws {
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
    let expected = (0..<passes).map { pass in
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
    #expect(
      values.integers[Self.cycleIntegerID] == 1 && values.floats[Self.cycleFloatID] == 2,
      "\(values.integers[Self.cycleIntegerID] as Any)")
    #expect(values.floats[System.year] == Float(ReferenceEpochUTC.year))
  }

  /// A host write no walk reads (the pinned first paint, visibility animations off) leaves the
  /// resolution fresh: a conformance read at the resolved instant still does not move the cycle.
  @Test func aWriteNoWalkReadsKeepsTheResolvedInstant() throws {
    let anyProbedID = 1
    let anyFirstPaintSeconds: TimeInterval = -1
    for write in [
      { $0.setFirstPaintTime(anyFirstPaintSeconds) },
      { $0.setVisibilityAnimationsEnabled(false) },
    ] as [(NativeSwiftDocumentSession) -> Void] {
      let session = try NativeSwiftDocumentSession.open(
        data: NativeSwiftValueOrderTests.cycleDocument(), toleratingRootlessData: true)
      let resolved = try session.probeValues(timeSeconds: 0)

      write(session)
      _ = try session.probeMatrix(id: anyProbedID, timeSeconds: 0)

      #expect(session.currentValues().integers == resolved.integers)
    }
  }

  /// A self-counting float beside a particle loop, which a particle query advances.
  private static let countingID = 60
  /// The particle system the queries advance.
  private static let queriedSystemID = 61
  /// The particle variable the root draws.
  private static let particleValueID = 62
  private static let countingBesideParticlesDocument = ResolutionTestDocument.data { document in
    document.floatExpression(countingID, [.variable(countingID), .literal(1), .add])
    document.particles(queriedSystemID, variableID: particleValueID, initially: [.literal(0)])
    document.particleLoop(queriedSystemID, restart: [.literal(0)], update: [.literal(1)])
    document.root { $0.drawRect(widthFrom: particleValueID) }
  }

  /// A particle query, of one system or all, resolves its instant once: a second query at it
  /// moves no count on.
  @Test func aSecondParticleQueryAtTheResolvedInstantDoesNotMoveTheDocumentOn() throws {
    let anyQuerySeconds: TimeInterval = 1
    for query in [
      { _ = try $0.particleSnapshot(id: Self.queriedSystemID, timeSeconds: anyQuerySeconds) },
      { _ = try $0.particleSnapshots(timeSeconds: anyQuerySeconds) },
    ] as [(NativeSwiftDocumentSession) throws -> Void] {
      let session = try NativeSwiftDocumentSession.open(data: Self.countingBesideParticlesDocument)
      try query(session)
      let counted = session.currentValues().floats[Self.countingID]

      try query(session)

      #expect(session.currentValues().floats[Self.countingID] == counted)
    }
  }

  /// The host-named float beside the count and the particles, at the next free id.
  private static let (namedInputID, namedInputName) = (particleValueID + 1, "USER:x")
  private static let (namedInputAtLoad, namedInputMoved): (Float, Float) = (1, 2)
  private static let countingWithANamedInputDocument = ResolutionTestDocument.data { document in
    document.floatConstant(namedInputID, namedInputAtLoad)
    document.namedVariable(
      id: namedInputID, type: NativeSwiftNamedVariableType.float, name: namedInputName)
    document.floatExpression(countingID, [.variable(countingID), .literal(1), .add])
    document.particles(queriedSystemID, variableID: particleValueID, initially: [.literal(0)])
    document.particleLoop(queriedSystemID, restart: [.literal(0)], update: [.literal(1)])
    document.root { $0.drawRect(widthFrom: particleValueID) }
  }

  /// Host writes that end where they began change nothing (decision D): a particle query at the
  /// resolved instant after them moves no count on. The named value starts host-written, since a
  /// host value and the document's equal constant are different states.
  @Test func writesThatEndWhereTheyBeganKeepTheResolvedInstant() throws {
    let anyQuerySeconds: TimeInterval = 1
    let hostWritesTheInput: (NativeSwiftDocumentSession) -> Void = {
      _ = $0.setFloat(Self.namedInputAtLoad, for: Self.namedInputName)
    }
    for (setUp, writeAndWriteBack) in [
      (
        { _ in },
        {
          $0.setRequestedTheme(NativeSwiftTheme.dark)
          $0.setRequestedTheme(NativeSwiftTheme.unspecified)
        }
      ),
      (
        hostWritesTheInput,
        {
          _ = $0.setFloat(Self.namedInputMoved, for: Self.namedInputName)
          _ = $0.setFloat(Self.namedInputAtLoad, for: Self.namedInputName)
        }
      ),
    ] as [((NativeSwiftDocumentSession) -> Void, (NativeSwiftDocumentSession) -> Void)] {
      let session = try NativeSwiftDocumentSession.open(data: Self.countingWithANamedInputDocument)
      setUp(session)
      _ = try session.particleSnapshots(timeSeconds: anyQuerySeconds)
      let counted = session.currentValues().floats[Self.countingID]

      writeAndWriteBack(session)
      _ = try session.particleSnapshots(timeSeconds: anyQuerySeconds)

      #expect(session.currentValues().floats[Self.countingID] == counted)
    }
  }

  /// A host write that leaves another value at the resolved instant resolves again.
  @Test func aWriteThatMovesAValueResolvesTheInstantAgain() throws {
    let anyQuerySeconds: TimeInterval = 1
    let session = try NativeSwiftDocumentSession.open(data: Self.countingWithANamedInputDocument)
    _ = try session.particleSnapshots(timeSeconds: anyQuerySeconds)
    let counted = try #require(session.currentValues().floats[Self.countingID])

    _ = session.setFloat(Self.namedInputMoved, for: Self.namedInputName)
    _ = try session.particleSnapshots(timeSeconds: anyQuerySeconds)

    #expect(session.currentValues().floats[Self.countingID] == counted + 1)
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
