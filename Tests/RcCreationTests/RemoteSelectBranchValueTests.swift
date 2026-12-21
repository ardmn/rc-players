import Foundation
@_spi(RemoteComposeController) import RcNativePlayerCore
import Testing

@testable import RcCreation

/// `RemoteBool.select` on text for every branch kind, host write, state initial value and equal
/// branches; expected values from AndroidX `RemoteBoolean.kt` 214-224, 326-372 at be1fd5a015b8.
@Suite struct RemoteSelectBranchValueTests {
  // MARK: Named values

  private let host = ConditionHost()

  // MARK: (c) Host writes after load

  private static let hostTrueName = "hostTrueText"
  private static let hostFalseName = "hostFalseText"
  private static let hostTrueDefault = "trueDefault"
  private static let hostFalseDefault = "falseDefault"
  private static let hostTrueWritten = "trueWritten"
  private static let hostFalseWritten = "falseWritten"

  private func hostTextSelect(_ kind: ConditionKind) throws -> HostedReaders {
    let ifTrue: RemoteString =
      "\(RemoteVariable(Self.hostTrueName, default: Self.hostTrueDefault))"
    let ifFalse: RemoteString =
      "\(RemoteVariable(Self.hostFalseName, default: Self.hostFalseDefault))"
    return try ConditionReaders.hosted(
      RemoteText(kind.condition(host).select(ifTrue: ifTrue, ifFalse: ifFalse)))
  }

  @Test(arguments: ConditionKind.allCases)
  func writingTheConditionSwitchesBetweenTheTwoBranches(kind: ConditionKind) throws {
    let session = try hostTextSelect(kind)
    #expect(try session.player.shownTexts() == [Self.hostFalseDefault])

    session.apply(kind.writes(holding: true, host))
    #expect(try session.player.shownTexts() == [Self.hostTrueDefault])

    session.apply(kind.writes(holding: false, host))
    #expect(try session.player.shownTexts() == [Self.hostFalseDefault])
  }

  @Test(arguments: ConditionKind.allCases)
  func writingTheChosenBranchChangesTheShownText(kind: ConditionKind) throws {
    let session = try hostTextSelect(kind)

    session.apply([.string(Self.hostFalseName, Self.hostFalseWritten)])

    #expect(try session.player.shownTexts() == [Self.hostFalseWritten])

    session.apply(kind.writes(holding: true, host))
    session.apply([.string(Self.hostTrueName, Self.hostTrueWritten)])

    #expect(try session.player.shownTexts() == [Self.hostTrueWritten])
  }

  @Test(arguments: ConditionKind.allCases)
  func writingTheUnchosenBranchKeepsTheShownTextAndShowsWhenChosen(kind: ConditionKind) throws {
    let session = try hostTextSelect(kind)

    session.apply([.string(Self.hostTrueName, Self.hostTrueWritten)])

    #expect(try session.player.shownTexts() == [Self.hostFalseDefault])

    session.apply(kind.writes(holding: true, host))

    #expect(try session.player.shownTexts() == [Self.hostTrueWritten])

    session.apply([.string(Self.hostFalseName, Self.hostFalseWritten)])
    session.apply(kind.writes(holding: false, host))

    #expect(try session.player.shownTexts() == [Self.hostFalseWritten])
  }

  // MARK: (e) Equal branches

  struct EqualBranchCase: CustomTestStringConvertible {
    let name: String
    let condition: @Sendable () -> RemoteBool
    let writes: @Sendable () -> [ReaderHostWrite]
    /// The host names the condition reads: equal branches fold the select to one text, so the
    /// document no longer declares them.
    var conditionNames: Set<String> { Set(writes().map(\.name)) }
    var testDescription: String { name }
  }

  private static let hostOutOfContractBool = 2
  private static let equalBranchCases: [EqualBranchCase] = [
    EqualBranchCase(name: "constant true", condition: { RemoteBool(true) }, writes: { [] }),
    EqualBranchCase(name: "constant false", condition: { RemoteBool(false) }, writes: { [] }),
    EqualBranchCase(
      name: "host Bool 0", condition: { ConditionHost().a },
      writes: { [.integer(ConditionHost().boolA.name, ConditionFixtures.zeroHostInt)] }),
    EqualBranchCase(
      name: "host Bool 1", condition: { ConditionHost().a },
      writes: { [.integer(ConditionHost().boolA.name, ConditionFixtures.oneHostInt)] }),
    EqualBranchCase(
      name: "host Bool out of contract", condition: { ConditionHost().a },
      writes: {
        [.integer(ConditionHost().boolA.name, RemoteSelectBranchValueTests.hostOutOfContractBool)]
      }),
    EqualBranchCase(
      name: "!h with host 1", condition: { !ConditionHost().a },
      writes: { [.integer(ConditionHost().boolA.name, ConditionFixtures.oneHostInt)] }),
    EqualBranchCase(
      name: "Int < true", condition: { ConditionKind.intComparison.condition(ConditionHost()) },
      writes: { ConditionKind.intComparison.writes(holding: true, ConditionHost()) }),
    EqualBranchCase(
      name: "Int < false", condition: { ConditionKind.intComparison.condition(ConditionHost()) },
      writes: { ConditionKind.intComparison.writes(holding: false, ConditionHost()) }),
    EqualBranchCase(
      name: "Int32 edge <",
      condition: { ConditionHost().x < ConditionHost().y },
      writes: {
        [
          .integer(ConditionHost().intX.name, Int(Int32.max)),
          .integer(ConditionHost().intY.name, Int(Int32.min)),
        ]
      }),
    EqualBranchCase(
      name: "float < with NaN",
      condition: { ConditionKind.floatComparison.condition(ConditionHost()) },
      writes: {
        ConditionHost().floatWrites(.nan) + ConditionHost().floatWrites(.infinity, toG: true)
      }),
    EqualBranchCase(
      name: "float < true",
      condition: { ConditionKind.floatComparison.condition(ConditionHost()) },
      writes: { ConditionKind.floatComparison.writes(holding: true, ConditionHost()) }),
  ]

  private static let sameLiteral = "same"
  private static let sameHostName = "sameHostText"
  private static let sameHostDefault = "sameHostDefault"
  private static let sameHostWritten = "sameHostWritten"

  @Test(arguments: equalBranchCases)
  func equalLiteralBranchesShowTheTextForEveryCondition(row: EqualBranchCase) throws {
    let text = RemoteString(Self.sameLiteral)
    let session = try ConditionReaders.hosted(
      RemoteText(row.condition().select(ifTrue: text, ifFalse: text)),
      namesTheFoldNeverReads: row.conditionNames)
    session.apply(row.writes())

    #expect(try session.player.shownTexts() == [Self.sameLiteral])
  }

  @Test(arguments: equalBranchCases)
  func equalHostTextBranchesShowTheHostTextForEveryCondition(row: EqualBranchCase) throws {
    let text: RemoteString = "\(RemoteVariable(Self.sameHostName, default: Self.sameHostDefault))"
    let session = try ConditionReaders.hosted(
      RemoteText(row.condition().select(ifTrue: text, ifFalse: text)),
      namesTheFoldNeverReads: row.conditionNames)
    session.apply(row.writes())

    #expect(try session.player.shownTexts() == [Self.sameHostDefault])

    session.apply([.string(Self.sameHostName, Self.sameHostWritten)])

    #expect(try session.player.shownTexts() == [Self.sameHostWritten])
  }

  // MARK: (f) Branches that differ only in the sign of a zero (IEEE 754: 1 / +0.0 is +infinity,
  // 1 / -0.0 is -infinity)

  private static let positiveZero: Float = 0
  private static let negativeZero: Float = -0.0
  private static let positiveText = "P"
  private static let negativeText = "N"

  @Test func aSelectOfTwoSelectsDifferingInTheSignOfAZeroKeepsBothBranches() throws {
    let numerator = RemoteFloat(host.floatF)
    let overPositiveZero = (numerator / RemoteFloat(Self.positiveZero) > 0).select(
      ifTrue: RemoteString(Self.positiveText), ifFalse: RemoteString(Self.negativeText))
    let overNegativeZero = (numerator / RemoteFloat(Self.negativeZero) > 0).select(
      ifTrue: RemoteString(Self.positiveText), ifFalse: RemoteString(Self.negativeText))
    let hosted = try ConditionReaders.open(
      RemoteText(host.a.select(ifTrue: overPositiveZero, ifFalse: overNegativeZero)))

    let hostNumerator: Float = 1
    let flagFalse = 0
    #expect(hosted.setFloat(hostNumerator, for: host.floatF.name))
    #expect(hosted.setInteger(flagFalse, for: host.boolA.name))

    // 1 / -0.0 is -infinity, which is not above 0, so the flag's false branch shows "N".
    #expect(try hosted.shownTexts() == [Self.negativeText])
  }

  // MARK: Branches that differ in exactly one field

  /// Two text branches built from one level that differ in exactly one field, with the text each
  /// shows once the host writes `writes`.
  struct SingleDifferenceCase: CustomTestStringConvertible {
    let name: String
    let ifTrue: @Sendable (_ level: RemoteFloat, _ innerFlag: RemoteBool) -> RemoteString
    let ifFalse: @Sendable (_ level: RemoteFloat, _ innerFlag: RemoteBool) -> RemoteString
    /// The writes that give the branches their inputs; only names a branch reads.
    let writes: @Sendable () -> [ReaderHostWrite]
    let textWhenTrue: String
    let textWhenFalse: String
    var testDescription: String { name }
  }

  private static let twoAndAHalf: Float = 2.5
  private static let seven: Float = 7
  private static let three: Float = 3
  private static let prefix = "level "
  private static let otherPrefix = "tier "
  private static let suffix = " pts"
  private static let otherSuffix = " xp"
  private static let innerShared = "p"
  private static let innerTrueBranch = "q"
  private static let innerFalseBranch = "r"

  // Formats from the `RemoteString(_:decimals:integerDigits:zeroPadded:)` doc: exactly `decimals`
  // after the point, the integer part padded with zeros to `integerDigits` when `zeroPadded`.
  private static let singleDifferenceCases: [SingleDifferenceCase] = [
    SingleDifferenceCase(
      name: "decimals 2 vs 1",
      ifTrue: { level, _ in RemoteString(level, decimals: 2) },
      ifFalse: { level, _ in RemoteString(level, decimals: 1) },
      writes: { [.float(ConditionHost().floatF.name, twoAndAHalf)] }, textWhenTrue: "2.50",
      textWhenFalse: "2.5"),
    SingleDifferenceCase(
      name: "integerDigits 2 vs 3, zero padded",
      ifTrue: { level, _ in RemoteString(level, integerDigits: 2, zeroPadded: true) },
      ifFalse: { level, _ in RemoteString(level, integerDigits: 3, zeroPadded: true) },
      writes: { [.float(ConditionHost().floatF.name, seven)] }, textWhenTrue: "07",
      textWhenFalse: "007"),
    SingleDifferenceCase(
      name: "zeroPadded true vs false",
      ifTrue: { level, _ in RemoteString(level, integerDigits: 2, zeroPadded: true) },
      ifFalse: { level, _ in RemoteString(level, integerDigits: 2, zeroPadded: false) },
      writes: { [.float(ConditionHost().floatF.name, seven)] }, textWhenTrue: "07",
      textWhenFalse: "7"),
    SingleDifferenceCase(
      name: "left operand of a concatenation",
      ifTrue: { level, _ in RemoteString(prefix) + RemoteString(level) },
      ifFalse: { level, _ in RemoteString(otherPrefix) + RemoteString(level) },
      writes: { [.float(ConditionHost().floatF.name, seven)] }, textWhenTrue: "level 7",
      textWhenFalse: "tier 7"),
    SingleDifferenceCase(
      name: "right operand of a concatenation",
      ifTrue: { level, _ in RemoteString(level) + RemoteString(suffix) },
      ifFalse: { level, _ in RemoteString(level) + RemoteString(otherSuffix) },
      writes: { [.float(ConditionHost().floatF.name, seven)] }, textWhenTrue: "7 pts",
      textWhenFalse: "7 xp"),
    SingleDifferenceCase(
      name: "number operand of the same format",
      ifTrue: { _, _ in RemoteString(RemoteFloat(ConditionHost().floatF)) },
      ifFalse: { _, _ in RemoteString(RemoteFloat(ConditionHost().floatG)) },
      writes: {
        [
          .float(ConditionHost().floatF.name, seven),
          .float(ConditionHost().floatG.name, three),
        ]
      },
      textWhenTrue: "7", textWhenFalse: "3"),
    SingleDifferenceCase(
      name: "false branch of a nested select",
      ifTrue: { _, innerFlag in
        innerFlag.select(
          ifTrue: RemoteString(innerShared), ifFalse: RemoteString(innerTrueBranch))
      },
      ifFalse: { _, innerFlag in
        innerFlag.select(
          ifTrue: RemoteString(innerShared), ifFalse: RemoteString(innerFalseBranch))
      },
      writes: { [.integer(ConditionHost().boolB.name, ConditionFixtures.zeroHostInt)] },
      textWhenTrue: "q", textWhenFalse: "r"),
    SingleDifferenceCase(
      name: "true branch of a nested select",
      ifTrue: { _, innerFlag in
        innerFlag.select(
          ifTrue: RemoteString(innerTrueBranch), ifFalse: RemoteString(innerShared))
      },
      ifFalse: { _, innerFlag in
        innerFlag.select(
          ifTrue: RemoteString(innerFalseBranch), ifFalse: RemoteString(innerShared))
      },
      writes: { [.integer(ConditionHost().boolB.name, ConditionFixtures.oneHostInt)] },
      textWhenTrue: "q", textWhenFalse: "r"),
  ]

  @Test(arguments: singleDifferenceCases)
  func branchesDifferingInOneFieldAreNotFoldedAndEachShowsItsOwnText(
    row: SingleDifferenceCase
  ) throws {
    let level = RemoteFloat(host.floatF)
    let select = host.a.select(
      ifTrue: row.ifTrue(level, host.b), ifFalse: row.ifFalse(level, host.b))
    let session = try ConditionReaders.hosted(RemoteText(select))

    session.apply(row.writes() + [.integer(host.boolA.name, ConditionFixtures.oneHostInt)])
    let shownWhenTrue = try session.player.shownTexts()
    session.apply([.integer(host.boolA.name, ConditionFixtures.zeroHostInt)])
    let shownWhenFalse = try session.player.shownTexts()

    guard case .select = select.node else {
      Issue.record("\(row.name): the select was folded")
      return
    }
    #expect(shownWhenTrue == [row.textWhenTrue])
    #expect(shownWhenFalse == [row.textWhenFalse])
  }

  // MARK: Texts equal as Swift strings but with different bytes

  /// "é" as one code point (NFC) and as "e" plus a combining acute accent (NFD). Swift `String`
  /// equality treats them as equal; AndroidX compares constant texts by UTF-16 units
  /// (`RemoteComposeWriter.java:3127-3133` at be1fd5a015b8), so each text keeps its own bytes.
  private static let composedAccent = "\u{E9}"
  private static let decomposedAccent = "e\u{301}"
  private static let composedAccentBytes: [UInt8] = [0xC3, 0xA9]
  private static let decomposedAccentBytes: [UInt8] = [0x65, 0xCC, 0x81]

  @Test(arguments: ConditionKind.allCases)
  func aSelectBetweenCanonicallyEqualTextsShowsEachTextsOwnBytes(kind: ConditionKind) throws {
    let session = try ConditionReaders.hosted(
      RemoteText(
        kind.condition(host).select(
          ifTrue: RemoteString(Self.decomposedAccent),
          ifFalse: RemoteString(Self.composedAccent))))
    func shownBytes() throws -> [[UInt8]] {
      try session.player.shownTexts().map { Array($0.utf8) }
    }
    #expect(try shownBytes() == [Self.composedAccentBytes])

    session.apply(kind.writes(holding: true, host))
    #expect(try shownBytes() == [Self.decomposedAccentBytes])

    session.apply(kind.writes(holding: false, host))
    #expect(try shownBytes() == [Self.composedAccentBytes])
  }

  // MARK: A select inside a larger text

  private static let interpolatedPrefix = "Wi-Fi: "

  @Test(arguments: ConditionKind.allCases)
  func aSelectInterpolatedIntoALargerTextFollowsTheConditionAndTheBranches(
    kind: ConditionKind
  ) throws {
    let ifTrue: RemoteString =
      "\(RemoteVariable(Self.hostTrueName, default: Self.hostTrueDefault))"
    let selected = kind.condition(host).select(
      ifTrue: ifTrue, ifFalse: RemoteString(Self.hostFalseDefault))
    let session = try ConditionReaders.hosted(RemoteText("\(Self.interpolatedPrefix)\(selected)"))
    #expect(
      try session.player.shownTexts() == [Self.interpolatedPrefix + Self.hostFalseDefault])

    session.apply(kind.writes(holding: true, host))
    #expect(
      try session.player.shownTexts() == [Self.interpolatedPrefix + Self.hostTrueDefault])

    session.apply([.string(Self.hostTrueName, Self.hostTrueWritten)])
    #expect(
      try session.player.shownTexts() == [Self.interpolatedPrefix + Self.hostTrueWritten])

    session.apply(kind.writes(holding: false, host))
    #expect(
      try session.player.shownTexts() == [Self.interpolatedPrefix + Self.hostFalseDefault])
  }

  // MARK: (b), (d) need @RemoteState

  #if RemoteState
    // MARK: (b) Branch kinds x index path

    enum BranchKind: CaseIterable, CustomTestStringConvertible {
      case literal
      case hostString
      case stateString
      case nestedSelect
      var testDescription: String {
        switch self {
        case .literal: "literal"
        case .hostString: "host String"
        case .stateString: "@RemoteState String"
        case .nestedSelect: "nested select"
        }
      }
    }

    enum Slot: String {
      case ifTrue
      case ifFalse
    }

    /// The text of each branch kind in one slot; every text differs, so a wrong pick shows.
    private enum BranchTexts {
      static func literal(_ slot: Slot) -> String { "\(slot.rawValue)Literal" }
      static func hostName(_ slot: Slot) -> String { "\(slot.rawValue)HostName" }
      static func hostDefault(_ slot: Slot) -> String { "\(slot.rawValue)HostDefault" }
      static func hostWritten(_ slot: Slot) -> String { "\(slot.rawValue)HostWritten" }
      static func state(_ slot: Slot) -> String { "\(slot.rawValue)StateInitial" }
      static func nestedFlagName(_ slot: Slot) -> String { "\(slot.rawValue)NestedFlag" }
      static func nestedWhenFalse(_ slot: Slot) -> String { "\(slot.rawValue)NestedFalse" }
      static func nestedWhenTrue(_ slot: Slot) -> String { "\(slot.rawValue)NestedTrue" }

      /// The host writes the slots' kinds declare: the host text of a host String, the flag of a
      /// nested select; other kinds declare no host name.
      static func hostWrites(ifTrue: BranchKind, ifFalse: BranchKind) -> [ReaderHostWrite] {
        [(Slot.ifTrue, ifTrue), (Slot.ifFalse, ifFalse)].compactMap { slot, kind in
          switch kind {
          case .hostString: .string(hostName(slot), hostWritten(slot))
          case .nestedSelect:
            .integer(nestedFlagName(slot), ConditionFixtures.oneHostInt)
          case .literal, .stateString: nil
          }
        }
      }

      /// What `kind` shows in `slot` before and after the host writes the host text and sets the
      /// nested flag.
      static func shown(_ kind: BranchKind, _ slot: Slot, hostWrittenAndFlagSet: Bool) -> String {
        switch (kind, hostWrittenAndFlagSet) {
        case (.literal, _): literal(slot)
        case (.hostString, false): hostDefault(slot)
        case (.hostString, true): hostWritten(slot)
        case (.stateString, _): state(slot)
        case (.nestedSelect, false): nestedWhenFalse(slot)
        case (.nestedSelect, true): nestedWhenTrue(slot)
        }
      }
    }

    enum ComparisonKindUnderTest: CaseIterable, CustomTestStringConvertible {
      case intComparison
      case floatComparison
      var testDescription: String {
        switch self {
        case .intComparison: "Int comparison"
        case .floatComparison: "float comparison"
        }
      }
      var kind: ConditionKind {
        switch self {
        case .intComparison: .intComparison
        case .floatComparison: .floatComparison
        }
      }
    }

    private struct SelectedBranches: RemoteView {
      @RemoteState private var stateIfTrue: RemoteString
      @RemoteState private var stateIfFalse: RemoteString
      let ifTrueKind: BranchKind
      let ifFalseKind: BranchKind
      let path: ComparisonKindUnderTest

      init(ifTrueKind: BranchKind, ifFalseKind: BranchKind, path: ComparisonKindUnderTest) {
        _stateIfTrue = RemoteState(wrappedValue: RemoteString(BranchTexts.state(.ifTrue)))
        _stateIfFalse = RemoteState(wrappedValue: RemoteString(BranchTexts.state(.ifFalse)))
        self.ifTrueKind = ifTrueKind
        self.ifFalseKind = ifFalseKind
        self.path = path
      }

      private func branch(_ kind: BranchKind, _ slot: Slot, state: RemoteString) -> RemoteString {
        switch kind {
        case .literal:
          RemoteString(BranchTexts.literal(slot))
        case .hostString:
          "\(RemoteVariable(BranchTexts.hostName(slot), default: BranchTexts.hostDefault(slot)))"
        case .stateString:
          state
        case .nestedSelect:
          RemoteBool(RemoteVariable(BranchTexts.nestedFlagName(slot), default: false)).select(
            ifTrue: RemoteString(BranchTexts.nestedWhenTrue(slot)),
            ifFalse: RemoteString(BranchTexts.nestedWhenFalse(slot)))
        }
      }

      var body: some RemoteView {
        RemoteText(
          path.kind.condition(ConditionHost()).select(
            ifTrue: branch(ifTrueKind, .ifTrue, state: stateIfTrue),
            ifFalse: branch(ifFalseKind, .ifFalse, state: stateIfFalse)))
      }
    }

    struct BranchPair: CustomTestStringConvertible {
      let ifTrue: BranchKind
      let ifFalse: BranchKind
      var testDescription: String {
        "ifTrue \(ifTrue.testDescription), ifFalse \(ifFalse.testDescription)"
      }
    }

    private static let branchPairs = BranchKind.allCases.flatMap { ifTrue in
      BranchKind.allCases.map { ifFalse in BranchPair(ifTrue: ifTrue, ifFalse: ifFalse) }
    }

    @Test(arguments: branchPairs, ComparisonKindUnderTest.allCases)
    func aSelectShowsTheBranchKindItsConditionPicksOnEachIndexPath(
      pair: BranchPair, path: ComparisonKindUnderTest
    ) throws {
      let session = try ConditionReaders.hosted(
        SelectedBranches(ifTrueKind: pair.ifTrue, ifFalseKind: pair.ifFalse, path: path))
      let hostWrites = BranchTexts.hostWrites(ifTrue: pair.ifTrue, ifFalse: pair.ifFalse)
      func expected(_ slot: Slot, written: Bool) -> [String] {
        [
          BranchTexts.shown(
            slot == .ifTrue ? pair.ifTrue : pair.ifFalse, slot, hostWrittenAndFlagSet: written)
        ]
      }

      #expect(try session.player.shownTexts() == expected(.ifFalse, written: false))

      session.apply(path.kind.writes(holding: true, host))
      #expect(try session.player.shownTexts() == expected(.ifTrue, written: false))

      session.apply(hostWrites)
      #expect(try session.player.shownTexts() == expected(.ifTrue, written: true))

      session.apply(path.kind.writes(holding: false, host))
      #expect(try session.player.shownTexts() == expected(.ifFalse, written: true))
    }

    // MARK: (b) A @RemoteState String branch written by a tap

    private static let trueTexts = ["trueState0", "trueState1", "trueState2"]
    private static let falseTexts = ["falseState0", "falseState1", "falseState2"]

    /// The buttons of `TappedStateBranches`, in tree order.
    private enum StateButton: Int {
      case setFalseToFirst, setTrueToFirst, setTrueToSecond, setFalseToSecond, toggle
    }

    private struct TappedStateBranches: RemoteView {
      @RemoteState private var isOn = false
      @RemoteState private var trueText = RemoteString(RemoteSelectBranchValueTests.trueTexts[0])
      @RemoteState private var falseText = RemoteString(RemoteSelectBranchValueTests.falseTexts[0])

      private func button(_ action: RemoteAction) -> some RemoteView {
        RemoteColor.blue.frame(
          width: ConditionReaders.tapBoxSide, height: ConditionReaders.tapBoxSide
        )
        .onTapGesture(action)
      }

      var body: some RemoteView {
        RemoteVStack {
          RemoteText(isOn.select(ifTrue: trueText, ifFalse: falseText))
          button($falseText.set(to: RemoteSelectBranchValueTests.falseTexts[1]))
          button($trueText.set(to: RemoteSelectBranchValueTests.trueTexts[1]))
          button($trueText.set(to: RemoteSelectBranchValueTests.trueTexts[2]))
          button($falseText.set(to: RemoteSelectBranchValueTests.falseTexts[2]))
          button($isOn.toggle())
        }
      }
    }

    /// A text written while its branch is chosen shows at once; written while hidden it shows
    /// when the condition next chooses it.
    @Test func aStateTextBranchWrittenWhileChosenOrHiddenShowsWhenChosen() throws {
      let session = try ConditionReaders.open(TappedStateBranches())
      var shown = [try session.shownTexts()]

      let taps: [StateButton] = [
        .setFalseToFirst, .setTrueToFirst, .toggle, .setTrueToSecond, .setFalseToSecond, .toggle,
      ]
      for (second, button) in taps.enumerated() {
        try ConditionReaders.tapButton(number: button.rawValue, in: session, at: Double(second))
        shown.append(try session.shownTexts())
      }

      #expect(
        shown.flatMap { $0 } == [
          Self.falseTexts[0], Self.falseTexts[1], Self.falseTexts[1], Self.trueTexts[1],
          Self.trueTexts[2], Self.trueTexts[2], Self.falseTexts[2],
        ])
    }

    // MARK: (d) A @RemoteState String whose initial value is a select

    private struct InitialLabel: RemoteView {
      @RemoteState private var label: RemoteString

      init(_ initial: RemoteString) { _label = RemoteState(wrappedValue: initial) }

      var body: some RemoteView { RemoteText(label) }
    }

    private static let initialFlagName = "initialFlag"
    private static let initialTrueText = "initialTrue"
    private static let initialFalseText = "initialFalse"
    private static let initialOtherText = "initialOther"
    private static let initialSmallerDouble = Double(ConditionFixtures.smallerFloat)
    private static let initialLargerDouble = Double(ConditionFixtures.largerFloat)

    struct InitialValueCase: CustomTestStringConvertible {
      let name: String
      let condition: @Sendable () -> RemoteBool
      let holds: Bool
      var testDescription: String { name }
    }

    private static func hostBool(_ initially: Bool) -> RemoteBool {
      RemoteBool(RemoteVariable("initialBool", default: initially))
    }
    private static func hostInt(_ initially: Int) -> RemoteInt {
      RemoteInt(RemoteVariable("initialInt", default: initially))
    }
    private static func hostFloat(_ initially: Double) -> RemoteFloat {
      RemoteFloat(RemoteVariable("initialFloat", default: initially))
    }

    private static let initialValueCases: [InitialValueCase] = [
      InitialValueCase(name: "host Bool default true", condition: { hostBool(true) }, holds: true),
      InitialValueCase(
        name: "host Bool default false", condition: { hostBool(false) }, holds: false),
      InitialValueCase(name: "!h with default true", condition: { !hostBool(true) }, holds: false),
      InitialValueCase(name: "!h with default false", condition: { !hostBool(false) }, holds: true),
      InitialValueCase(
        name: "Int < on defaults, true",
        condition: {
          hostInt(ConditionFixtures.smallerInt) < RemoteInt(ConditionFixtures.largerInt)
        },
        holds: true),
      InitialValueCase(
        name: "Int < on defaults, false",
        condition: {
          hostInt(ConditionFixtures.largerInt) < RemoteInt(ConditionFixtures.smallerInt)
        },
        holds: false),
      InitialValueCase(
        name: "Int == on defaults, true",
        condition: {
          hostInt(ConditionFixtures.smallerInt) == RemoteInt(ConditionFixtures.smallerInt)
        },
        holds: true),
      InitialValueCase(
        name: "Int == on defaults, false",
        condition: {
          hostInt(ConditionFixtures.smallerInt) == RemoteInt(ConditionFixtures.largerInt)
        },
        holds: false),
      InitialValueCase(
        name: "float < on defaults, true",
        condition: { hostFloat(initialSmallerDouble) < RemoteFloat(initialLargerDouble) },
        holds: true),
      InitialValueCase(
        name: "float < on defaults, false",
        condition: { hostFloat(initialLargerDouble) < RemoteFloat(initialSmallerDouble) },
        holds: false),
      InitialValueCase(
        name: "float < on equal defaults",
        condition: { hostFloat(initialLargerDouble) < RemoteFloat(initialLargerDouble) },
        holds: false),
      InitialValueCase(
        name: "float <= on equal defaults",
        condition: { hostFloat(initialLargerDouble) <= RemoteFloat(initialLargerDouble) },
        holds: true),
      InitialValueCase(
        name: "float <= on defaults, true",
        condition: { hostFloat(initialSmallerDouble) <= RemoteFloat(initialLargerDouble) },
        holds: true),
      InitialValueCase(
        name: "float <= on defaults, false",
        condition: { hostFloat(initialLargerDouble) <= RemoteFloat(initialSmallerDouble) },
        holds: false),
    ]

    @Test(arguments: initialValueCases)
    func aTextStateStartingAsASelectShowsTheBranchItsConditionPicksAtLoad(
      row: InitialValueCase
    ) throws {
      let select = row.condition().select(
        ifTrue: RemoteString(Self.initialTrueText), ifFalse: RemoteString(Self.initialFalseText))

      let session = try ConditionReaders.open(InitialLabel(select))

      #expect(
        try session.shownTexts()
          == [row.holds ? Self.initialTrueText : Self.initialFalseText])
    }

    /// A host String branch shows the host text's default at load, not the written value.
    @Test func aTextStateStartingAsASelectOfHostTextsShowsTheChosenDefault() throws {
      let ifTrue: RemoteString =
        "\(RemoteVariable(Self.hostTrueName, default: Self.hostTrueDefault))"
      let ifFalse: RemoteString =
        "\(RemoteVariable(Self.hostFalseName, default: Self.hostFalseDefault))"
      let select = RemoteBool(RemoteVariable(Self.initialFlagName, default: true)).select(
        ifTrue: ifTrue, ifFalse: ifFalse)

      let session = try ConditionReaders.open(InitialLabel(select))

      #expect(try session.shownTexts() == [Self.hostTrueDefault])
    }

    @Test(arguments: [true, false], [true, false])
    func aTextStateStartingAsANestedSelectShowsTheInnerChoiceOfTheChosenBranch(
      outer: Bool, inner: Bool
    ) throws {
      let innerSelect = RemoteBool(RemoteVariable("innerFlag", default: inner)).select(
        ifTrue: RemoteString(Self.initialTrueText), ifFalse: RemoteString(Self.initialFalseText))
      let select = RemoteBool(RemoteVariable("outerFlag", default: outer)).select(
        ifTrue: innerSelect, ifFalse: RemoteString(Self.initialOtherText))

      let session = try ConditionReaders.open(InitialLabel(select))

      let expected =
        outer ? (inner ? Self.initialTrueText : Self.initialFalseText) : Self.initialOtherText
      #expect(try session.shownTexts() == [expected])
    }

    private struct LabelFromBoolState: RemoteView {
      @RemoteState private var isOn: RemoteBool

      init(isOn initially: Bool) { _isOn = RemoteState(wrappedValue: RemoteBool(initially)) }

      var body: some RemoteView { LabelSelectedBy(condition: isOn) }
    }

    /// Takes the Bool state from `body`, where reading it is a state read and not the constant.
    private struct LabelSelectedBy: RemoteView {
      @RemoteState private var label: RemoteString

      init(condition: RemoteBool) {
        _label = RemoteState(
          wrappedValue: condition.select(
            ifTrue: RemoteString(RemoteSelectBranchValueTests.initialTrueText),
            ifFalse: RemoteString(RemoteSelectBranchValueTests.initialFalseText)))
      }

      var body: some RemoteView { RemoteText(label) }
    }

    @Test(arguments: [true, false])
    func aTextStateStartingAsASelectOnABoolStateReadsTheBoolStatesInitialValue(
      initially: Bool
    ) throws {
      let session = try ConditionReaders.open(LabelFromBoolState(isOn: initially))

      #expect(
        try session.shownTexts()
          == [initially ? Self.initialTrueText : Self.initialFalseText])
    }

    private static let clockThresholdHour = 6
    /// RcCreation's contract for a `@RemoteState` initial value (docs/design/RC_SWIFT_CREATION.md,
    /// State): an initial value that reads a time-varying value throws `unsupportedContent`.
    @Test func aTextStateStartingAsASelectOnTheClockIsRefused() {
      let clockSelect = (RemoteInt(.hour) > RemoteInt(Self.clockThresholdHour)).select(
        ifTrue: RemoteString(Self.initialTrueText), ifFalse: RemoteString(Self.initialFalseText))

      #expect {
        _ = try ConditionReaders.document(InitialLabel(clockSelect)).encodedData()
      } throws: { error in
        guard case .unsupportedContent = error as? RemoteEncodingError else { return false }
        return true
      }
    }
  #endif
}
