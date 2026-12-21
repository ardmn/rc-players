#if RemoteState
  import RcCreation
  import RcCreationAppleUI
  import RcWireOperations
  import Testing

  /// A text state's initial value: the 4000-byte limit in UTF-8 bytes, and the spelling of the
  /// first read of a host variable.
  @Suite struct RemoteStateInitialTextTests {
    /// A text constant holds at most 4000 UTF-8 bytes (AndroidX `Limits.MAX_STRING_SIZE`): an
    /// initial text joined from two host texts is accepted up to that, and past it refused as a
    /// literal ``RemoteText`` of the same length is.
    @Test(arguments: [
      (secondBytes: 2000, isAccepted: true), (secondBytes: 2001, isAccepted: false),
    ])
    func initialTextIsLimitedAsALiteralTextIs(secondBytes: Int, isAccepted: Bool) {
      let first = String(repeating: "a", count: 2000)
      let second = String(repeating: "b", count: secondBytes)

      let joined = Result {
        try ControlSessionProbe(RemoteDocument.stateTestScreen { JoinedTitle(first, second) })
          .texts()
      }
      let literal = Result {
        try ControlSessionProbe(RemoteDocument.stateTestScreen { RemoteText(first + second) })
          .texts()
      }

      switch (joined, literal) {
      case (.success(let joinedTexts), .success(let literalTexts)):
        #expect(isAccepted)
        #expect(joinedTexts == literalTexts)
      case (.failure(let joinedError), .failure(let literalError)):
        #expect(!isAccepted)
        #expect(joinedError as? RemoteEncodingError == literalError as? RemoteEncodingError)
      default: Issue.record("the joined title gives \(joined), the literal \(literal)")
      }
    }

    /// Text doubled past the 4000-byte limit is refused with its whole UTF-8 length, as a literal
    /// text of that length is: a 4000-byte host text doubled 14 times is 65 536 000 bytes. A host
    /// text, since `+` joins two literal texts as it builds them.
    @Test func oversizedInitialTextIsRefusedWithItsWholeLength() {
      let doublings = 14
      let full = RemoteString(
        RemoteVariable("full", default: String(repeating: "x", count: WireLimits.maxStringSize)))
      let doubled = (0..<doublings).reduce(full) { text, _ in text + text }
      let refusal = RemoteEncodingError.wire(
        .lengthOutOfRange(
          field: "utf8", length: WireLimits.maxStringSize << doublings, min: nil,
          max: WireLimits.maxStringSize))

      #expect(throws: refusal) {
        try RemoteDocument.stateTestScreen { SeededTitle(doubled) }.encode()
      }
    }

    /// Oversized text is measured in UTF-8 bytes, as the limit is: "é" is 2 bytes and "🚀" 4
    /// (RFC 3629), so 4000 bytes of "a" with both are 4006 bytes, not 4002 characters.
    @Test func oversizedInitialTextIsMeasuredInUTF8Bytes() {
      let full = RemoteString(
        RemoteVariable("full", default: String(repeating: "a", count: WireLimits.maxStringSize)))
      let accented = RemoteString(RemoteVariable("accented", default: "é"))
      let refusal = RemoteEncodingError.wire(
        .lengthOutOfRange(
          field: "utf8", length: WireLimits.maxStringSize + Self.accentAndRocketBytes, min: nil,
          max: WireLimits.maxStringSize))

      #expect(throws: refusal) {
        try RemoteDocument.stateTestScreen { SeededTitle(full + accented + "🚀") }.encode()
      }
    }

    /// UTF-8 bytes of "é" (2) and "🚀" (4), RFC 3629.
    private static let accentAndRocketBytes = 6

    /// A name has one default on the wire, the first read's: Swift's `==` matches "é" with "e" and
    /// a combining accent, but AndroidX compares UTF-16 code units (`String.equals`), so whichever
    /// read comes first, directly or in an initial value, every reader shows its spelling (b11).
    @Test(arguments: SpellingOrder.allCases)
    func textVariableReadsTheFirstReadsSpelling(_ order: SpellingOrder) throws {
      let first = RemoteString(RemoteVariable("name", default: order.firstSpelling))
      let second = RemoteString(RemoteVariable("name", default: order.secondSpelling))
      let document = RemoteDocument.stateTestScreen {
        if order.foldsFirst {
          RemoteVStack {
            SeededTitle(first)
            RemoteText(second)
          }
        } else {
          RemoteVStack {
            RemoteText(first)
            SeededTitle(second)
          }
        }
      }

      let texts = try ControlSessionProbe(document).texts()

      #expect(
        texts.map { Array($0.utf8) } == Array(repeating: Array(order.firstSpelling.utf8), count: 2))
    }

    /// The writer reads a concatenation left to right. AndroidX sees one variable with the first
    /// spelling, so the same name read twice contributes 2 + 2 bytes, not 3 + 3.
    @Test func firstReadInsideOneFoldDeterminesTheSpelling() throws {
      let first = RemoteString(RemoteVariable("name", default: SpellingOrder.composed))
      let second = RemoteString(RemoteVariable("name", default: SpellingOrder.decomposed))
      let expectedPrefix = SpellingOrder.composed + SpellingOrder.composed
      let suffix = String(repeating: "x", count: 4000 - expectedPrefix.utf8.count)
      let document = RemoteDocument.stateTestScreen {
        SeededTitle(first + second + RemoteString(suffix))
      }

      let texts = try ControlSessionProbe(document).texts()

      #expect(texts == [expectedPrefix + suffix])
      #expect(texts.first.map { Array($0.utf8) } == Array((expectedPrefix + suffix).utf8))
    }

    /// The initial text is measured in the first read's spelling: two bytes of "é" and 3998 more
    /// fit the 4000-byte text limit, which "e" and a combining accent, three bytes, would pass (b11).
    @Test func initialTextFitsTheLimitInTheFirstReadsSpelling() throws {
      let declared = RemoteString(RemoteVariable("name", default: SpellingOrder.composed))
      let reread = RemoteString(RemoteVariable("name", default: SpellingOrder.decomposed))
      let suffix = String(repeating: "x", count: 4000 - SpellingOrder.composed.utf8.count)
      let document = RemoteDocument.stateTestScreen {
        RemoteVStack {
          RemoteText(declared)
          SeededTitle(reread + RemoteString(suffix))
        }
      }

      let texts = try ControlSessionProbe(document).texts()

      #expect(texts.last.map { Array($0.utf8) } == Array((SpellingOrder.composed + suffix).utf8))
    }

    /// "é" and "e" with a combining accent are equal as Swift strings but two texts on the wire:
    /// each state's initial text is loaded with its own bytes.
    @Test func initialTextsWithDifferentBytesKeepTheirOwnBytes() throws {
      let document = RemoteDocument.stateTestScreen {
        RemoteVStack {
          LiteralTitle(SpellingOrder.composed)
          LiteralTitle(SpellingOrder.decomposed)
        }
      }

      let texts = try ControlSessionProbe(document).texts()

      #expect(
        texts.map { Array($0.utf8) }
          == [SpellingOrder.composed, SpellingOrder.decomposed].map { Array($0.utf8) })
    }
  }

  /// A state whose initial text is the literal it is declared with.
  private struct LiteralTitle: RemoteView {
    @RemoteState private var title: RemoteString

    init(_ initial: String) { _title = RemoteState(wrappedValue: RemoteString(initial)) }

    var body: some RemoteView { RemoteText(title) }
  }

  /// A title state joining two host texts.
  private struct JoinedTitle: RemoteView {
    @RemoteState private var title: RemoteString

    init(_ first: String, _ second: String) {
      _title = RemoteState(
        wrappedValue: RemoteString(RemoteVariable("first", default: first))
          + RemoteString(RemoteVariable("second", default: second)))
    }

    var body: some RemoteView { RemoteText(title) }
  }

  /// Two spellings of "é" read under one variable name, and which read comes first.
  enum SpellingOrder: CaseIterable, Sendable {
    case composedReadThenFolded, decomposedReadThenFolded, composedFoldedThenRead
    case decomposedFoldedThenRead

    static let composed = "\u{e9}"
    static let decomposed = "e\u{301}"

    var foldsFirst: Bool { self == .composedFoldedThenRead || self == .decomposedFoldedThenRead }

    var firstSpelling: String {
      switch self {
      case .composedReadThenFolded, .composedFoldedThenRead: Self.composed
      case .decomposedReadThenFolded, .decomposedFoldedThenRead: Self.decomposed
      }
    }

    var secondSpelling: String {
      switch self {
      case .composedReadThenFolded, .composedFoldedThenRead: Self.decomposed
      case .decomposedReadThenFolded, .decomposedFoldedThenRead: Self.composed
      }
    }
  }
#endif
