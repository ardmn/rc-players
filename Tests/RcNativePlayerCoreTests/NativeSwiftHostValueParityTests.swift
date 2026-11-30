import Foundation
import Testing

@testable @_spi(Conformance) @_spi(RemoteComposeController) import RcNativePlayerCore

/// Every float operator and `TextFromFloat` over NaN, infinities and signed zeros, against
/// `Fixtures/host-value-parity.tsv`, which the Kotlin `AndroidxHostValueParityTest` writes from
/// AndroidX itself. Rows where AndroidX throws hold the Kotlin player's value, marked `k`.
@Suite struct NativeSwiftHostValueParityTests {
  private typealias Op = NativeSwiftWireOpcode
  /// AndroidX has more float operators than this; a fixture with fewer rows was cut short.
  static let minimumOperatorRows = 70
  /// The fixture formats more values than this; fewer rows means it was cut short.
  static let minimumTextRows = 100
  /// The ids the operator test loads its three operands into.
  static let operandIDs = 1...3
  /// AnimatedFloatExpression.java:239-245 leaves these operator codes unnamed.
  static let unnamedOperators = (first: 68, second: 69)
  /// The text `RemoteComposeStateTest.testBoundsChecking` writes.
  static let boundsText = "test"
  /// The host name every state-data bounds document declares, whatever its type.
  static let boundsName = "USER:bounds"
  /// The first id past `Limits.MAX_STATE_DATA`, and the last id below it.
  static let firstIDPastStateData = NativeSwiftStateData.maxStateData
  static let lastStateDataID = NativeSwiftStateData.maxStateData - 1
  /// The first id AndroidX's writer gives a float list, `NanMap.START_ARRAY`:
  /// https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-core/src/main/java/androidx/compose/remote/core/operations/utilities/NanMap.java#L103
  static let nanMapStartArray = NativeSwiftIDRegion.array + nanMapStartVariableID
  /// `NanMap.START_VARIABLE_ID` (NanMap.java:101 at 66ea9cc4): the first id in a region.
  static let nanMapStartVariableID = 42

  /// The fixture's operators this player refuses over three operands, so a document using one
  /// fails to open rather than draw a value unlike AndroidX's.
  static let unimplementedOperators: [Int: String] = [
    NativeSwiftFloatOperator.arrayDeref: "A_DEREF: a missing list is refused, AndroidX reads 0",
    NativeSwiftFloatOperator.arraySpline: "A_SPLINE: no spline evaluator",
    NativeSwiftFloatOperator.randSeed: "RAND_SEED: AndroidX's seeded java.util.Random",
    NativeSwiftFloatOperator.noiseFrom: "NOISE_FROM: AndroidX's noise table",
    NativeSwiftFloatOperator.dup: "DUP",
    NativeSwiftFloatOperator.nop: "NOP",
    NativeSwiftFloatOperator.storeR0: "STORE_R0: no registers",
    NativeSwiftFloatOperator.storeR1: "STORE_R1: no registers",
    NativeSwiftFloatOperator.storeR2: "STORE_R2: no registers",
    NativeSwiftFloatOperator.storeR3: "STORE_R3: no registers",
    NativeSwiftFloatOperator.loadR0: "LOAD_R0: no registers",
    NativeSwiftFloatOperator.loadR1: "LOAD_R1: no registers",
    NativeSwiftFloatOperator.loadR2: "LOAD_R2: no registers",
    NativeSwiftFloatOperator.loadR3: "LOAD_R3: no registers",
    NativeSwiftFloatOperator.cmd1: "CMD1: only inside a particle loop, rewritten before evaluation",
    NativeSwiftFloatOperator.cmd2: "CMD2: only inside a particle loop, rewritten before evaluation",
    NativeSwiftFloatOperator.cmd3: "CMD3",
    NativeSwiftFloatOperator.cmd4: "CMD4",
    unnamedOperators.first: "68: unnamed in AndroidX",
    unnamedOperators.second: "69: unnamed in AndroidX",
    NativeSwiftFloatOperator.cubic: "CUBIC: five operands; with three AndroidX throws too",
    NativeSwiftFloatOperator.arraySplineLoop: "A_SPLINE_LOOP: no spline evaluator",
    NativeSwiftFloatOperator.arraySumTill: "A_SUM_TILL",
    NativeSwiftFloatOperator.arraySumXY: "A_SUM_XY",
    NativeSwiftFloatOperator.arraySumSquares: "A_SUM_SQR",
    NativeSwiftFloatOperator.arrayLerp: "A_LERP",
  ]

  /// Ported from https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-core/src/test/java/androidx/compose/remote/core/RemoteComposeStateTest.java (testBoundsChecking).
  @Test(arguments: HostValueSpec.idsOutsideStateData)
  func aHostFloatOutsideTheStateDataIdsIsDropped(_ id: Int) throws {
    let session = try Self.boundsSession(id: id, type: NativeSwiftNamedVariableType.float)

    let accepted = session.setFloat(1, for: Self.boundsName)

    #expect(!accepted)
    #expect((try session.probeValues(timeSeconds: 0).floats[id] ?? 0) == 0)
  }

  /// Ported from https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-core/src/test/java/androidx/compose/remote/core/RemoteComposeStateTest.java (testBoundsChecking).
  @Test(arguments: HostValueSpec.idsOutsideStateData)
  func aHostIntegerOutsideTheStateDataIdsIsDropped(_ id: Int) throws {
    let session = try Self.boundsSession(id: id, type: NativeSwiftNamedVariableType.int)

    let accepted = session.setInteger(1, for: Self.boundsName)

    let values = try session.probeValues(timeSeconds: 0)
    #expect(!accepted)
    #expect((values.integers[id] ?? 0) == 0)
    #expect((values.floats[id] ?? 0) == 0)
  }

  /// Ported from https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/remote/remote-core/src/test/java/androidx/compose/remote/core/RemoteComposeStateTest.java (testBoundsChecking).
  @Test(arguments: HostValueSpec.idsOutsideStateData)
  func aHostTextOutsideTheStateDataIdsIsDropped(_ id: Int) throws {
    let session = try Self.boundsSession(id: id, type: NativeSwiftNamedVariableType.string)

    let accepted = session.setString(Self.boundsText, for: Self.boundsName)

    #expect(!accepted)
    #expect(try session.probeValues(timeSeconds: 0).texts[id] == nil)
  }

  /// AndroidX bounds only float, integer and data overrides (RemoteComposeState.java:267, 315, 367
  /// at 66ea9cc4); `overrideColor` (:439) keeps a colour at any id.
  @Test func aHostColourPastTheStateDataIdsIsKept() throws {
    let variableID = Self.firstIDPastStateData
    let hostColor: UInt32 = 0xff00_00ff
    let session = try Self.boundsSession(id: variableID, type: NativeSwiftNamedVariableType.color)

    let accepted = session.setColor(hostColor, for: Self.boundsName)

    #expect(accepted)
    #expect(try session.probeValues(timeSeconds: 0).colors[variableID] == hostColor)
  }

  /// AndroidX's `RemoteContext.setNamedLong` (RemoteContext.java:402 at 66ea9cc4) has no id bound.
  @Test func aHostLongPastTheStateDataIdsIsKept() throws {
    let hostLong: Int64 = 2
    let session = try Self.boundsSession(
      id: Self.firstIDPastStateData, type: NativeSwiftNamedVariableType.long)

    let accepted = session.setLong(hostLong, for: Self.boundsName)

    #expect(accepted)
    #expect(session.writtenNamedValues().map(\.value) == [.long(hostLong)])
  }

  /// `RemoteComposeState.overrideFloat` keeps an id below `Limits.MAX_STATE_DATA`
  /// (RemoteComposeState.java:315 at 66ea9cc4): the last one too.
  @Test func aHostFloatAtTheLastStateDataIdIsKept() throws {
    let variableID = Self.lastStateDataID
    let hostFloat: Float = 2
    let session = try Self.boundsSession(id: variableID, type: NativeSwiftNamedVariableType.float)

    let accepted = session.setFloat(hostFloat, for: Self.boundsName)

    #expect(accepted)
    #expect(try session.probeValues(timeSeconds: 0).floats[variableID] == hostFloat)
  }

  /// A float array's id is in `NanMap`'s array region, past the bound; this player keeps a host's
  /// array there, as the Kotlin player's `aFloatArrayOverrideInTheArrayRegionPastTheStateDataIdsIsKept`.
  @Test func aHostFloatArrayInTheArrayRegionIsKept() throws {
    let variableID = Self.nanMapStartArray
    let hostValues: [Float] = [5, 6]
    let session = try Self.boundsSession(
      id: variableID, type: NativeSwiftNamedVariableType.floatArray)

    let accepted = session.setFloatArray(hostValues, for: Self.boundsName)

    #expect(accepted)
    #expect(
      try session.probeFloatList(id: variableID, dynamic: false, timeSeconds: 0) == hostValues)
  }

  @Test func everyOperatorTreatsNonFiniteOperandsAsAndroidXDoes() throws {
    let fixture = try HostValueParityFixture.load()
    let implementedRows = fixture.operators.count - Self.unimplementedOperators.count

    let comparison = Self.evaluateEveryOperator(fixture)

    #expect(fixture.operators.count > Self.minimumOperatorRows)
    #expect(comparison.mismatches.isEmpty, "\(Self.report(comparison.mismatches))")
    #expect(comparison.matched == implementedRows * fixture.operandTriples.count)
  }

  /// Each unimplemented operator is in the fixture (so the list cannot go stale) and refuses the
  /// document that uses it when it is opened, not at some later frame.
  @Test func aDocumentUsingAnUnimplementedOperatorIsRefused() throws {
    let fixture = try HostValueParityFixture.load()
    let operators = Set(fixture.operators.map(\.0))
    for (operation, name) in Self.unimplementedOperators.sorted(by: { $0.key < $1.key }) {
      #expect(operators.contains(operation), "\(name) is not in the fixture")
      let document = Self.documentApplying(operation)

      #expect(throws: NativeSwiftCoreError.self, "\(name)") {
        let session = try NativeSwiftDocumentSession.open(data: document)
        _ = try session.snapshot(timeSeconds: 0)
      }
    }
  }

  @Test func textFromFloatFormatsNonFiniteValuesAsAndroidXDoes() throws {
    let fixture = try HostValueParityFixture.load()

    let mismatches = fixture.texts.compactMap { row -> String? in
      let actual = NativeSwiftTextFormatter.format(
        row.input, digitsBefore: row.before, digitsAfter: row.after, flags: row.flags)
      guard actual != row.text else { return nil }
      return
        "\(row.input) \(row.before).\(row.after) \(row.flags): '\(actual)', AndroidX '\(row.text)'"
    }

    #expect(fixture.texts.count > Self.minimumTextRows)
    #expect(mismatches.isEmpty, "\(Self.report(mismatches))")
  }

  /// `StringUtils.floatToString` rounds the scaled fraction half up exactly (`Math.round(float)`,
  /// StringUtils.java:91), where `floor(x + 0.5)` taken in Float would round it up.
  @Test func textFromFloatRoundsTheFractionHalfUpExactly() {
    // Scaled to one place it is 0.49999997, just below the half.
    let justBelowAHalfAtOnePlace: Float = 0.049_999_997

    let text = NativeSwiftTextFormatter.format(
      justBelowAHalfAtOnePlace, digitsBefore: 2, digitsAfter: 1, flags: 0)

    #expect(text == " 0.0", "'\(text)'")
  }

  /// AndroidX's `A_MAX` and `A_MIN` fold with `Math.max` / `Math.min` (AnimatedFloatExpression.java
  /// :1011, :1026): one NaN element makes the result NaN, and 0 is above -0. The fixture has no lists.
  @Test func arrayMaxAndMinPropagateNaNAndOrderSignedZeros() throws {
    let arrayID = NativeSwiftIDRegion.array | 1
    let cases: [([Float], max: Float, min: Float)] = [
      ([1, .nan, 2], .nan, .nan), ([.nan, 1], .nan, .nan), ([1, 2, .nan], .nan, .nan),
      ([-0.0, 0], 0, -0.0), ([0, -0.0], 0, -0.0),
      ([-.infinity, 3, .infinity], .infinity, -.infinity), ([], 0, 0),
    ]
    for (list, expectedMax, expectedMin) in cases {
      for (operation, expected) in [
        (NativeSwiftFloatOperator.arrayMax, expectedMax),
        (NativeSwiftFloatOperator.arrayMin, expectedMin),
      ] {
        let words = [
          Self.referenceWord(arrayID), NativeSwiftFloatExpression.operatorWord(operation),
        ]

        let actual = try NativeSwiftFloatExpression.evaluate(
          words, values: [:], arrays: [arrayID: list], opcode: 0, offset: 0)

        #expect(
          HostValueParityFixture.same(actual, expected),
          "operator \(operation) over \(list): \(actual), AndroidX \(expected)")
      }
    }
  }

  /// The merge limit the fixture carries is the one the session applies.
  @Test func theMergeLimitIsAndroidXs() throws {
    let fixture = try HostValueParityFixture.load()

    #expect(fixture.mergeLimit == ParsedTextMerge.maximumLength)
  }

  // MARK: - Helpers

  /// The float-expression word that reads the value or list at `id`.
  private static func referenceWord(_ id: Int) -> UInt32 {
    UInt32(truncatingIfNeeded: Writer.nanReference(id))
  }

  /// Every fixture operator over every operand triple: how many matched AndroidX, and a line per
  /// mismatch (an unimplemented operator that evaluates counts as one).
  private static func evaluateEveryOperator(
    _ fixture: HostValueParityFixture
  ) -> (matched: Int, mismatches: [String]) {
    var matched = 0
    var mismatches: [String] = []
    let triples = fixture.operandTriples
    let operandWords = operandIDs.map(referenceWord)
    for (operation, expectedResults) in fixture.operators {
      let words = operandWords + [NativeSwiftFloatExpression.operatorWord(operation)]
      let isUnimplemented = unimplementedOperators[operation] != nil
      if expectedResults.count != triples.count {
        mismatches.append("operator \(operation) has \(expectedResults.count) rows")
      }
      for (operands, expected) in zip(triples, expectedResults) {
        let values = Dictionary(uniqueKeysWithValues: zip(operandIDs, operands))
        do {
          let actual = try NativeSwiftFloatExpression.evaluate(
            words, values: values, arrays: [:], opcode: 0, offset: 0)
          if isUnimplemented {
            mismatches.append("operator \(operation) is listed as unimplemented but evaluates")
          } else if HostValueParityFixture.same(actual, expected) {
            matched += 1
          } else {
            mismatches.append(
              "operator \(operation) over \(operands): \(actual), AndroidX \(expected)")
          }
        } catch is NativeSwiftCoreError where isUnimplemented {
          continue
        } catch {
          mismatches.append("operator \(operation) over \(operands): \(error)")
        }
      }
    }
    return (matched, mismatches)
  }

  /// A document whose float `resultID` applies `operation` to three reads of a finite float.
  private static func documentApplying(_ operation: Int) -> Data {
    let operandID = 51
    let resultID = 60
    let writer = Writer()
    writer.header(
      width: HostValueEdgeDocuments.documentSide, height: HostValueEdgeDocuments.documentSide)
    writer.u8(Op.dataFloat).int(operandID).float(1.5)
    let operand = Writer.nanReference(operandID)
    writer.floatExpression(
      id: resultID, words: [operand, operand, operand, Writer.floatOperator(operation)])
    writer.u8(Op.layoutRoot).int(1).u8(Op.containerEnd)
    return writer.data
  }

  /// The first mismatches, enough to diagnose without flooding the log.
  private static func report(_ mismatches: [String]) -> String {
    let shown = 40
    return "\(mismatches.count) mismatches:\n\(mismatches.prefix(shown).joined(separator: "\n"))"
  }

  /// A session over a document declaring only `boundsName`, of `type`, at `id`.
  private static func boundsSession(id: Int, type: Int) throws -> NativeSwiftDocumentSession {
    try NativeSwiftDocumentSession.open(
      data: HostValueEdgeDocuments.namedOnly(id: id, type: type, name: boundsName))
  }
}

/// `Fixtures/host-value-parity.tsv`, read strictly: an unknown row or a malformed value fails the
/// load instead of being skipped.
struct HostValueParityFixture {
  struct Malformed: Error, CustomStringConvertible {
    let description: String
  }

  struct TextRow {
    let input: Float
    let before: Int
    let after: Int
    let flags: Int
    let text: String
  }

  static let format = "host-value-parity-v1"

  var mergeLimit = 0
  var operands: [Float] = []
  var operators: [(Int, [Float])] = []
  var texts: [TextRow] = []

  /// Every ordered triple of `operands`, the inputs each `operator` row lists a result for.
  var operandTriples: [[Float]] {
    operands.flatMap { first in
      operands.flatMap { second in operands.map { third in [first, second, third] } }
    }
  }

  static func load() throws -> Self {
    let text = try String(
      decoding: NativeTestFixtures.data("host-value-parity.tsv"), as: UTF8.self)
    var fixture = Self()
    var sawFormat = false
    for line in text.split(separator: "\n", omittingEmptySubsequences: true)
    where !line.hasPrefix("#") {
      let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
      switch fields[0] {
      case "format":
        guard fields.count == 2, fields[1] == format else {
          throw Malformed(description: "format \(fields)")
        }
        sawFormat = true
      case "mergeLimit":
        fixture.mergeLimit = try integer(fields, 1)
      case "operands":
        fixture.operands = try fields.dropFirst().map(float)
      case "operator":
        fixture.operators.append((try integer(fields, 1), try fields.dropFirst(2).map(float)))
      case "text":
        guard fields.count == 6 else { throw Malformed(description: "text row \(fields)") }
        fixture.texts.append(
          TextRow(
            input: try float(fields[1]), before: try integer(fields, 2),
            after: try integer(fields, 3), flags: try integer(fields, 4), text: fields[5]))
      default:
        throw Malformed(description: "unknown row \(fields[0])")
      }
    }
    guard sawFormat, !fixture.operands.isEmpty else {
      throw Malformed(description: "no format or operands")
    }
    return fixture
  }

  /// Equal as the fixture means it: any NaN matches any NaN, and otherwise the bits, so -0.0 and
  /// 0.0 differ.
  static func same(_ actual: Float, _ expected: Float) -> Bool {
    expected.isNaN ? actual.isNaN : actual.bitPattern == expected.bitPattern
  }

  private static func integer(_ fields: [String], _ index: Int) throws -> Int {
    guard fields.indices.contains(index), let parsed = Int(fields[index]) else {
      throw Malformed(description: "integer at \(index) in \(fields)")
    }
    return parsed
  }

  /// Eight hex digits of a float's bits, `k`-prefixed where the value is the Kotlin player's.
  private static func float(_ field: String) throws -> Float {
    let digits = field.hasPrefix("k") ? field.dropFirst() : Substring(field)
    guard digits.count == 8, let bits = UInt32(digits, radix: 16) else {
      throw Malformed(description: "float \(field)")
    }
    return Float(bitPattern: bits)
  }
}
