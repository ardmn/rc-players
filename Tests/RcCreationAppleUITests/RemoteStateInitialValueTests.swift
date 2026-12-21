#if RemoteState
  import Foundation
  import RcCreation
  import RcCreationAppleUI
  import RcWireOperations
  import Testing

  /// A state's initial value is what it holds when the document loads, as SwiftUI reads a `State`'s
  /// initial value once, when the view is first inserted. Expected screens are what the same views,
  /// written with `@State`, show in NSHostingView on macOS 27.2.1.
  @Suite struct RemoteStateInitialValueTests {
    /// SwiftUI: a child's state seeded from its parent's state starts from the parent's value, then
    /// each changes on its own (3/3, then 7/3, then 7/4).
    @Test(arguments: [
      StateScenario(
        "a child state seeded from its parent's state starts equal to it", taps: [],
        texts: ["parent 3", "child 3"]
      ) { AnyRemoteView(SeedingParent()) },
      StateScenario(
        "writing the parent's state leaves the child's", taps: ["parent 3"],
        texts: ["parent 7", "child 3"]
      ) { AnyRemoteView(SeedingParent()) },
      StateScenario(
        "writing the child's state leaves the parent's", taps: ["parent 3", "child 3"],
        texts: ["parent 7", "child 4"]
      ) { AnyRemoteView(SeedingParent()) },
      // SwiftUI: `State(initialValue: "count \(seed)")` over `State(initialValue: 3)` reads
      // "count 3".
      StateScenario(
        "a title interpolating never-installed state starts as its text", taps: [],
        texts: ["count 3"]
      ) { AnyRemoteView(EditableTitle(TitleSeeds().counted)) },
      StateScenario(
        "an interpolated title state is written as any other", taps: ["count 3"],
        texts: ["updated"]
      ) { AnyRemoteView(EditableTitle(TitleSeeds().counted)) },
      StateScenario(
        "a title formatting a float to two decimals starts as its text", taps: [],
        texts: ["level 0.50"]
      ) { AnyRemoteView(EditableTitle(TitleSeeds().level)) },
      StateScenario(
        "a state seeded with the negation of its parent's Bool state starts negated", taps: [],
        texts: ["child on"]
      ) { AnyRemoteView(NegatingParent(isOff: false)) },
      StateScenario(
        "a state seeded with the negation of a true Bool state starts false", taps: [],
        texts: []
      ) { AnyRemoteView(NegatingParent(isOff: true)) },
      // AndroidX stores a loaded -0 as 0 (RemoteComposeState.java:294-305), so 1 / it is +inf.
      StateScenario(
        "a state seeded from -0 state reads it as AndroidX stores it", taps: [],
        texts: ["sign 1"]
      ) { AnyRemoteView(NegativeZeroParent()) },
      // AndroidX's SIGN takes a fractional difference to ±1 before its integer view is read
      // (androidx 4cd983e9, AnimatedFloatExpression.java:923; b11 ran it on the JVM).
      StateScenario(
        "a state seeded with x < 0 for x = -0.5 holds", taps: [], texts: ["outside"]
      ) { AnyRemoteView(OutsideUnitRange(-0.5, -0.5)) },
      StateScenario(
        "a state seeded with x > 1 for x = 1.5 holds", taps: [], texts: ["outside"]
      ) { AnyRemoteView(OutsideUnitRange(1.5, 1.5)) },
      StateScenario(
        "a state seeded with x outside 0...1 for x = 0.5 does not hold", taps: [],
        texts: ["inside"]
      ) { AnyRemoteView(OutsideUnitRange(0.5, 0.5)) },
      // SwiftUI: `State(initialValue: (x < 0) || (x > 1))` with x = NaN is false (b8 NanState).
      StateScenario(
        "a NaN variable read twice in an initial value is one variable", taps: [],
        texts: ["inside"]
      ) { AnyRemoteView(OutsideUnitRange(.nan, .nan)) },
      StateScenario(
        "NaN defaults of two payloads under one name are one variable", taps: [],
        texts: ["inside"]
      ) {
        AnyRemoteView(OutsideUnitRange(.nan, Double(Float(nan: 0x200, signaling: false))))
      },
      StateScenario(
        "0 and -0 defaults under one name are one variable, as when read directly", taps: [],
        texts: ["inside"]
      ) { AnyRemoteView(OutsideUnitRange(0, -0.0)) },
      StateScenario(
        "states seeded from host variables start from their defaults", taps: [],
        texts: ["host 5 1.50 Guest", "on"]
      ) { AnyRemoteView(HostSeeded()) },
    ])
    func initialValueIsTheValueAtLoad(_ scenario: StateScenario) throws {
      try scenario.expectScreenAfterTaps()
    }

    /// A number formatted into a state's initial text reads as the player formats the same number
    /// from storage: the player's `TEXT_FROM_FLOAT` is the reference.
    @Test(arguments: NumberText.cases)
    func formattedInitialTextMatchesThePlayer(_ numberText: NumberText) throws {
      let formattedByPlayer = try ControlSessionProbe(
        RemoteDocument.stateTestScreen { PlayerFormattedNumber(numberText: numberText) }
      ).texts()

      let folded = try ControlSessionProbe(
        RemoteDocument.stateTestScreen { FoldedNumberTitle(numberText: numberText) }
      ).texts()

      #expect(folded == formattedByPlayer)
    }

    /// Arithmetic over other states folds to what the player computes from the same storage: the
    /// player shows the expression, then a state seeded with it.
    @Test(arguments: SeedExpression.cases)
    func foldedInitialValueMatchesThePlayer(_ expression: SeedExpression) throws {
      let probe = try ControlSessionProbe(
        RemoteDocument.stateTestScreen { ComputedBesideSeeded(expression: expression) })

      let texts = try probe.texts()

      #expect(texts.count == 2)
      #expect(texts.first == texts.last)
    }

    /// A Bool state seeded with a float comparison starts as the player evaluates the same
    /// condition from storage, which is IEEE 754: any comparison with NaN is false.
    @Test(arguments: SeedComparison.cases)
    func foldedInitialComparisonMatchesThePlayer(_ comparison: SeedComparison) throws {
      let texts = try ControlSessionProbe(
        RemoteDocument.stateTestScreen { ComparisonBesideSeeded(comparison: comparison) }
      ).texts()

      #expect(
        texts == [
          SeedComparison.verdict("computed", comparison.holds),
          SeedComparison.verdict("seeded", comparison.holds),
        ])
    }

    /// What only the player knows while it plays cannot seed storage: installing such state is
    /// refused, naming the declaration.
    @Test(arguments: [
      RefusedState(
        testDescription: "an integer from the clock",
        error: .unsupportedContent(playTimeRefusal(declaredAt: ClockCount.declaredAt))
      ) { AnyRemoteView(ClockCount()) },
      RefusedState(
        testDescription: "a float from the clock",
        error: .unsupportedContent(playTimeRefusal(declaredAt: ClockLevel.declaredAt))
      ) { AnyRemoteView(ClockLevel()) },
      RefusedState(
        testDescription: "text formatting the clock",
        error: .unsupportedContent(playTimeRefusal(declaredAt: ClockTitle.declaredAt))
      ) { AnyRemoteView(ClockTitle()) },
      RefusedState(
        testDescription: "a clock after literal text",
        error: .unsupportedContent(playTimeRefusal(declaredAt: SeededTitle.declaredAt))
      ) { AnyRemoteView(SeededTitle("Hour " + RemoteString(RemoteFloat(.hour)))) },
      RefusedState(
        testDescription: "a clock before literal text",
        error: .unsupportedContent(playTimeRefusal(declaredAt: SeededTitle.declaredAt))
      ) { AnyRemoteView(SeededTitle(RemoteString(RemoteFloat(.hour)) + " h")) },
      RefusedState(
        testDescription: "a sum with a scroll position on the right",
        error: .unsupportedContent(playTimeRefusal(declaredAt: SeededTitle.declaredAt))
      ) { AnyRemoteView(SeededTitle(RemoteString(1 + RemoteScrollPosition().offset))) },
      RefusedState(
        testDescription: "a division with a canvas size on the left",
        error: .unsupportedContent(playTimeRefusal(declaredAt: SeededTitle.declaredAt))
      ) { () -> AnyRemoteView in
        var width: RemoteFloat = 0
        _ = RemoteCanvas { _, size in width = size.width }
        return AnyRemoteView(SeededTitle(RemoteString(width / 2)))
      },
    ])
    func valueOnlyThePlayerKnowsIsRefused(_ refused: RefusedState) {
      refused.expectRefusal()
    }

    /// An initial value is checked as the same expression written directly is: number formats,
    /// non-finite literals.
    @Test(arguments: [
      // `invalidNumberFormat` documents digit counts of 0...16 (RemoteDocument.swift).
      RefusedState(
        testDescription: "a negative number of integer digits",
        error: .invalidNumberFormat(integerDigits: -1, decimals: 1)
      ) { AnyRemoteView(SeededTitle("\(RemoteFloat(7.5), decimals: 1, integerDigits: -1)")) },
      RefusedState(
        testDescription: "more integer digits than a float holds",
        error: .invalidNumberFormat(integerDigits: 17, decimals: 1)
      ) { AnyRemoteView(SeededTitle("\(RemoteFloat(7.5), decimals: 1, integerDigits: 17)")) },
      RefusedState(
        testDescription: "the largest number of integer digits",
        error: .invalidNumberFormat(integerDigits: .max, decimals: 1)
      ) { AnyRemoteView(SeededTitle("\(RemoteFloat(7.5), decimals: 1, integerDigits: .max)")) },
      RefusedState(
        testDescription: "a negative number of decimals",
        error: .invalidNumberFormat(integerDigits: 9, decimals: -1)
      ) { AnyRemoteView(SeededTitle("\(RemoteFloat(1.5), decimals: -1)")) },
      RefusedState(
        testDescription: "more decimals than a float holds",
        error: .invalidNumberFormat(integerDigits: 9, decimals: 17)
      ) { AnyRemoteView(SeededTitle("\(RemoteFloat(1.5), decimals: 17)")) },
      RefusedState(
        testDescription: "the largest number of decimals",
        error: .invalidNumberFormat(integerDigits: 9, decimals: .max)
      ) { AnyRemoteView(SeededTitle("\(RemoteFloat(1.5), decimals: .max)")) },
      RefusedState(
        testDescription: "one variable with two defaults",
        error: .conflictingVariable(name: "x")
      ) {
        AnyRemoteView(
          SeededTitle(
            "\(RemoteInt(RemoteVariable("x", default: 1)) + RemoteInt(RemoteVariable("x", default: 2)))"
          ))
      },
      RefusedState(
        testDescription: "one float variable with two defaults",
        error: .conflictingVariable(name: "level")
      ) {
        AnyRemoteView(
          SeededTitle(
            "\(RemoteFloat(RemoteVariable("level", default: 0.5)) + RemoteFloat(RemoteVariable("level", default: 1.5)))"
          ))
      },
      RefusedState(
        testDescription: "one text variable with two defaults",
        error: .conflictingVariable(name: "name")
      ) {
        AnyRemoteView(
          SeededTitle(
            RemoteString(RemoteVariable("name", default: "Ada"))
              + RemoteString(RemoteVariable("name", default: "Bo"))))
      },
      // b8: the folded read comes first, then a read declares the name with another default.
      RefusedState(
        testDescription: "a variable folded first, then read with another default",
        error: .conflictingVariable(name: "count")
      ) {
        AnyRemoteView(
          RemoteVStack {
            SeededTitle("child \(RemoteInt(RemoteVariable("count", default: 3)))")
            RemoteText("host \(RemoteInt(RemoteVariable("count", default: 8)))")
          })
      },
      RefusedState(
        testDescription: "a NaN default, then a finite one, folded",
        error: .conflictingVariable(name: "x")
      ) { AnyRemoteView(OutsideUnitRange(.nan, 1)) },
      RefusedState(
        testDescription: "a finite default, then a NaN one, folded",
        error: .conflictingVariable(name: "x")
      ) { AnyRemoteView(OutsideUnitRange(1, .nan)) },
      RefusedState(
        testDescription: "a variable read elsewhere with another default",
        error: .conflictingVariable(name: "count")
      ) {
        AnyRemoteView(
          RemoteVStack {
            RemoteText("host \(RemoteInt(RemoteVariable("count", default: 3)))")
            SeededTitle("child \(RemoteInt(RemoteVariable("count", default: 8)))")
          })
      },
      RefusedState(testDescription: "a NaN literal in the text", error: .nonFiniteValue) {
        AnyRemoteView(SeededTitle("\(RemoteFloat(Float.nan))"))
      },
      RefusedState(testDescription: "an infinite literal in the text", error: .nonFiniteValue) {
        AnyRemoteView(SeededTitle("\(RemoteFloat(Float.infinity))"))
      },
    ])
    func initialValueIsCheckedAsWritingItIs(_ refused: RefusedState) {
      refused.expectRefusal()
    }

    /// A variable's name fixes its kind, whichever read comes first: an enum case, another enum's
    /// case, 1, `true` and `.visible` all write 1, yet only the same declaration matches.
    @Test(arguments: [false, true])
    func sameWireIntegerDoesNotEraseTheDeclaration(foldFirst: Bool) throws {
      enum Tab: RemoteStateValue { case home, settings }
      enum Sort: RemoteStateValue { case oldest, newest }
      let tab = RemoteInt(RemoteVariable("choice", default: Tab.settings))
      let sort = RemoteInt(RemoteVariable("choice", default: Sort.newest))
      let number = RemoteInt(RemoteVariable("choice", default: 1))
      let flag = RemoteBool(RemoteVariable("choice", default: true))
      let visibility = RemoteVariable("choice", default: RemoteVisibility.visible)
      let conflict = RemoteEncodingError.conflictingVariable(name: "choice")

      func document(_ seed: RemoteInt, _ other: some RemoteView) -> RemoteDocument {
        RemoteDocument.stateTestScreen {
          RemoteVStack {
            if foldFirst {
              SeededCount(seed)
              other
            } else {
              other
              SeededCount(seed)
            }
          }
        }
      }

      let matching = try ControlSessionProbe(document(tab, RemoteText("\(tab)")))
      #expect(try matching.texts() == ["1", "1"])
      #expect(throws: conflict) { try document(tab, RemoteText("\(sort)")).encode() }
      #expect(throws: conflict) { try document(tab, RemoteText("\(number)")).encode() }
      #expect(throws: conflict) {
        try document(number, RemoteText("Flag").visible(if: flag)).encode()
      }
      #expect(throws: conflict) {
        try document(number, RemoteText("Label").visibility(visibility)).encode()
      }
    }

    /// The wire carries signed 32-bit integers (AndroidX 4cd983e99fe1 `WireBuffer.java:455`,
    /// `writeInt(int)`): one past either end is refused, as a literal and as a host default,
    /// folded into a state's initial value or read directly.
    @Test(arguments: [Int64(Int32.min) - 1, Int64(Int32.max) + 1])
    func integerOutsideTheWireRangeIsRefused(_ candidate: Int64) {
      // A 32-bit Int has no values outside the wire range.
      guard let integer = Int(exactly: candidate) else { return }
      let uninstalled = RemoteState(wrappedValue: RemoteInt(integer))
      let host = RemoteInt(RemoteVariable("seed", default: integer))
      let refusal = RemoteEncodingError.integerOutOfRange(integer)

      #expect(throws: refusal) {
        try RemoteDocument.stateTestScreen {
          RemoteSwitch(uninstalled.wrappedValue, in: 0..<1) { _ in RemoteText("Zero") }
        }.encode()
      }
      #expect(throws: refusal) {
        try RemoteDocument.stateTestScreen { SeededCount(RemoteInt(integer)) }.encode()
      }
      #expect(throws: refusal) {
        try RemoteDocument.stateTestScreen { SeededCount(host) }.encode()
      }
      #expect(throws: refusal) {
        try RemoteDocument.stateTestScreen {
          RemoteSwitch(host, in: 0..<1) { _ in RemoteText("Zero") }
        }.encode()
      }
    }

    /// A variable only an initial value reads is checked but not declared: only the folded value
    /// reaches the wire, so the document is the one a literal initial writes. 5000 such states would
    /// pass AndroidX's 10000 state ids if each variable took ids of its own.
    @Test func variableReadOnlyByAnInitialAddsNothingToTheDocument() throws {
      let stateCount = 5000

      let variableSeeded = try RemoteDocument.stateTestScreen {
        RemoteForEach(0..<stateCount) { index in
          SeededTitle("\(RemoteInt(RemoteVariable("seed\(index)", default: 7)))")
        }
      }.encode()
      let literalSeeded = try RemoteDocument.stateTestScreen {
        RemoteForEach(0..<stateCount) { _ in SeededTitle("\(RemoteInt(7))") }
      }.encode()

      #expect(variableSeeded == literalSeeded)
    }

    /// A variable default too large for a float folds through `clamped` to 1; the default itself,
    /// infinite as a float, is not written, so the player opens the document.
    @Test func unwrittenVariableDefaultOnlyItsFoldedValueReachesThePlayer() throws {
      let clampedFromHuge = RemoteFloat(
        RemoteVariable("x", default: Double.greatestFiniteMagnitude)
      )
      .clamped(to: 0...1)

      let folded = RemoteDocument.stateTestScreen { SeededLevel(clampedFromHuge) }
      let literal = RemoteDocument.stateTestScreen { SeededLevel(1) }

      #expect(try folded.encode() == literal.encode())
      #expect(try ControlSessionProbe(folded).texts() == ["level 1.00"])
    }

    /// A text variable only an initial value reads adds nothing either: the document is the one
    /// the literal default writes (b10).
    @Test func textVariableReadOnlyByAnInitialAddsNothingToTheDocument() throws {
      let hostName = RemoteString(RemoteVariable("hostName", default: "Guest"))

      let folded = RemoteDocument.stateTestScreen { SeededTitle(hostName) }
      let literal = RemoteDocument.stateTestScreen { SeededTitle("Guest") }

      #expect(try folded.encode() == literal.encode())
    }

    /// A float variable folded first and read later with the other zero is declared with the folded
    /// read's default, as a text variable keeps its first read's spelling.
    @Test func floatVariableFoldedFirstIsDeclaredWithItsDefault() throws {
      let folded = RemoteFloat(RemoteVariable("x", default: -0.0))
      let read = RemoteFloat(RemoteVariable("x", default: 0.0))
      let document = RemoteDocument.stateTestScreen {
        RemoteVStack {
          SeededLevel(folded)
          RemoteText("\(read, decimals: 1)")
        }
      }

      let operations = try WireDocument.load(from: document.encode()).operations
      let variableID = operations.compactMap { operation -> Int32? in
        if case .namedVariable(let variable) = operation, variable.name == "x" {
          variable.varId
        } else {
          nil
        }
      }
      let declaredDefaults = operations.compactMap { operation -> UInt32? in
        if case .floatConstant(let constant) = operation, variableID.contains(constant.id) {
          constant.value.bitPattern
        } else {
          nil
        }
      }

      #expect(declaredDefaults == [(-0.0 as Float).bitPattern])
    }

    /// A sum of host variables folds to what the player computes for the same sum written
    /// directly: 100 terms each defaulting to 1 show "100" both ways.
    @Test func sumFoldsAsThePlayerComputesIt() throws {
      let sum = Self.sum(ofOnes: 100)

      let computed = try ControlSessionProbe(
        RemoteDocument.stateTestScreen { RemoteText("\(sum)") }
      ).texts()
      let folded = try ControlSessionProbe(
        RemoteDocument.stateTestScreen { SeededCount(sum) }
      ).texts()

      #expect(computed == ["100"])
      #expect(folded == computed)
    }

    /// The fold keeps no recursion: a sum far deeper than a recursive fold survives on a small
    /// stack folds to its arithmetic sum.
    @Test func deepSumFoldsToItsArithmeticSum() throws {
      let termCount = Self.termCountBeyondRecursiveEquality

      let folded = try Self.onThread(stackBytes: Self.largeStackBytes) {
        let sum = Self.sum(ofOnes: termCount)
        return try Self.onThread(stackBytes: Self.smallStackBytes) {
          try ControlSessionProbe(RemoteDocument.stateTestScreen { SeededCount(sum) }).texts()
        }
      }

      #expect(folded == ["\(termCount)"])
    }

    /// The folds that compare two trees (`a != a` is false) keep no recursion either: two equal
    /// deep sums are one value, so a condition on their `!=` shows its else branch.
    @Test func comparingTwoEqualDeepSumsDoesNotRecurse() throws {
      let termCount = Self.termCountBeyondRecursiveEquality

      let shown = try Self.onThread(stackBytes: Self.largeStackBytes) {
        let left = Self.sum(ofOnes: termCount)
        let right = Self.sum(ofOnes: termCount)
        return try Self.onThread(stackBytes: Self.smallStackBytes) {
          let unequal = left != right
          return try ControlSessionProbe(
            RemoteDocument.stateTestScreen {
              RemoteIf(unequal) {
                RemoteText("unequal")
              } else: {
                RemoteText("equal")
              }
            }
          ).texts()
        }
      }

      #expect(shown == ["equal"])
    }

    /// Runs `body` on a new thread with the given stack and returns its result. A tree is built
    /// and released on a large stack, as releasing a node recurses through its children.
    private static func onThread<Output: Sendable>(
      stackBytes: Int, _ body: @escaping @Sendable () throws -> Output
    ) throws -> Output {
      let outcome = ThreadOutcome<Output>()
      let done = DispatchSemaphore(value: 0)
      let thread = Thread {
        outcome.result = Result { try body() }
        done.signal()
      }
      thread.stackSize = stackBytes
      thread.start()
      done.wait()
      return try #require(outcome.result).get()
    }

    /// The result a thread hands back, read after the thread signals it is done.
    private final class ThreadOutcome<Output>: @unchecked Sendable {
      var result: Result<Output, any Error>?
    }

    private static let bytesPerKiB = 1_024
    private static let bytesPerMiB = 1_024 * bytesPerKiB
    /// Holds the deep trees while they are built and released: 64 MiB.
    private static let largeStackBytes = 64 * bytesPerMiB
    /// The stack the compared or folded sums run on: 512 KiB, where a recursive `==` of the nodes
    /// overflows at about 650 terms in Debug (measured with `sum == sum`).
    private static let smallStackBytes = 512 * bytesPerKiB
    /// Far past what a recursive `==` of the nodes survives on `smallStackBytes`, in Debug,
    /// Release and under sanitizers alike.
    private static let termCountBeyondRecursiveEquality = 20_000

    /// `termCount` reads of host variable "term", defaulting to 1, added left to right.
    private static func sum(ofOnes termCount: Int) -> RemoteInt {
      let term = RemoteInt(RemoteVariable("term", default: 1))
      return (0..<termCount).reduce(RemoteInt(0)) { partialSum, _ in partialSum + term }
    }

    /// A float initial value folding to NaN or an infinity is refused: the format has no such
    /// constant, as AndroidX reads a NaN's low bits as an id (androidx 4cd983e9, Utils.java:44-47)
    /// and the player rejects an infinite one (b10).
    @Test(arguments: NonFiniteSeed.allCases)
    func initialValueFoldingToANonFiniteFloatIsRefused(_ seed: NonFiniteSeed) {
      let document = RemoteDocument.stateTestScreen { SeededLevel(seed.level) }

      #expect(throws: RemoteEncodingError.nonFiniteValue) { try document.encode() }
    }

    /// Storage another document declared means nothing here, read directly or through another
    /// state's initial value.
    @Test(arguments: ForeignSeed.allCases)
    func stateSeededFromAnotherDocumentsStorageIsRefused(_ kind: ForeignSeed) throws {
      let capture = StorageCapture()
      _ = try RemoteDocument.stateTestScreen { StorageOwner(capture: capture) }.encode()
      let seed = try #require(capture.text(of: kind))

      let refusal =
        "RemoteState declared at \(StorageOwner.declaredAt(kind)) was installed by another document"
      #expect(throws: RemoteEncodingError.unsupportedContent(refusal)) {
        try RemoteDocument.stateTestScreen { SeededTitle(seed) }.encode()
      }
    }
  }

  /// Which kind of storage another document's state seeds from.
  enum ForeignSeed: CaseIterable, Sendable { case integer, float, text }

  /// What a ``StorageOwner`` read while one document was encoded, on the writer's thread.
  private final class StorageCapture: @unchecked Sendable {
    var count: RemoteInt?
    var level: RemoteFloat?
    var name: RemoteString?

    /// Text over the captured storage of `kind`.
    func text(of kind: ForeignSeed) -> RemoteString? {
      switch kind {
      case .integer: count.map { "\($0 + 1)" }
      case .float: level.map { "\($0 * 2, decimals: 1)" }
      case .text: name.map { "\($0)!" }
      }
    }
  }

  /// A view with storage of each kind, handing it out as it is encoded.
  private struct StorageOwner: RemoteView {
    static let countDeclaredAt = "\(#fileID):\(#line + 1)"
    @RemoteState private var count = 7
    static let levelDeclaredAt = "\(#fileID):\(#line + 1)"
    @RemoteState private var level = RemoteFloat(0.5)
    static let nameDeclaredAt = "\(#fileID):\(#line + 1)"
    @RemoteState private var name: RemoteString = "Ada"
    let capture: StorageCapture

    /// Where the storage of `kind` is declared.
    static func declaredAt(_ kind: ForeignSeed) -> String {
      switch kind {
      case .integer: countDeclaredAt
      case .float: levelDeclaredAt
      case .text: nameDeclaredAt
      }
    }

    var body: some RemoteView {
      (capture.count, capture.level, capture.name) = (count, level, name)
      return RemoteText("\(count) \(level) \(name)")
    }
  }

  /// The refusal of a state declared at `declaredAt` that starts from a value the player computes.
  private func playTimeRefusal(declaredAt: String) -> String {
    "RemoteState declared at \(declaredAt) starts from a time-varying value (the clock, a "
      + "canvas's size or a scroll position) that no document operation captures at load"
  }

  /// The storage an expression reads: integers at the edges of 32 bits and of a float's precision,
  /// floats including one past
  /// 32 bits and both signed zeros, and a text.
  struct SeedOperands {
    let small: RemoteInt
    let negative: RemoteInt
    let zero: RemoteInt
    let largest: RemoteInt
    let smallest: RemoteInt
    /// 2^24 + 1, the first integer a float cannot hold.
    let beyondFloatPrecision: RemoteInt
    let fraction: RemoteFloat
    let beyondInt32: RemoteFloat
    let positiveZero: RemoteFloat
    let negativeZero: RemoteFloat
    let name: RemoteString
  }

  /// An expression over installed storage, shown as text.
  struct SeedExpression: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let text: @Sendable (SeedOperands) -> RemoteString

    init(_ testDescription: String, text: @escaping @Sendable (SeedOperands) -> RemoteString) {
      self.testDescription = testDescription
      self.text = text
    }

    static let cases: [SeedExpression] = [
      SeedExpression("a sum") { "\($0.small + $0.negative)" },
      SeedExpression("a difference") { "\($0.negative - $0.small)" },
      // A float holds 24 bits of an integer, so the low digits show the wrapped product.
      SeedExpression("a product that wraps past 32 bits") {
        "\($0.largest * $0.small % 1000)"
      },
      SeedExpression("a sum that wraps past 32 bits") { "\($0.largest + $0.small)" },
      SeedExpression("a truncating quotient") { "\($0.small / $0.negative)" },
      SeedExpression("a quotient by zero") { "\($0.small / $0.zero)" },
      SeedExpression("a remainder") { "\($0.small % $0.negative)" },
      SeedExpression("a remainder by zero") { "\($0.small % $0.zero)" },
      SeedExpression("a minimum and maximum") {
        "\(RemoteInt.min($0.small, $0.negative)) \(RemoteInt.max($0.small, $0.negative))"
      },
      SeedExpression("the magnitude of the smallest integer") { "\($0.smallest.magnitude)" },
      SeedExpression("signs") { "\($0.negative.signum()) \($0.zero.signum())" },
      SeedExpression("a float over an integer") {
        "\(RemoteFloat($0.small) / 3, decimals: 4)"
      },
      SeedExpression("an integer truncated from a float") {
        "\(RemoteInt(truncating: $0.fraction * 7))"
      },
      // The integer view saturates at Int32.max; the remainder keeps its low digits exact.
      // The player reads the integer's own storage back, not its float, so the low digit is exact.
      SeedExpression("an integer read back through its float") {
        "\(RemoteInt(truncating: RemoteFloat($0.beyondFloatPrecision)) % 100)"
      },
      SeedExpression("an integer from a float past 32 bits") {
        "\(RemoteInt(truncating: $0.beyondInt32) % 100)"
      },
      // The sign of the infinity 1 / ±0 gives, clamped to ±1, shows which zero was chosen.
      SeedExpression("the minimum of 0 and -0") {
        "\((1 / RemoteFloat.min($0.positiveZero, $0.negativeZero)).clamped(to: -1...1))"
      },
      SeedExpression("the maximum of 0 and -0") {
        "\((1 / RemoteFloat.max($0.positiveZero, $0.negativeZero)).clamped(to: -1...1))"
      },
      SeedExpression("float arithmetic") {
        "\(($0.fraction - 2) * $0.fraction + 1, decimals: 3)"
      },
      SeedExpression("a float remainder") { "\(RemoteFloat(7.5) % $0.fraction, decimals: 2)" },
      SeedExpression("a float minimum") { "\(RemoteFloat.min($0.fraction, -1), decimals: 1)" },
      SeedExpression("a float maximum") { "\(RemoteFloat.max($0.fraction, 1), decimals: 1)" },
      SeedExpression("a magnitude") { "\((-$0.fraction).magnitude, decimals: 2)" },
      SeedExpression("text joined with stored text") { "\($0.name), \($0.small) left" },
    ]
  }

  /// Float and Bool storage a condition reads.
  struct SeedComparisonOperands {
    let zero: RemoteFloat
    let one: RemoteFloat
    let level: RemoteFloat
    let isOn: RemoteBool
  }

  /// A condition over installed storage, and what IEEE 754 says it is.
  struct SeedComparison: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let holds: Bool
    let condition: @Sendable (SeedComparisonOperands) -> RemoteBool

    /// What a reader of the condition shows, under `source`, when the condition is `isTrue`.
    static func verdict(_ source: String, _ isTrue: Bool) -> String {
      "\(source) \(isTrue ? "yes" : "no")"
    }

    static let cases: [SeedComparison] = [
      // 0 / 0 is NaN.
      SeedComparison(testDescription: "NaN at most a number", holds: false) {
        $0.zero / $0.zero <= $0.level
      },
      SeedComparison(testDescription: "a number at least NaN", holds: false) {
        $0.level >= $0.zero / $0.zero
      },
      // 1 / 0 and 2.5 / 0 are +infinity, computed, from two different expressions.
      SeedComparison(testDescription: "infinity at most infinity", holds: true) {
        $0.one / $0.zero <= $0.level / $0.zero
      },
      SeedComparison(testDescription: "infinity below infinity", holds: false) {
        $0.one / $0.zero < $0.level / $0.zero
      },
      SeedComparison(testDescription: "a float comparison and a Bool, both true", holds: true) {
        $0.level <= 3 && $0.isOn
      },
      SeedComparison(testDescription: "a float comparison with NaN and a Bool", holds: false) {
        $0.zero / $0.zero <= $0.level && $0.isOn
      },
      SeedComparison(testDescription: "a float comparison with NaN or a Bool", holds: true) {
        $0.zero / $0.zero <= $0.level || $0.isOn
      },
    ]
  }

  /// The player's own answer for a condition over storage, then a state that starts from it.
  private struct ComparisonBesideSeeded: RemoteView {
    let comparison: SeedComparison
    @RemoteState private var zero = RemoteFloat(0)
    @RemoteState private var one = RemoteFloat(1)
    @RemoteState private var level = RemoteFloat(2.5)
    @RemoteState private var isOn = true

    var body: some RemoteView {
      let condition = comparison.condition(
        SeedComparisonOperands(zero: zero, one: one, level: level, isOn: isOn))
      RemoteVStack(spacing: 0) {
        RemoteIf(condition) {
          RemoteText(SeedComparison.verdict("computed", true))
        } else: {
          RemoteText(SeedComparison.verdict("computed", false))
        }
        SeededVerdict(seed: condition)
      }
    }
  }

  private struct SeededVerdict: RemoteView {
    @RemoteState private var verdict: RemoteBool

    init(seed: RemoteBool) { _verdict = RemoteState(wrappedValue: seed) }

    var body: some RemoteView {
      RemoteIf(verdict) {
        RemoteText(SeedComparison.verdict("seeded", true))
      } else: {
        RemoteText(SeedComparison.verdict("seeded", false))
      }
    }
  }

  /// The player's own text for an expression over storage, then a state that starts from it.
  private struct ComputedBesideSeeded: RemoteView {
    let expression: SeedExpression
    @RemoteState private var small = 7
    @RemoteState private var negative = -3
    @RemoteState private var zero = 0
    @RemoteState private var largest = RemoteInt(Int(Int32.max))
    @RemoteState private var smallest = RemoteInt(Int(Int32.min))
    @RemoteState private var beyondFloatPrecision = RemoteInt(
      (1 << (Float.significandBitCount + 1)) + 1)
    @RemoteState private var fraction = RemoteFloat(2.5)
    @RemoteState private var beyondInt32 = RemoteFloat(3_000_000_000.0)
    @RemoteState private var positiveZero = RemoteFloat(0.0)
    @RemoteState private var negativeZero = RemoteFloat(-0.0)
    @RemoteState private var name: RemoteString = "Ada"

    var body: some RemoteView {
      let text = expression.text(
        SeedOperands(
          small: small, negative: negative, zero: zero, largest: largest, smallest: smallest,
          beyondFloatPrecision: beyondFloatPrecision, fraction: fraction, beyondInt32: beyondInt32,
          positiveZero: positiveZero,
          negativeZero: negativeZero, name: name))
      RemoteVStack(spacing: 0) {
        RemoteText(text)
        SeededTitle(text)
      }
    }
  }

  /// A float expression over host variables that folds to a value no float constant holds.
  enum NonFiniteSeed: CaseIterable, Sendable {
    case zeroOverZero, oneOverZero, minusOneOverZero, idBoxingDefault

    var level: RemoteFloat {
      let zero = RemoteFloat(RemoteVariable("zero", default: 0.0))
      return switch self {
      case .zeroOverZero: zero / zero
      case .oneOverZero: 1 / zero
      case .minusOneOverZero: -1 / zero
      // A NaN whose payload AndroidX reads as id 42 (u9), read only by the initial value.
      case .idBoxingDefault:
        RemoteFloat(RemoteVariable("boxed", default: Double(Float(nan: 42, signaling: false))))
      }
    }
  }

  /// An integer state shown as it starts.
  private struct SeededCount: RemoteView {
    @RemoteState private var count: RemoteInt

    init(_ seed: RemoteInt) { _count = RemoteState(wrappedValue: seed) }

    var body: some RemoteView { RemoteText("\(count)") }
  }

  /// A float state shown as it starts.
  private struct SeededLevel: RemoteView {
    @RemoteState private var level: RemoteFloat

    init(_ seed: RemoteFloat) { _level = RemoteState(wrappedValue: seed) }

    var body: some RemoteView { RemoteText("level \(level, decimals: 2)") }
  }

  /// A text state shown as it starts.
  struct SeededTitle: RemoteView {
    @RemoteState private var title: RemoteString

    static let declaredAt = "\(#fileID):\(#line + 1)"
    init(_ seed: RemoteString) { _title = RemoteState(wrappedValue: seed) }

    var body: some RemoteView { RemoteText(title) }
  }

  /// A number and the format a text gives it.
  struct NumberText: Sendable, CustomTestStringConvertible {
    let number: Float
    let decimals: Int
    let integerDigits: Int
    let zeroPadded: Bool

    var testDescription: String {
      "\(number), \(decimals) decimals, \(integerDigits) digits\(zeroPadded ? ", zero-padded" : "")"
    }

    /// Values across the formatter's branches: zero, signs, a fraction that rounds up, a long
    /// integer part that trims the fraction, a fraction below 0.001, one just below a rounding tie
    /// and integer parts cut to fit.
    static let cases: [NumberText] =
      [
        0, 1, -1, 0.5, FormatterInput.belowTieAtTwoDecimals, FormatterInput.moreDigitsThanShown,
        FormatterInput.negativeRoundingToZero, FormatterInput.fractionAfterFourDigits,
        FormatterInput.belowOneThousandth, FormatterInput.justBelowHundred,
        FormatterInput.beyondFloatPrecision, FormatterInput.negativeTieAtOneDecimal,
        FormatterInput.justBelowTieAtOneDecimal,
      ]
      .flatMap { number in
        [0, 1, 2, 4].map { decimals in
          NumberText(
            number: number, decimals: decimals,
            integerDigits: NumberParity.sweptIntegerDigits, zeroPadded: false)
        }
      }
      + [
        NumberText(number: 7, decimals: 0, integerDigits: 2, zeroPadded: true),
        NumberText(
          number: FormatterInput.integerPartCutToTwoDigits, decimals: 1, integerDigits: 2,
          zeroPadded: false),
        NumberText(number: -3.5, decimals: 2, integerDigits: 4, zeroPadded: true),
        NumberText(
          number: FormatterInput.fiveDigitIntegerPart, decimals: 6,
          integerDigits: NumberParity.sweptIntegerDigits, zeroPadded: false),
      ]
  }

  /// A number the player formats from installed float storage.
  private struct PlayerFormattedNumber: RemoteView {
    let numberText: NumberText
    @RemoteState private var stored: RemoteFloat

    init(numberText: NumberText) {
      self.numberText = numberText
      _stored = RemoteState(wrappedValue: RemoteFloat(numberText.number))
    }

    var body: some RemoteView {
      RemoteText(
        "\(stored, decimals: numberText.decimals, integerDigits: numberText.integerDigits, zeroPadded: numberText.zeroPadded)"
      )
    }
  }

  /// The same number formatted into a text state's initial value.
  private struct FoldedNumberTitle: RemoteView {
    @RemoteState private var title: RemoteString

    init(numberText: NumberText) {
      _title = RemoteState(
        wrappedValue:
          "\(RemoteFloat(numberText.number), decimals: numberText.decimals, integerDigits: numberText.integerDigits, zeroPadded: numberText.zeroPadded)"
      )
    }

    var body: some RemoteView { RemoteText(title) }
  }

  /// A parent whose state seeds its child's, each with a button that writes its own.
  private struct SeedingParent: RemoteView {
    /// What the parent's button writes.
    static let written = 7

    @RemoteState private var count = 3

    var body: some RemoteView {
      RemoteVStack(spacing: 0) {
        RemoteButton("parent \(count)", action: $count.set(to: RemoteInt(Self.written)))
        SeededChild(count)
      }
    }
  }

  private struct SeededChild: RemoteView {
    @RemoteState private var count: RemoteInt

    init(_ seed: RemoteInt) { _count = RemoteState(wrappedValue: seed) }

    var body: some RemoteView {
      RemoteButton("child \(count)", action: $count.set(to: count + 1))
    }
  }

  /// Never-installed states and titles interpolating them.
  private struct TitleSeeds: Sendable {
    let count = RemoteState(wrappedValue: RemoteInt(3))
    let fraction = RemoteState(wrappedValue: RemoteFloat(0.5))

    var counted: RemoteString { "count \(count.wrappedValue)" }
    var level: RemoteString { "level \(fraction.wrappedValue, decimals: 2)" }
  }

  /// A title state shown on a button that renames it.
  private struct EditableTitle: RemoteView {
    @RemoteState private var title: RemoteString

    init(_ seed: RemoteString) { _title = RemoteState(wrappedValue: seed) }

    var body: some RemoteView { RemoteButton(title, action: $title.set(to: "updated")) }
  }

  /// State seeded with whether variable `x` lies outside 0...1, read once with each default.
  private struct OutsideUnitRange: RemoteView {
    @RemoteState private var isOutside: RemoteBool

    init(_ firstDefault: Double, _ secondDefault: Double) {
      let first = RemoteFloat(RemoteVariable("x", default: firstDefault))
      let second = RemoteFloat(RemoteVariable("x", default: secondDefault))
      _isOutside = RemoteState(wrappedValue: (first < 0) || (second > 1))
    }

    var body: some RemoteView {
      RemoteIf(isOutside) {
        RemoteText("outside")
      } else: {
        RemoteText("inside")
      }
    }
  }

  /// A parent with -0 state seeding its child's with the sign of 1 / it.
  private struct NegativeZeroParent: RemoteView {
    @RemoteState private var zero = RemoteFloat(-0.0)

    var body: some RemoteView {
      SeededTitle("sign \(RemoteInt(truncating: (1 / zero).clamped(to: -1...1)))")
    }
  }

  /// A parent whose Bool state, negated, seeds its child's.
  private struct NegatingParent: RemoteView {
    @RemoteState private var isOff: RemoteBool

    init(isOff: Bool) { _isOff = RemoteState(wrappedValue: RemoteBool(isOff)) }

    var body: some RemoteView { NegatedChild(isOn: !isOff) }
  }

  private struct NegatedChild: RemoteView {
    @RemoteState private var isOn: RemoteBool

    init(isOn: RemoteBool) { _isOn = RemoteState(wrappedValue: isOn) }

    var body: some RemoteView { RemoteIf(isOn) { RemoteText("child on") } }
  }

  /// States of each kind starting from host variables, which a host may change later.
  private struct HostSeeded: RemoteView {
    @RemoteState private var count = RemoteInt(RemoteVariable("hostCount", default: 5))
    @RemoteState private var level = RemoteFloat(RemoteVariable("hostLevel", default: 1.5))
    @RemoteState private var name = RemoteString(RemoteVariable("hostName", default: "Guest"))
    @RemoteState private var isOn = RemoteBool(RemoteVariable("hostIsOn", default: true))

    var body: some RemoteView {
      RemoteVStack(spacing: 0) {
        RemoteText("host \(count) \(level, decimals: 2) \(name)")
        RemoteIf(isOn) { RemoteText("on") }
      }
    }
  }

  /// A counter starting from the clock.
  private struct ClockCount: RemoteView {
    static let declaredAt = "\(#fileID):\(#line + 1)"
    @RemoteState private var count = RemoteInt(.hour)

    var body: some RemoteView { RemoteText("\(count)") }
  }

  /// A level starting from the clock.
  private struct ClockLevel: RemoteView {
    static let declaredAt = "\(#fileID):\(#line + 1)"
    @RemoteState private var level = RemoteFloat(.hour)

    var body: some RemoteView { RemoteText("\(level)") }
  }

  /// A title starting from the clock, formatted.
  private struct ClockTitle: RemoteView {
    static let declaredAt = "\(#fileID):\(#line + 1)"
    @RemoteState private var title: RemoteString = "\(RemoteFloat(.hour))"

    var body: some RemoteView { RemoteText(title) }
  }
#endif
