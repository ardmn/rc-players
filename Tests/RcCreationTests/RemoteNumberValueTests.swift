@_spi(RemoteComposeController) import RcNativePlayerCore
import RcWireOperations
import Testing

@testable import RcCreation

/// What a number is as a Swift value: its size, its equality and its arithmetic on constants.
@Suite struct RemoteNumberValueTests {
  #if _pointerBitWidth(_64)
    @Test func anOptionalNumberIsNoLargerThanANumber() {
      #expect(MemoryLayout<RemoteFloat?>.size <= MemoryLayout<RemoteFloat>.size)
    }
  #endif

  private static let everySignAndExponent: ClosedRange<UInt32> = 0...0x1FF  // lint-ok: nine bits
  private static let fractionBitCount: UInt32 = 23
  private static let quietBit: UInt32 = 1 << (fractionBitCount - 1)
  private static let fullFraction: UInt32 = (1 << fractionBitCount) - 1

  /// Every sign and exponent, with the lowest and highest bits of the fraction set and clear.
  private static let sampledBitPatterns: [UInt32] = everySignAndExponent.flatMap {
    signAndExponent in
    [0, 1, 2, quietBit, quietBit | 1, fullFraction].map {
      signAndExponent << fractionBitCount | $0
    }
  }

  @Test func noConstantReadsAsNil() {
    for bits in Self.sampledBitPatterns {
      let constant = RemoteFloat(Float(bitPattern: bits))

      let optionalConstant: RemoteFloat? = constant

      #expect(optionalConstant != nil, "bits \(bits)")
      #expect(optionalConstant == constant, "bits \(bits)")
    }
  }

  @Test func noTwoConstantsOfDifferentBitsAreEqual() {
    let constants = Set(Self.sampledBitPatterns.map { RemoteFloat(Float(bitPattern: $0)) })

    #expect(constants.count == Self.sampledBitPatterns.count)
  }

  @Test func constantsOfTheSameBitsHashAlike() {
    for bits in Self.sampledBitPatterns {
      let first = RemoteFloat(Float(bitPattern: bits))
      let second = RemoteFloat(Float(bitPattern: bits))

      #expect(first == second, "bits \(bits)")
      #expect(first.hashValue == second.hashValue, "bits \(bits)")
    }
  }

  /// A document refers to a live number by a NaN holding its id, which a constant can also hold.
  @Test func aConstantWithTheBitsOfAReferenceIsNotTheLiveNumber() {
    let hourReference = Float(
      bitPattern: UInt32(bitPattern: IdEncoding.asNanBits(RemoteContextIds.idTimeInHr)))

    #expect(RemoteFloat(hourReference) != RemoteFloat(.hour))
  }

  /// Each result is IEEE 754 binary32 arithmetic, rounded to nearest even.
  @Test(arguments: [
    ConstantArithmetic("a sum", RemoteFloat(1.5) + 2.25, equals: 3.75),
    ConstantArithmetic("a sum rounded to Float", RemoteFloat(16_777_216) + 1, equals: 16_777_216),
    ConstantArithmetic(
      "a sum over the range",
      RemoteFloat(Float.greatestFiniteMagnitude) + RemoteFloat(Float.greatestFiniteMagnitude),
      equals: .infinity),
    ConstantArithmetic("a difference", RemoteFloat(1.5) - 2.25, equals: -0.75),
    ConstantArithmetic("a product", RemoteFloat(1.5) * -2, equals: -3),
    ConstantArithmetic("a product that is minus zero", RemoteFloat(0) * -1, equals: -0.0),
    ConstantArithmetic("a quotient rounded to Float", RemoteFloat(1) / 3, equals: 0x1.555556p-2),
    ConstantArithmetic("a quotient by zero", RemoteFloat(1) / 0, equals: .infinity),
    ConstantArithmetic(
      "a quotient by minus zero", RemoteFloat(1) / RemoteFloat(-0.0), equals: -.infinity),
    ConstantArithmetic("a remainder", RemoteFloat(-5.5) % 2, equals: -1.5),
    ConstantArithmetic("a minimum", .min(1.5, -2), equals: -2),
    ConstantArithmetic("a maximum", .max(1.5, -2), equals: 1.5),
    ConstantArithmetic("a magnitude", RemoteFloat(-1.5).magnitude, equals: 1.5),
    ConstantArithmetic("a value clamped from above", RemoteFloat(9).clamped(to: -1...2), equals: 2),
    ConstantArithmetic(
      "a value clamped from below", RemoteFloat(-9).clamped(to: -1...2), equals: -1),
    ConstantArithmetic("a negated zero", -RemoteFloat(0), equals: -0.0),
  ])
  func arithmeticOnConstantsIsAConstant(_ arithmetic: ConstantArithmetic) {
    #expect(arithmetic.computed == RemoteFloat(arithmetic.expected))
  }

  /// Each expected pair is the arithmetic on 4 and on -5; a remainder has the dividend's sign.
  @Test(arguments: [
    LiveArithmetic("x + 2", { $0 + 2 }, shows: ["6.0", "-3.0"]),
    LiveArithmetic("x + 0", { $0 + 0 }, shows: ["4.0", "-5.0"]),
    LiveArithmetic("2 - x", { 2 - $0 }, shows: ["-2.0", "7.0"]),
    LiveArithmetic("x * 1", { $0 * 1 }, shows: ["4.0", "-5.0"]),
    LiveArithmetic("x * x", { $0 * $0 }, shows: ["16.0", "25.0"]),
    LiveArithmetic("10 / x", { 10 / $0 }, shows: ["2.5", "-2.0"]),
    LiveArithmetic("x % 3", { $0 % 3 }, shows: ["1.0", "-2.0"]),
    LiveArithmetic("min(x, 1)", { .min($0, 1) }, shows: ["1.0", "-5.0"]),
    LiveArithmetic("max(1, x)", { .max(1, $0) }, shows: ["4.0", "1.0"]),
    LiveArithmetic("|x|", { $0.magnitude }, shows: ["4.0", "5.0"]),
    LiveArithmetic("x clamped", { $0.clamped(to: -1...2) }, shows: ["2.0", "-1.0"]),
    LiveArithmetic("-x", { -$0 }, shows: ["-4.0", "5.0"]),
  ])
  func arithmeticOnALiveNumberStaysLive(_ arithmetic: LiveArithmetic) throws {
    let operand = RemoteVariable("operand", default: 4.0)
    let computed = arithmetic.compute(RemoteFloat(operand))
    let document = RemoteDocument(width: 100, height: 100) {
      RemoteText("\(computed, decimals: 1)")
    }
    let session = try NativeSwiftDocumentSession.open(data: document.encodedData())

    let textAtFour = try session.allNodeTexts()
    #expect(session.setFloat(-5, for: operand.name))
    let textAtMinusFive = try session.allNodeTexts()

    #expect(textAtFour + textAtMinusFive == arithmetic.expectedTexts)
  }

  /// Every kind of number, and those that differ from another in one part only.
  private static func numbersOfEveryKind(
    scrolledBy position: RemoteScrollPosition, _ otherPosition: RemoteScrollPosition
  ) -> [RemoteFloat] {
    let level = RemoteFloat(RemoteVariable("level", default: 1.0))
    let otherName = RemoteFloat(RemoteVariable("other", default: 1.0))
    let otherDefault = RemoteFloat(RemoteVariable("level", default: 2.0))
    let wholeLevel = RemoteInt(truncating: level)
    return [
      1, 2, level, otherName, otherDefault, RemoteFloat(.hour), RemoteFloat(.secondOfHour),
      position.offset, position.maximumOffset, otherPosition.offset,
      RemoteFloat(wholeLevel), RemoteFloat(wholeLevel + 1),
      level.magnitude, level.sign(), otherName.magnitude,
      level + 1, level - 1, level + 2, otherName + 1, 1 + level, (level + 1).magnitude,
      RemoteFloat(node: .measured(.canvasSize(.width))),
      RemoteFloat(node: .measured(.canvasSize(.height))),
    ]
  }

  @Test func aNumberEqualsOnlyTheOneMadeAlike() {
    let (position, otherPosition) = (RemoteScrollPosition(), RemoteScrollPosition())
    let numbers = Self.numbersOfEveryKind(scrolledBy: position, otherPosition)
    let madeAgain = Self.numbersOfEveryKind(scrolledBy: position, otherPosition)

    for (index, number) in numbers.enumerated() {
      #expect(madeAgain.indices.filter { madeAgain[$0] == number } == [index])
      #expect(madeAgain[index].hashValue == number.hashValue)
    }
  }

  /// Two documents can give their states the same id.
  @Test func aStateOfAnotherDocumentIsAnotherNumber() {
    func state(_ id: Int32, of owner: RemoteStateOwner) -> RemoteFloat {
      RemoteFloat(
        node: .state(
          RemoteStateSlot(
            wireID: id, owner: owner, declaredAt: "Screen.swift:1", initial: .float(1))))
    }
    let (document, otherDocument) = (RemoteStateOwner(), RemoteStateOwner())
    let level = state(1, of: document)

    #expect(level == state(1, of: document))
    #expect(level.hashValue == state(1, of: document).hashValue)
    #expect(level != state(2, of: document))
    #expect(level != state(1, of: otherDocument))
  }

  /// Shapes of the same numbers, so only the kind of shape tells most of them apart.
  @Test func shapesOfDifferentKindsAreDifferent() {
    let (point, square) = (RemotePoint(x: 1, y: 1), RemoteRect(x: 1, y: 1, width: 1, height: 1))
    let shapes: [RemoteDrawShape] = [
      .rect(square), .roundedRect(square, cornerRadius: 1), .ellipse(in: square),
      .circle(center: point, radius: 1), .line(from: point, to: point),
      .arc(center: point, radius: 1, startAngle: 1, sweep: 1),
    ]

    for (index, shape) in shapes.enumerated() {
      #expect(shapes.indices.filter { shapes[$0] == shape } == [index])
    }
  }

  struct ConstantArithmetic: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let computed: RemoteFloat
    let expected: Float

    init(_ testDescription: String, _ computed: RemoteFloat, equals expected: Float) {
      (self.testDescription, self.computed) = (testDescription, computed)
      self.expected = expected
    }
  }

  struct LiveArithmetic: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let compute: @Sendable (RemoteFloat) -> RemoteFloat
    let expectedTexts: [String]

    init(
      _ testDescription: String, _ compute: @escaping @Sendable (RemoteFloat) -> RemoteFloat,
      shows expectedTexts: [String]
    ) {
      (self.testDescription, self.compute) = (testDescription, compute)
      self.expectedTexts = expectedTexts
    }
  }
}
