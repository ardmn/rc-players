import Foundation
import Testing

@testable @_spi(Conformance) @_spi(RemoteComposeController) import RcNativePlayerCore

/// Resolution order and one-id interleavings, against the Kotlin `RcPlayerState`'s one wire-order
/// pass. Expected values come from `RcValueOrderReferenceTest`; a test that names another Kotlin
/// test applies the rule that test pins to one wire-order pass.
@Suite struct NativeSwiftValueOrderTests {
  private typealias Op = NativeSwiftWireOpcode
  private typealias Named = NativeSwiftNamedVariableType

  static let floatAdd = Writer.floatOperator(NativeSwiftFloatOperator.add)
  static let floatDiv = Writer.floatOperator(NativeSwiftFloatOperator.div)

  // MARK: - Resolution order: a cycle and a deep chain

  /// int 60 = [70] + 1; float 70 = [60] + 1. One Kotlin pass: 60 = 1, 70 = 2; each further pass
  /// adds 2 to both.
  static func cycleDocument() -> Data {
    let document = Writer()
    document.header(width: 100, height: 100)
    document.u8(Op.integerExpression).int(60).int(0b101).int(3).int(70).int(1).int(
      Writer.integerOperator(NativeSwiftIntegerOperator.add))
    document.u8(Op.animatedFloat).int(70).int(3).int(Writer.nanReference(60)).int(Writer.literal(1))
      .int(floatAdd)
    return document.data
  }

  @Test func cycleIntFloatIntResolvesLikeOneWirePass() throws {
    let session = try NativeSwiftDocumentSession.open(
      data: Self.cycleDocument(), toleratingRootlessData: true)
    let first = try session.probeValues(timeSeconds: 0)
    #expect(
      first.integers[60] == 1 && first.floats[70] == 2,
      "Kotlin 60=1 70=2: \(first.integers[60] as Any) \(first.floats[70] as Any)"
    )
  }

  /// F100 = 1.5; I101 = [100] + 1; F102 = [101] + 0.5; ... I109; F110. Wire order is forward, so
  /// a single Kotlin pass yields I109 = 6, F110 = 6.5 on the first frame.
  static func chainDocument(withBox: Bool) -> Data {
    let document = Writer()
    document.header(width: 100, height: 100)
    document.u8(Op.animatedFloat).int(100).int(1).int(Writer.literal(1.5))
    for step in 0..<5 {
      let floatIn = 100 + step * 2
      let intOut = floatIn + 1
      let floatOut = floatIn + 2
      document.u8(Op.integerExpression).int(intOut).int(0b101).int(3).int(floatIn).int(1)
        .int(Writer.integerOperator(NativeSwiftIntegerOperator.add))
      document.u8(Op.animatedFloat).int(floatOut).int(3).int(Writer.nanReference(intOut))
        .int(Writer.literal(0.5)).int(floatAdd)
    }
    if withBox {
      document.u8(Op.layoutRoot).int(1)
      document.u8(Op.layoutBox).int(5).int(-1).int(1).int(1)
      document.u8(Op.modifierWidth).int(NativeSwiftDimensionType.exact)
        .int(Writer.nanReference(110))
      document.u8(Op.modifierHeight).int(NativeSwiftDimensionType.exact).float(10)
      document.u8(Op.layoutContent).int(-1).u8(Op.containerEnd)
      document.u8(Op.containerEnd).u8(Op.containerEnd)
    }
    return document.data
  }

  @Test func fiveDeepIntFloatChainSettlesOnTheFirstResolution() throws {
    let session = try NativeSwiftDocumentSession.open(
      data: Self.chainDocument(withBox: false), toleratingRootlessData: true)
    let values = try session.probeValues(timeSeconds: 0)
    let ints = [101, 103, 105, 107, 109].map { values.integers[$0] ?? -1 }
    let floats = [102, 104, 106, 108, 110].map { values.floats[$0] ?? -1 }
    #expect(ints == [2, 3, 4, 5, 6], "Kotlin [2,3,4,5,6]; Swift \(ints)")
    #expect(floats == [2.5, 3.5, 4.5, 5.5, 6.5], "Kotlin [2.5..6.5]; Swift \(floats)")
  }

  /// The drawn width on the first frame, and on a later frame of the same static document.
  @Test func fiveDeepChainDrawsTheSettledWidthOnTheFirstFrame() throws {
    let session = try NativeSwiftDocumentSession.open(data: Self.chainDocument(withBox: true))
    let first = try #require(try session.snapshot(timeSeconds: 0).root.node(withComponentID: 5))
    let later = try #require(try session.snapshot(timeSeconds: 1).root.node(withComponentID: 5))
    #expect(first.widthValue == 6.5, "Kotlin 6.5; Swift first frame \(first.widthValue)")
    #expect(later.widthValue == 6.5, "Kotlin 6.5; Swift later frame \(later.widthValue)")
  }

  /// float 80 = [81]; int 81 = [TIME_IN_HR]. One Kotlin pass in wire order: 80 reads 81 before
  /// 81 has read the clock, so 80 is 0 on the first pass and the hour on the next.
  /// Kotlin pins the integer's truncated clock read in
  /// `RcSystemVariableTest.anIntegerExpressionOverTheClockReadsItTruncated`.
  @Test func aFloatBeforeAnIntegerOverTheClockSeesItOnTheNextPass() throws {
    let document = Writer()
    document.header(width: 100, height: 100)
    document.u8(Op.animatedFloat).int(80).int(1).int(Writer.nanReference(81))
    document.u8(Op.integerExpression).int(81).int(1).int(1).int(
      NativeSwiftSystemVariables.timeInHours)
    let session = try NativeSwiftDocumentSession.open(
      data: document.data, toleratingRootlessData: true)
    let clock = NativeSwiftWallClock(epochMillis: KotlinReference.epochMillis)
    let hour = ReferenceEpochUTC.hour
    let first = try session.probeValues(timeSeconds: 0, wallClock: clock)
    #expect(first.integers[81] == hour)
    #expect(first.floats[80] == 0, "first pass: \(String(describing: first.floats[80]))")
    let second = try session.probeValues(timeSeconds: 0.1, wallClock: clock)
    #expect(second.floats[80] == Float(hour), "\(String(describing: second.floats[80]))")
  }

  /// float 78 = 0; int 79 = [78] + [81]; int 81 = [83]; int 83 = [85]; int 85 = 5. In one Kotlin
  /// pass in wire order 79 reads 81 before 81 has its value, so 79 is 0 on the first pass, as it
  /// is in a document whose integers read no float.
  @Test func anIntegerReadsALaterIntegerAsThePreviousPassLeftIt() throws {
    func open(readingAFloat: Bool) throws -> NativeSwiftDocumentSession {
      let document = Writer()
      document.header(width: 100, height: 100)
      document.u8(Op.animatedFloat).int(78).int(1).int(Writer.literal(0))
      if readingAFloat {
        document.u8(Op.integerExpression).int(79).int(0b111).int(3).int(78).int(81)
          .int(Writer.integerOperator(NativeSwiftIntegerOperator.add))
      } else {
        document.u8(Op.integerExpression).int(79).int(0b110).int(3).int(0).int(81)
          .int(Writer.integerOperator(NativeSwiftIntegerOperator.add))
      }
      document.u8(Op.integerExpression).int(81).int(1).int(1).int(83)
      document.u8(Op.integerExpression).int(83).int(1).int(1).int(85)
      document.u8(Op.integerExpression).int(85).int(0).int(1).int(5)
      return try NativeSwiftDocumentSession.open(
        data: document.data, toleratingRootlessData: true)
    }
    let reading = try open(readingAFloat: true).probeValues(timeSeconds: 0)
    let plain = try open(readingAFloat: false).probeValues(timeSeconds: 0)
    #expect(reading.integers[79] == plain.integers[79], "\(reading.integers[79] as Any)")
    #expect(reading.integers[79] == 0)
  }

  /// float 80 = [82]; float 82 = [84]; float 84 = 5; int 81 = [TIME_IN_HR]. The integer moving
  /// replays the floats, but none of them reads it, so the pass gives the floats the same document
  /// without the integer gives: the replay starts where the first evaluation did, and advances no
  /// forward reference a step further.
  @Test func aReplayDoesNotAdvanceUnrelatedForwardFloats() throws {
    let document = Writer()
    document.header(width: 100, height: 100)
    document.u8(Op.animatedFloat).int(80).int(1).int(Writer.nanReference(82))
    document.u8(Op.animatedFloat).int(82).int(1).int(Writer.nanReference(84))
    document.u8(Op.animatedFloat).int(84).int(1).int(Writer.literal(5))
    document.u8(Op.integerExpression).int(81).int(1).int(1).int(
      NativeSwiftSystemVariables.timeInHours)
    let session = try NativeSwiftDocumentSession.open(
      data: document.data, toleratingRootlessData: true)
    let clock = NativeSwiftWallClock(epochMillis: KotlinReference.epochMillis)
    let first = try session.probeValues(timeSeconds: 0, wallClock: clock)
    #expect(first.integers[81] == ReferenceEpochUTC.hour)
    #expect(first.floats[80] == 0, "\(String(describing: first.floats[80]))")
    // Without a replay the same document gives the same floats: the integer changes nothing.
    let unrelated = Writer()
    unrelated.header(width: 100, height: 100)
    unrelated.u8(Op.animatedFloat).int(80).int(1).int(Writer.nanReference(82))
    unrelated.u8(Op.animatedFloat).int(82).int(1).int(Writer.nanReference(84))
    unrelated.u8(Op.animatedFloat).int(84).int(1).int(Writer.literal(5))
    let plain = try NativeSwiftDocumentSession.open(
      data: unrelated.data, toleratingRootlessData: true
    ).probeValues(timeSeconds: 0, wallClock: clock)
    #expect(first.floats[80] == plain.floats[80] && first.floats[82] == plain.floats[82])
  }

  /// float 80 = 2; int 81 = [80] + [82]; float 82 = 5, both floats expressions. One Kotlin pass in
  /// wire order: 81 reads 80's view and 82's from the pass before (none yet), so 2, then 7.
  @Test func anIntegerReadsEachFloatViewInWireOrder() throws {
    let document = Writer()
    document.header(width: 100, height: 100)
    document.u8(Op.animatedFloat).int(80).int(1).int(Writer.literal(2))
    document.u8(Op.integerExpression).int(81).int(0b111).int(3).int(80).int(82)
      .int(Writer.integerOperator(NativeSwiftIntegerOperator.add))
    document.u8(Op.animatedFloat).int(82).int(1).int(Writer.literal(5))
    let session = try NativeSwiftDocumentSession.open(
      data: document.data, toleratingRootlessData: true)
    let first = try session.probeValues(timeSeconds: 0)
    #expect(first.integers[81] == 2, "first pass: \(String(describing: first.integers[81]))")
    let second = try session.probeValues(timeSeconds: 0.1)
    #expect(second.integers[81] == 7, "\(String(describing: second.integers[81]))")
  }

  /// float 82 = [TIME_IN_HR] + 0; int 83 = [82]; float 84 = [83]. The float and the integer both
  /// come before the float that reads the integer, so all three are the hour in one pass.
  @Test func aFloatAfterAnIntegerOverAFloatSeesItInTheSamePass() throws {
    let document = Writer()
    document.header(width: 100, height: 100)
    document.u8(Op.animatedFloat).int(82).int(3)
      .int(Writer.nanReference(NativeSwiftSystemVariables.timeInHours)).int(Writer.literal(0))
      .int(Writer.floatOperator(NativeSwiftFloatOperator.add))
    document.u8(Op.integerExpression).int(83).int(1).int(1).int(82)
    document.u8(Op.animatedFloat).int(84).int(1).int(Writer.nanReference(83))
    let session = try NativeSwiftDocumentSession.open(
      data: document.data, toleratingRootlessData: true)
    let clock = NativeSwiftWallClock(epochMillis: KotlinReference.epochMillis)
    let hour = ReferenceEpochUTC.hour
    let values = try session.probeValues(timeSeconds: 0, wallClock: clock)
    #expect(values.integers[83] == hour)
    #expect(values.floats[84] == Float(hour), "\(String(describing: values.floats[84]))")
  }

  /// int 60 = [TIME_IN_SEC]; animated float 51 = [60] over 1 s. Kotlin: target = seconds into the
  /// hour from the first frame, never animating (first target sets the initial value too).
  /// Kotlin pins the integer's truncated clock read in
  /// `RcSystemVariableTest.anIntegerExpressionOverTheClockReadsItTruncated`.
  @Test func animatedFloatOverAClockIntegerShowsTheClock() throws {
    let document = Writer()
    document.header(width: 100, height: 100)
    document.u8(Op.integerExpression).int(60).int(1).int(1).int(
      NativeSwiftSystemVariables.timeInSeconds)
    document.u8(Op.animatedFloat).int(51).int((2 << 16) | 1).int(Writer.nanReference(60))
      .float(1).int(4)
    document.u8(Op.layoutRoot).int(1).u8(Op.containerEnd)
    let session = try NativeSwiftDocumentSession.open(data: document.data)
    // 30:45 into the hour -> 1845 s.
    let clock = NativeSwiftWallClock(epochMillis: KotlinReference.epochMillis)
    for time in [0.0, 0.5, 2.0] {
      let snapshot = try session.snapshot(timeSeconds: time, wallClock: clock)
      let values = try session.probeValues(timeSeconds: time, wallClock: clock)
      #expect(
        values.integers[60] == 1845, "t=\(time) int \(String(describing: values.integers[60]))")
      #expect(
        values.floats[51] == 1845,
        "t=\(time) Kotlin 1845; Swift \(String(describing: values.floats[51]))")
      #expect(!snapshot.needsContinuousFrames, "t=\(time) still animating")
    }
  }

  /// Float 50 = 4; int 60 = [50]; float 52 = 8 / [60]. Kotlin: 52 = 2.
  @Test func divisionByAnIntegerViewOfAFloatResolves() throws {
    let document = Writer()
    document.header(width: 100, height: 100)
    document.u8(Op.animatedFloat).int(50).int(1).int(Writer.literal(4))
    document.u8(Op.integerExpression).int(60).int(1).int(1).int(50)
    document.u8(Op.animatedFloat).int(52).int(3).int(Writer.literal(8))
      .int(Writer.nanReference(60)).int(Self.floatDiv)
    document.u8(Op.layoutRoot).int(1).u8(Op.containerEnd)
    let session = try NativeSwiftDocumentSession.open(data: document.data)
    let values = try session.probeValues(timeSeconds: 0)
    #expect(values.floats[52] == 2, "\(String(describing: values.floats[52]))")
  }

  // MARK: - Writes onto an integer expression's output

  /// Click: ValueIntegerChange(60 := 9) where 60 is an integer expression ([52] + 0). Kotlin
  /// `overrideInteger` adds 60 to `overriddenIntegers`, and `applyIntegerExpression` skips it.
  /// Kotlin: `RcPlayerStateTest.anActionWriteSurvivesTheDeclarationsThatReplayEveryFrame`.
  @Test func actionIntegerWriteOntoAnIntegerExpressionSticks() throws {
    let document = Writer()
    document.header(width: 100, height: 100)
    document.u8(Op.dataInt).int(52).int(4)
    document.u8(Op.integerExpression).int(60).int(0b101).int(3).int(52).int(0).int(
      Writer.integerOperator(NativeSwiftIntegerOperator.add))
    document.u8(Op.layoutRoot).int(1)
    document.u8(Op.layoutBox).int(3).int(-1).int(1).int(4)
    document.u8(Op.modifierClick).u8(Op.valueIntegerChangeAction).int(60).int(9)
      .u8(Op.containerEnd)
    document.u8(Op.containerEnd).u8(Op.containerEnd)
    let session = try NativeSwiftDocumentSession.open(data: document.data)
    _ = try session.click(componentID: 3, timeSeconds: 0)
    let values = try session.probeValues(timeSeconds: 0)
    #expect(
      values.integers[60] == 9, "Kotlin 9; Swift \(String(describing: values.integers[60]))")
  }

  /// A host integer write by name onto an integer expression: Kotlin `setNamedValue` ->
  /// `setInteger` (not an override), so the next pass's expression replaces it. Same in Swift.
  @Test func hostIntegerWriteOntoAnIntegerExpressionIsReplacedAsInKotlin() throws {
    let document = Writer()
    document.header(width: 100, height: 100)
    document.u8(Op.dataInt).int(52).int(4)
    document.u8(Op.integerExpression).int(60).int(1).int(1).int(52)
    document.namedVariable(id: 60, type: Named.int, name: "derived")
    let session = try NativeSwiftDocumentSession.open(
      data: document.data, toleratingRootlessData: true)
    _ = session.setInteger(9, for: "derived")
    let values = try session.probeValues(timeSeconds: 0)
    #expect(values.integers[60] == 4, "Kotlin 4; Swift \(String(describing: values.integers[60]))")
    // `setInteger` writes the float view too, and the expression rewrites both.
    #expect(values.floats[60] == 4, "\(values.floats[60] as Any)")
  }

  /// An integer expression and a float expression writing the same id. Kotlin: the later in wire
  /// order wins both views (setFloat/setInteger each write both).
  @Test(arguments: [true, false])
  func integerAndFloatExpressionAtOneId(floatFirst: Bool) throws {
    let document = Writer()
    document.header(width: 100, height: 100)
    document.u8(Op.dataInt).int(52).int(4)
    func floatExpression() {
      document.u8(Op.animatedFloat).int(60).int(1).int(Writer.literal(7.5))
    }
    func integerExpression() { document.u8(Op.integerExpression).int(60).int(1).int(1).int(52) }
    if floatFirst {
      floatExpression()
      integerExpression()
    } else {
      integerExpression()
      floatExpression()
    }
    let session = try NativeSwiftDocumentSession.open(
      data: document.data, toleratingRootlessData: true)
    let values = try session.probeValues(timeSeconds: 0)
    let expected: (Int, Float) = floatFirst ? (4, 4) : (7, 7.5)
    #expect(
      values.integers[60] == expected.0 && values.floats[60] == expected.1,
      "floatFirst=\(floatFirst): \(values.integers[60] as Any) \(values.floats[60] as Any)"
    )
  }

  // MARK: - Constants and expressions at one id

  /// Duplicates and interleavings at one id, against `RcSeedValues.load`.
  @Test(arguments: [
    // (sequence, expected integer, expected float); "f:x" float constant, "i:n" integer constant
    (["f:1.5", "f:2.5"], 2, Float(2.5)),
    (["i:7", "i:9"], 9, Float(9)),
    (["i:7", "f:2.75", "i:7"], 7, Float(7)),
    (["f:2.75", "i:2"], 2, Float(2.75)),
    (["f:2.75", "i:2", "f:3.25"], 3, Float(3.25)),
    (["i:2", "f:2.75", "i:2", "i:5"], 5, Float(5)),
  ])
  func constantsReplayInWireOrder(sequence: [String], integer: Int, float: Float) throws {
    let document = Writer()
    document.header(width: 100, height: 100)
    for item in sequence {
      let value = String(item.dropFirst(2))
      if item.hasPrefix("f:") {
        document.u8(Op.dataFloat).int(51).float(Float(value)!)
      } else {
        document.u8(Op.dataInt).int(51).int(Int(value)!)
      }
    }
    document.u8(Op.integerExpression).int(53).int(1).int(1).int(51)
    let values = try NativeSwiftDocumentSession.open(
      data: document.data, toleratingRootlessData: true
    ).probeValues(timeSeconds: 0)
    #expect(
      values.integers[51] == integer && values.floats[51] == float
        && values.integers[53] == integer,
      "\(sequence): \(values.integers[51] as Any) \(values.floats[51] as Any)"
    )
  }

  /// A float constant and an integer expression at one id, either order. Kotlin: constants load
  /// once; the expression's `setInteger` rewrites both views each pass -> 4 and 4.0.
  @Test(arguments: [true, false])
  func floatConstantAndIntegerExpressionAtOneId(constantFirst: Bool) throws {
    let document = Writer()
    document.header(width: 100, height: 100)
    document.u8(Op.dataInt).int(52).int(4)
    if constantFirst { document.u8(Op.dataFloat).int(60).float(7.5) }
    document.u8(Op.integerExpression).int(60).int(1).int(1).int(52)
    if !constantFirst { document.u8(Op.dataFloat).int(60).float(7.5) }
    let values = try NativeSwiftDocumentSession.open(
      data: document.data, toleratingRootlessData: true
    ).probeValues(timeSeconds: 0)
    #expect(
      values.integers[60] == 4 && values.floats[60] == 4,
      "constantFirst=\(constantFirst): \(values.integers[60] as Any) \(values.floats[60] as Any)"
    )
  }

  /// A float expression, then a float constant at its id. Kotlin: the expression wins both views.
  @Test func floatConstantAfterAFloatExpressionAtOneId() throws {
    let document = Writer()
    document.header(width: 100, height: 100)
    document.u8(Op.animatedFloat).int(60).int(1).int(Writer.literal(7.5))
    document.u8(Op.dataFloat).int(60).float(2.25)
    document.u8(Op.integerExpression).int(61).int(1).int(1).int(60)
    let values = try NativeSwiftDocumentSession.open(
      data: document.data, toleratingRootlessData: true
    ).probeValues(timeSeconds: 0)
    // The expression replaces the constant's integer view (2).
    #expect(values.integers[60] != 2, "\(values.integers[60] as Any)")
    #expect(
      values.floats[60] == 7.5 && values.integers[60] == 7 && values.integers[61] == 7,
      "Kotlin 7.5/7/7: \(values.floats[60] as Any) \(values.integers[60] as Any)"
    )
  }

  /// DATA_FLOAT 80 = 1, an 8x4 bitmap, then ATTRIBUTE_IMAGE writing its width into 80. Kotlin
  /// `applyImageAttribute` -> `setFloat(80, 8)` every pass.
  /// Kotlin pins the image size in
  /// `RcPlayerStateTest.imageAttributesUseAuthoritativeDeclaredDimensions`.
  @Test func imageAttributeAfterAFloatConstantAtOneId() throws {
    let document = Writer()
    document.header(width: 100, height: 100)
    document.u8(Op.dataFloat).int(80).float(1)
    document.u8(Op.dataBitmap).int(90).int(NativeSwiftBitmapType.raw8888 << 16 | 8).int(4)
      .int(128).raw(Data(repeating: 0, count: 128))
    document.u8(Op.attributeImage).int(80).int(90).u16(NativeSwiftImageAttributeType.width).u16(0)
    document.u8(Op.integerExpression).int(81).int(1).int(1).int(80)
    let values = try NativeSwiftDocumentSession.open(
      data: document.data, toleratingRootlessData: true
    ).probeValues(timeSeconds: 0)
    #expect(
      values.floats[80] == 8 && values.integers[81] == 8,
      "Kotlin 8/8; \(values.floats[80] as Any) \(values.integers[81] as Any)"
    )
  }

  // MARK: - Floats computed during a resolution

  /// Data-map float lookup (2.75) read by float expression 75 = [73] * 2. Kotlin `storeFloat`:
  /// 75 = 5.5; an integer expression over 73 reads 2 on the first resolution.
  /// Kotlin pins the lookup's float in
  /// `RcPlayerStateTest.evaluatesAndroidXCollectionLookupsIntoTypedStores`.
  @Test func dataMapFloatOutputKeepsItsFloatForExpressions() throws {
    let document = Writer()
    document.header(width: 100, height: 100)
    document.u8(Op.dataFloat).int(71).float(2.75)
    document.text(id: 72, "k")
    let key = Array("k".utf8)
    document.u8(Op.idMap).int(70).int(1).int(key.count).raw(Data(key))
      .u8(NativeSwiftDataMapType.float).int(71)
    document.u8(Op.dataMapLookup).int(73).int(70).int(72)
    document.u8(Op.integerExpression).int(74).int(1).int(1).int(73)
    document.u8(Op.animatedFloat).int(75).int(3).int(Writer.nanReference(73))
      .int(Writer.literal(2)).int(Writer.floatOperator(NativeSwiftFloatOperator.mul))
    document.u8(Op.layoutRoot).int(1).u8(Op.containerEnd)
    let session = try NativeSwiftDocumentSession.open(data: document.data)
    let first = try session.probeValues(timeSeconds: 0)
    #expect(
      first.integers[74] == 2,
      "first resolution: Kotlin 2; Swift \(String(describing: first.integers[74]))")
    for time in [0.0, 1.0] {
      _ = try session.snapshot(timeSeconds: time)
      let values = try session.probeValues(timeSeconds: time)
      #expect(
        values.floats[75] == 5.5,
        "t=\(time) Kotlin 5.5; Swift \(String(describing: values.floats[75]))")
    }
  }

  /// int 60 = DENSITY, int 61 = [60]; click: ValueIntegerChange(71 := 5), then
  /// ValueIntegerExpressionChange(70 := expr 61). Kotlin: 70 = 3 at density 3.
  /// Kotlin pins the loaded density in
  /// `RcSystemVariableTest.theDensityBuiltInsAreLoadedAndDefaultToAnUnscaledHost`; the actions
  /// then run in order over one wire-order pass.
  @Test func aLaterActionReadsADensityIntegerAfterAnEarlierAction() throws {
    let document = Writer()
    document.header(width: 100, height: 100)
    document.u8(Op.integerExpression).int(60).int(1).int(1).int(
      NativeSwiftSystemVariables.density)
    document.u8(Op.integerExpression).int(61).int(1).int(1).int(60)
    document.u8(Op.layoutRoot).int(1)
    document.u8(Op.layoutBox).int(3).int(-1).int(1).int(4)
    document.u8(Op.modifierClick)
      .u8(Op.valueIntegerChangeAction).int(71).int(5)
      .u8(Op.valueIntegerExpressionChangeAction).long(70).long(61)
      .u8(Op.containerEnd)
    document.u8(Op.containerEnd).u8(Op.containerEnd)
    let session = try NativeSwiftDocumentSession.open(data: document.data)
    session.setHostDensity(3)
    let before = try session.probeValues(timeSeconds: 0)
    #expect(before.integers[61] == 3, "before click: \(String(describing: before.integers[61]))")
    _ = try session.click(componentID: 3, timeSeconds: 0)
    let after = try session.probeValues(timeSeconds: 0)
    #expect(after.integers[70] == 3, "Kotlin 3; Swift \(String(describing: after.integers[70]))")
  }

  // MARK: - A step whose result is not finite keeps its value from before the frame

  static let quotientID = 50
  static let laterDivisorID = 51
  static let dividend: Float = 100
  static let quotientWidthBoxID = 7
  static let unrelatedCanvasID = 16
  static let frameTimesSeconds = [0.0, 1.0, 2.0]
  /// What a float id holds before any frame wrote it (AndroidX IntFloatMap.get returns 0).
  static let unwrittenFloat = NativeSwiftFrameEffectsAndForwardReadTests.unwrittenFloat

  /// The float `valueID` holds after each frame of `session` at `times`.
  static func floatPerFrame(
    _ valueID: Int, of session: NativeSwiftDocumentSession, at times: [TimeInterval]
  ) throws -> [Float?] {
    try times.map { time in
      _ = try session.snapshot(timeSeconds: time)
      return session.currentValues().floats[valueID]
    }
  }

  /// `quotient = dividend / divisor; divisor = 1 + 1`, a root box `quotient` wide, and, when
  /// `besideACanvas`, a canvas drawing an unrelated rect.
  static func divisionByALaterWrite(besideACanvas: Bool) throws -> NativeSwiftDocumentSession {
    try ResolutionTestDocument.session { document in
      document.floatExpression(
        quotientID, [.literal(dividend), .variable(laterDivisorID), .divide])
      document.floatExpression(laterDivisorID, [.literal(1), .literal(1), .add])
      document.root { root in
        root.box(componentID: quotientWidthBoxID) { $0.width(.variable(quotientID)) }
        if besideACanvas {
          root.canvas(componentID: unrelatedCanvasID) { $0.drawRect(widthFrom: laterDivisorID) }
        }
      }
    }
  }

  /// A division by a later write draws the divisor's quotient from the second frame: AndroidX lays
  /// out the first frame from its load pass, where the quotient is not finite (FirstFrameProbe at
  /// eea249910d72: the box takes the whole width, then 50), which Swift shows as the kept 0.
  @Test(arguments: [false, true])
  func aDivisionByALaterWriteDrawsTheDivisorFromTheSecondFrame(besideACanvas: Bool) throws {
    let session = try Self.divisionByALaterWrite(besideACanvas: besideACanvas)

    let quotients = try Self.floatPerFrame(
      Self.quotientID, of: session, at: Self.frameTimesSeconds)

    let quotientOfTheDivisor = Self.dividend / 2
    let laterFrames = Self.frameTimesSeconds.dropFirst().map { _ in quotientOfTheDivisor }
    #expect(quotients == [Self.unwrittenFloat] + laterFrames)
  }

  static let laterCounterID = 52

  /// `quotient = dividend / counter; counter = counter + 1` and a root box `quotient` wide: the
  /// first frame divides by the counter's unwritten 0.
  static func divisionByALaterCounter() throws -> NativeSwiftDocumentSession {
    try ResolutionTestDocument.session { document in
      document.floatExpression(
        quotientID, [.literal(dividend), .variable(laterCounterID), .divide])
      document.floatExpression(laterCounterID, [.variable(laterCounterID), .literal(1), .add])
      document.root { root in
        root.box(componentID: quotientWidthBoxID) { $0.width(.variable(quotientID)) }
      }
    }
  }

  /// A counter read by a step that was not finite still steps once a frame.
  @Test func aCounterReadByANonFiniteStepStepsOnceAFrame() throws {
    let session = try Self.divisionByALaterCounter()

    let counters = try Self.floatPerFrame(
      Self.laterCounterID, of: session, at: Self.frameTimesSeconds)

    let oneStepAFrame = Self.frameTimesSeconds.indices.map { Float($0 + 1) }
    #expect(counters == oneStepAFrame)
  }

  static let totalID = 53

  /// `total = total * 0 + dividend / divisor; divisor = 1 + 1; total = total + 1` and a root box
  /// `total` wide: the first step divides by the divisor's unwritten 0 on the first frame.
  static func nonFiniteStepWritingALaterStepsInput() throws -> NativeSwiftDocumentSession {
    try ResolutionTestDocument.session { document in
      document.floatExpression(
        totalID,
        [
          .variable(totalID), .literal(0), .multiply, .literal(dividend),
          .variable(laterDivisorID), .divide, .add,
        ])
      document.floatExpression(laterDivisorID, [.literal(1), .literal(1), .add])
      document.floatExpression(totalID, [.variable(totalID), .literal(1), .add])
      document.root { root in
        root.box(componentID: quotientWidthBoxID) { $0.width(.variable(totalID)) }
      }
    }
  }

  /// A step after a non-finite one reads the value the non-finite step kept.
  @Test func aStepAfterANonFiniteStepReadsTheKeptValue() throws {
    let session = try Self.nonFiniteStepWritingALaterStepsInput()

    let totals = try Self.floatPerFrame(Self.totalID, of: session, at: Self.frameTimesSeconds)

    let firstFrameTotal = Self.unwrittenFloat + 1
    let laterFrameTotal = Self.dividend / 2 + 1
    let laterFrames = Self.frameTimesSeconds.dropFirst().map { _ in laterFrameTotal }
    #expect(totals == [firstFrameTotal] + laterFrames)
  }

  // MARK: A division by a later write of an estimated box width

  static let estimatedBoxID = 8
  static let estimatedBoxWidthID = 54
  static let fourFrameTimesSeconds = [0.0, 1.0, 2.0, 3.0]

  /// `quotient = dividend / divisor; divisor = width - offset`, `width` a box laid out
  /// `boxWidth` wide that the host never measures, and a root box `quotient` wide: the first frame
  /// estimates the width after its first walk and walks again.
  static func divisionByALaterEstimatedWidth(
    boxWidth: Float, minus offset: Float
  ) throws -> NativeSwiftDocumentSession {
    try ResolutionTestDocument.session { document in
      document.componentWidth(of: estimatedBoxID, into: estimatedBoxWidthID)
      document.floatExpression(
        quotientID, [.literal(dividend), .variable(laterDivisorID), .divide])
      document.floatExpression(
        laterDivisorID, [.variable(estimatedBoxWidthID), .literal(offset), .subtract])
      document.root { root in
        root.box(componentID: estimatedBoxID) { $0.width(.literal(boxWidth)) }
        root.box(componentID: quotientWidthBoxID) { $0.width(.variable(quotientID)) }
      }
    }
  }

  static let wideBoxWidth: Float = 300
  static let wideBoxDivisorOffset: Float = 1

  /// `100 / (width - 1)` of a 300-wide estimated box, whose first walk writes a divisor of 0: the
  /// first frame keeps 0, the later ones divide by the lagged 299.
  @Test func aDivisionByAnEstimatedWidthKeepsZeroOnTheFirstFrameThenReadsTheLaggedDivisor() throws {
    let session = try Self.divisionByALaterEstimatedWidth(
      boxWidth: Self.wideBoxWidth, minus: Self.wideBoxDivisorOffset)

    let quotients = try Self.floatPerFrame(
      Self.quotientID, of: session, at: Self.fourFrameTimesSeconds)

    let quotientKeptOnTheFirstFrame = Self.unwrittenFloat
    let laggedDivisor = Self.wideBoxWidth - Self.wideBoxDivisorOffset
    let quotientOfTheLaggedDivisor = Self.dividend / laggedDivisor
    let laterFrames = Self.fourFrameTimesSeconds.dropFirst().map { _ in quotientOfTheLaggedDivisor }
    #expect(quotients == [quotientKeptOnTheFirstFrame] + laterFrames)
  }

  static let narrowBoxWidth: Float = 80
  static let narrowBoxDivisorOffset: Float = 40

  /// `100 / (width - 40)` of an 80-wide estimated box: the first walk writes a finite divisor from
  /// the unestimated width, which no walk of the first frame reads; the later frames read 40.
  @Test func aDivisionByAnEstimatedWidthReadsNoDivisorOfTheFirstFramesFirstWalk() throws {
    let session = try Self.divisionByALaterEstimatedWidth(
      boxWidth: Self.narrowBoxWidth, minus: Self.narrowBoxDivisorOffset)

    let quotients = try Self.floatPerFrame(
      Self.quotientID, of: session, at: Self.frameTimesSeconds)

    let quotientKeptOnTheFirstFrame = Self.unwrittenFloat
    let laggedDivisor = Self.narrowBoxWidth - Self.narrowBoxDivisorOffset
    let quotientOfTheLaggedDivisor = Self.dividend / laggedDivisor
    let laterFrames = Self.frameTimesSeconds.dropFirst().map { _ in quotientOfTheLaggedDivisor }
    #expect(quotients == [quotientKeptOnTheFirstFrame] + laterFrames)
  }

  // MARK: A step that is never finite

  static let neverFiniteID = 55
  static let timeShownID = 56

  /// `neverFinite = 1 / 0` and `timeShown = animationTime + 0`, a root box `timeShown` wide.
  static func neverFiniteStepBesideTheTime() throws -> NativeSwiftDocumentSession {
    try ResolutionTestDocument.session { document in
      document.floatExpression(neverFiniteID, [.literal(1), .literal(0), .divide])
      document.floatExpression(
        timeShownID, [.variable(NativeSwiftSystemVariables.animationTime), .literal(0), .add])
      document.root { root in
        root.box(componentID: quotientWidthBoxID) { $0.width(.variable(timeShownID)) }
      }
    }
  }

  /// A step that is never finite keeps 0 on every frame, and every frame shows the time.
  @Test func aStepThatIsNeverFiniteKeepsZeroWhileTheFramesGoOn() throws {
    let session = try Self.neverFiniteStepBesideTheTime()

    var neverFiniteValues: [Float?] = []
    var shownTimes: [Float?] = []
    for time in Self.frameTimesSeconds {
      _ = try session.snapshot(timeSeconds: time)
      let floats = session.currentValues().floats
      neverFiniteValues.append(floats[Self.neverFiniteID])
      shownTimes.append(floats[Self.timeShownID])
    }

    #expect(neverFiniteValues == Self.frameTimesSeconds.map { _ in Self.unwrittenFloat })
    #expect(shownTimes == Self.frameTimesSeconds.map { Float($0) })
  }
}
