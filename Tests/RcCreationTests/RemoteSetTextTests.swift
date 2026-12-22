import Foundation
@_spi(RemoteComposeController) import RcNativePlayerCore
import RcWireOperations
import Testing

@testable import RcCreation

private let statusName = "status"
private let statusDefault = "idle"
private let otherName = "other"
private let countName = "count"
private let levelName = "level"
private let flagName = "flag"
private let innerFlagName = "innerFlag"
private let copyName = "copy"
/// The host integer's value at load; the texts below show it.
private let defaultCount = 3
private let rewrittenCount = 7
private let hostWrittenText = "X"
/// A non-zero host Bool value other than 1: AndroidX reads a Bool as true when non-zero
/// (RemoteBoolean.kt:214-224).
private let nonZeroFlag = 2
private let negativeFlag = -1
/// The count compared in the comparison select: 3 > 2 holds, 1 > 2 does not.
private let countThreshold = 2
private let smallCount = 1
/// AndroidX `TextMerge.MAX_TEXT_LENGTH` (TextMerge.java:41), in UTF-16 units.
private let maxMergedUnits = 16_384
/// One more byte than AndroidX `Limits.MAX_STRING_SIZE` (Limits.java:42).
private let oversizedLiteralBytes = WireLimits.maxStringSize + 1
/// Literals of the longest allowed size, joined by dynamic values, pass the merge limit.
private let chunksOverMergeLimit = 5
/// Swift values interpolated into a text: they are folded to constants.
private let swiftCount = 5
private let swiftName = "Ann"
/// Wall clocks 600 s and 1200 s into an hour, for the clock cell.
private let clockAtTap = NativeSwiftWallClock(epochMillis: 600_000)
private let clockAfterTap = NativeSwiftWallClock(epochMillis: 1_200_000)
/// Two spellings of "é" that Swift's `==` treats as equal but whose UTF-8 bytes differ.
private let composedE = "\u{E9}"
private let decomposedE = "e\u{301}"
/// Under the string limit; doubling it each tap passes AndroidX's merge limit on the fifth tap.
private let doublingStartUnits = 1000
private let doublingStart = String(repeating: "a", count: doublingStartUnits)
/// The tap whose following frame doubles past the merge limit: the status is 16000 after it and the
/// frame recomputes status+status = 32000 (RemoteComposeState.java:428-436, TextMerge.java:139-140).
private let tapBeforeMergeLimitFrame = 3
private let firstSecond = 0.0
private let laterSecond = 2.0
private let thirdSecond = 3.0
private let fourthSecond = 4.0
private let fifthSecond = 5.0
/// A frame drawn between two taps, after the tap and before the next one.
private let halfSecond = 0.5
/// The hour compared in the clock select: 5 is before the day starts at 6.
private let dayStartHour = 5.0
/// A float shown with one decimal; 17 integer digits are refused by the writer.
private let refusedFloat = 7.5
private let oneDecimal = 1
private let tooManyIntegerDigits = 17

private let status = RemoteVariable(statusName, default: statusDefault)
private let other = RemoteVariable(otherName, default: "Z")
private let hostCount = RemoteVariable(countName, default: defaultCount)
private let level = RemoteVariable(levelName, default: 1.5)
private let flagVariable = RemoteVariable(flagName, default: false)
private let hostFlag = RemoteBool(flagVariable)
private let innerFlag = RemoteBool(RemoteVariable(innerFlagName, default: false))
private let copy = RemoteVariable(copyName, default: "")

private var tapBox: some RemoteView {
  RemoteColor.blue.frame(width: ConditionReaders.tapBoxSide, height: ConditionReaders.tapBoxSide)
}

/// `status` shown, then `read` when given, then one tappable box per action.
private struct TapView: RemoteView {
  let first: RemoteAction
  let second: RemoteAction?
  let read: RemoteString?

  var body: some RemoteView {
    RemoteVStack {
      RemoteText(status)
      if let read { RemoteText(read) }
      tapBox.onTapGesture(first)
      if let second { tapBox.onTapGesture(second) }
    }
  }
}

private func tapView(
  _ first: RemoteAction, _ second: RemoteAction? = nil, reading read: RemoteString? = nil
) -> TapView {
  TapView(first: first, second: second, read: read)
}

private func play(_ view: some RemoteView) throws -> HostedReaders {
  try ConditionReaders.hosted(view)
}

extension HostedReaders {
  /// Draws a frame, then taps clickable node `number` at `second`; returns the events.
  @discardableResult
  fileprivate func tap(
    _ number: Int = 0, at second: Double, wallClock: NativeSwiftWallClock? = nil
  ) throws -> [NativeSwiftEvent] {
    let boxes = flatten(try player.snapshot(wallClock: wallClock).root).filter(\.isClickable)
    try #require(boxes.indices.contains(number), "no box \(number)")
    let componentID = boxes[number].componentID
    return try #require(try player.click(componentID: componentID, timeSeconds: second))
  }

  fileprivate func texts(atFrame second: Double, wallClock: NativeSwiftWallClock? = nil) throws
    -> [String]
  {
    try player.shownTexts(timeSeconds: second, wallClock: wallClock)
  }
}

private func encoded(_ view: some RemoteView) -> Result<[UInt8], RemoteEncodingError> {
  Result { () throws(RemoteEncodingError) in
    try ConditionReaders.document(view).encode()
  }
}

private func operations(_ view: some RemoteView) throws -> [WireOperation] {
  try WireDocument.load(from: ConditionReaders.document(view).encode()).operations
}

/// The outer flag chooses between the inner flag's select and "z".
private func nestedSelect() -> RemoteString {
  hostFlag.select(ifTrue: innerFlag.select(ifTrue: "x", ifFalse: "y"), ifFalse: "z")
}

private func flagSelect(_ whenTrue: RemoteString, _ whenFalse: RemoteString) -> RemoteString {
  hostFlag.select(ifTrue: whenTrue, ifFalse: whenFalse)
}

/// One cell: the text a tap writes, the host writes before it, and the text `status` shows after.
private struct TextRow: Sendable, CustomTestStringConvertible {
  let testDescription: String
  let text: @Sendable () -> RemoteString
  let hostWrites: [ReaderHostWrite]
  let expected: String

  init(
    _ testDescription: String, _ text: @escaping @Sendable () -> RemoteString,
    after hostWrites: [ReaderHostWrite] = [], shows expected: String
  ) {
    (self.testDescription, self.text) = (testDescription, text)
    (self.hostWrites, self.expected) = (hostWrites, expected)
  }
}

private let flagOne = ReaderHostWrite.integer(flagName, 1)
private let flagZero = ReaderHostWrite.integer(flagName, 0)
private let innerOne = ReaderHostWrite.integer(innerFlagName, 1)

/// Expected texts follow AndroidX be1fd5a015b8: TextFromFloat.java with
/// StringUtils.java:131-226 (0 decimals keeps the integer part), TextLookup.java:73-97 for a
/// select.
private let textRows: [TextRow] = [
  TextRow("literal", { "Done" }, shows: "Done"),
  TextRow("empty literal", { "" }, shows: ""),
  TextRow("host integer", { "Count \(hostCount)" }, shows: "Count 3"),
  TextRow(
    "host integer rewritten before the tap", { "Count \(hostCount)" },
    after: [.integer(countName, rewrittenCount)], shows: "Count 7"),
  TextRow("integer expression", { "\(RemoteInt(hostCount) + 1)" }, shows: "4"),
  TextRow("two decimals", { "\(RemoteFloat(level), decimals: 2)" }, shows: "1.50"),
  TextRow(
    "zero padded to two digits",
    { RemoteString(RemoteFloat(7), decimals: 0, integerDigits: 2, zeroPadded: true) }, shows: "07"),
  TextRow("three parts", { "a\(hostCount)b\(other)c" }, shows: "a3bZc"),
  TextRow("one String variable", { "\(other)" }, shows: "Z"),
  TextRow("select, flag 1", { flagSelect("On", "Off") }, after: [flagOne], shows: "On"),
  TextRow("select, flag 0", { flagSelect("On", "Off") }, after: [flagZero], shows: "Off"),
  TextRow(
    "select, flag 2", { flagSelect("On", "Off") },
    after: [.integer(flagName, nonZeroFlag)], shows: "On"),
  TextRow(
    "select, flag -1", { flagSelect("On", "Off") },
    after: [.integer(flagName, negativeFlag)], shows: "On"),
  TextRow(
    "select of interpolations, true", { flagSelect("n=\(hostCount)", "none") },
    after: [flagOne], shows: "n=3"),
  TextRow(
    "select of interpolations, false", { flagSelect("n=\(hostCount)", "none") },
    shows: "none"),
  TextRow(
    "interpolation of a select, true", { "[\(flagSelect("A", "B"))]" }, after: [flagOne],
    shows: "[A]"),
  TextRow("interpolation of a select, false", { "[\(flagSelect("A", "B"))]" }, shows: "[B]"),
  TextRow(
    "nested select, both true", nestedSelect,
    after: [flagOne, innerOne], shows: "x"),
  TextRow(
    "nested select, inner false", nestedSelect,
    after: [flagOne], shows: "y"),
  TextRow(
    "nested select, outer false, inner true", nestedSelect,
    after: [innerOne], shows: "z"),
  TextRow(
    "nested select, both false", nestedSelect,
    shows: "z"),
  TextRow(
    "comparison select, holds",
    { (RemoteInt(hostCount) > RemoteInt(countThreshold)).select(ifTrue: "big", ifFalse: "small") },
    shows: "big"),
  TextRow(
    "comparison select, does not hold",
    { (RemoteInt(hostCount) > RemoteInt(countThreshold)).select(ifTrue: "big", ifFalse: "small") },
    after: [.integer(countName, smallCount)], shows: "small"),
]

private var doublingView: some RemoteView {
  RemoteVStack {
    RemoteText(status)
    tapBox.onTapGesture(.set(status, toText: "\(status)\(status)"))
  }
}

@Suite struct RemoteSetTextTests {
  @Test(arguments: textRows)
  fileprivate func aTapWritesTheComputedTextToTheVariable(row: TextRow) throws {
    let played = try play(tapView(.set(status, toText: row.text())))
    played.apply(row.hostWrites)

    try played.tap(at: firstSecond)

    #expect(try played.texts(atFrame: laterSecond) == [row.expected])
  }

  @Test(arguments: ["Done", ""])
  func aLiteralWritesTheBytesOfTheStringOverload(literal: String) {
    let computed = encoded(tapView(.set(status, toText: RemoteString(literal))))
    let constant = encoded(tapView(.set(status, to: literal)))

    #expect(computed == constant)
  }

  /// A literal over the string limit is refused as `to:` refuses it: the wire writer rejects the
  /// string (Limits.java:42).
  @Test func aLiteralOverTheStringLimitIsRefusedAsTheStringOverloadRefusesIt() {
    let literal = String(repeating: "a", count: oversizedLiteralBytes)
    let refused = RemoteEncodingError.wire(
      .lengthOutOfRange(
        field: "utf8", length: oversizedLiteralBytes, min: nil, max: WireLimits.maxStringSize))

    let computed = encoded(tapView(.set(status, toText: RemoteString(literal))))
    let constant = encoded(tapView(.set(status, to: literal)))

    #expect(constant == .failure(refused))
    #expect(computed == .failure(refused))
  }

  @Test func aTextFromAnotherVariableIsNotMergedOnTheWire() throws {
    let copied = tapView(.set(status, toText: "\(other)"), reading: "\(other)")
    let merged = tapView(.set(status, toText: "\(other)!"), reading: "\(other)")

    #expect(try !operations(copied).contains { $0.opCode == .textMerge })
    #expect(try operations(merged).contains { $0.opCode == .textMerge })
  }

  @Test func aCountIsWrittenThroughAFloatTextAndAMerge() throws {
    let operations = try operations(tapView(.set(status, toText: "Count \(hostCount)")))

    #expect(operations.contains { $0.opCode == .textFromFloat })
    #expect(operations.contains { $0.opCode == .textMerge })
  }

  @Test func aSelectIsWrittenThroughATextLookup() throws {
    let operations = try operations(tapView(.set(status, toText: flagSelect("On", "Off"))))

    #expect(operations.contains { $0.opCode == .textLookup })
  }

  /// The tap stores the source's text as of the last frame (AndroidRemoteContext.java:559-563).
  @Test func aTextFromAnotherVariableIsCopiedNotFollowed() throws {
    let played = try play(tapView(.set(status, toText: "\(other)"), reading: "\(other)"))
    played.apply([.string(otherName, "w")])

    try played.tap(at: firstSecond)

    #expect(try played.texts(atFrame: 1) == ["w", "w"])
    played.apply([.string(otherName, "y")])
    #expect(try played.texts(atFrame: laterSecond) == ["w", "y"])
  }

  @Test func aSecondTapAfterAHostWriteShowsTheNewCount() throws {
    let played = try play(tapView(.set(status, toText: "Count \(hostCount)")))
    try played.tap(at: firstSecond)
    #expect(try played.texts(atFrame: 1) == ["Count 3"])
    played.apply([.integer(countName, rewrittenCount)])

    try played.tap(at: laterSecond)

    #expect(try played.texts(atFrame: thirdSecond) == ["Count 7"])
  }

  /// Copying the target to itself changes nothing.
  @Test func aTextOfOnlyTheTargetLeavesItUnchanged() throws {
    let played = try play(tapView(.set(status, toText: "\(status)")))

    try played.tap(at: firstSecond)

    #expect(try played.texts(atFrame: 1) == [statusDefault])
  }

  /// The merge reading its own target is recomputed on the next frame, so a tap after each
  /// frame appends one "!" (ValueStringChangeActionOperation.java:90-92, CoreDocument.java:2342).
  @Test func aSelfReadingTextAppendsOncePerFrameBetweenTaps() throws {
    let played = try play(tapView(.set(status, toText: "\(status)!")))

    try played.tap(at: firstSecond)
    #expect(try played.texts(atFrame: 1) == ["idle!"])
    try played.tap(at: laterSecond)

    #expect(try played.texts(atFrame: thirdSecond) == ["idle!!"])
  }

  @Test(arguments: [false, true])
  func aButtonActionAndATapGestureWriteTheSameText(isButton: Bool) throws {
    let action = RemoteAction.set(status, toText: "Count \(hostCount)")
    let view = RemoteVStack {
      RemoteText(status)
      if isButton { RemoteButton("Set", action: action) } else { tapBox.onTapGesture(action) }
    }
    let played = try play(view)

    try played.tap(at: firstSecond)

    #expect(try played.texts(atFrame: 1).first == "Count 3")
  }

  @Test func theLastTappedOfTwoButtonsWritingOneTargetWins() throws {
    let played = try play(
      tapView(.set(status, toText: "A\(hostCount)"), .set(status, toText: "B\(hostCount)")))

    try played.tap(0, at: firstSecond)
    try played.tap(1, at: 1)
    #expect(try played.texts(atFrame: 2) == ["B3"])
    try played.tap(0, at: thirdSecond)

    #expect(try played.texts(atFrame: fourthSecond) == ["A3"])
  }

  /// The actions of one tap run in list order (ClickModifierOperation.java:226-228).
  @Test func aToggleAndATextSetterInOneTapBothApply() throws {
    let played = try play(
      RemoteVStack {
        RemoteText(status)
        RemoteText(flagSelect("on", "off"))
        tapBox.onTapGesture(.toggle(flagVariable), .set(status, toText: "Count \(hostCount)"))
      })

    try played.tap(at: firstSecond)

    #expect(try played.texts(atFrame: 1) == ["Count 3", "on"])
  }

  @Test func twoTextSettersOfOneTapWriteTheirOwnTargets() throws {
    let played = try play(
      RemoteVStack {
        RemoteText(status)
        RemoteText(copy)
        tapBox.onTapGesture(
          .set(status, toText: "Count \(hostCount)"),
          .set(copy, toText: "Level \(RemoteFloat(level), decimals: 1)"))
      })

    try played.tap(at: firstSecond)

    #expect(try played.texts(atFrame: 1) == ["Count 3", "Level 1.5"])
  }

  @Test func theLaterOfTwoSettersOfOneTargetInOneTapWins() throws {
    let played = try play(
      RemoteVStack {
        RemoteText(status)
        tapBox.onTapGesture(.set(status, toText: "first"), .set(status, toText: "second"))
      })

    try played.tap(at: firstSecond)

    #expect(try played.texts(atFrame: 1) == ["second"])
  }

  @Test func aHostWriteAfterTheTapWins() throws {
    let played = try play(tapView(.set(status, toText: "Count \(hostCount)")))
    try played.tap(at: firstSecond)
    #expect(try played.texts(atFrame: 1) == ["Count 3"])

    played.apply([.string(statusName, hostWrittenText)])

    #expect(try played.texts(atFrame: laterSecond) == [hostWrittenText])
  }

  @Test func aTapAfterAHostWriteWins() throws {
    let played = try play(tapView(.set(status, toText: "Count \(hostCount)")))
    played.apply([.string(statusName, hostWrittenText)])
    #expect(try played.texts(atFrame: 0) == [hostWrittenText])

    try played.tap(at: 1)

    #expect(try played.texts(atFrame: laterSecond) == ["Count 3"])
  }

  /// A text the writer refuses as `RemoteText` refuses it is refused in a tap.
  @Test func aTextTheWriterRefusesIsRefusedInATap() {
    let refusedNumber = encoded(
      tapView(
        .set(
          status,
          toText:
            "\(RemoteFloat(refusedFloat), decimals: oneDecimal, integerDigits: tooManyIntegerDigits)"
        )))
    let conflicting = encoded(
      tapView(
        .set(status, toText: "\(RemoteVariable(otherName, default: "a"))"),
        reading: "\(RemoteVariable(otherName, default: "b"))"))

    #expect(
      refusedNumber
        == .failure(.invalidNumberFormat(integerDigits: tooManyIntegerDigits, decimals: oneDecimal))
    )
    #expect(conflicting == .failure(.conflictingVariable(name: otherName)))
  }

  @Test func aCanvasSizeReadOutsideItsCanvasIsRefusedInATap() {
    final class SizeBox: @unchecked Sendable { var width: RemoteFloat = 0 }
    let box = SizeBox()
    _ = RemoteCanvas { _, size in box.width = size.width }

    let result = encoded(tapView(.set(status, toText: "\(box.width, decimals: 0)")))

    #expect {
      try result.get()
    } throws: { error in
      if case .canvasSizeOutsideCanvas = error as? RemoteEncodingError { true } else { false }
    }
  }

  /// AndroidX throws "Text too long" in TextMerge.apply (TextMerge.java:139-140) for any
  /// merge, not only a setter's, so the writer encodes a setter as it encodes a `RemoteText`.
  @Test func aMergeOverTheMergeLimitEncodesAsARemoteTextDoes() {
    let chunk = String(repeating: "a", count: WireLimits.maxStringSize)
    let text: RemoteString =
      "\(chunk)\(hostCount)\(chunk)\(hostCount)\(chunk)\(hostCount)\(chunk)\(hostCount)\(chunk)"

    let setter = encoded(tapView(.set(status, toText: text)))
    let shown = encoded(
      RemoteVStack {
        RemoteText(status)
        RemoteText(text)
        tapBox.onTapGesture(.set(status, to: "x"))
      })

    #expect(chunksOverMergeLimit * WireLimits.maxStringSize > maxMergedUnits)
    #expect(setter.refusal == nil)
    #expect(shown.refusal == nil)
  }

  /// A Swift value interpolated into a setter text shows what a `RemoteText` of the same
  /// interpolation shows (StringUtils.java:280-289).
  @Test(arguments: [
    SwiftInterpolation("float", { "\(1.5)" }), SwiftInterpolation("integer", { "\(swiftCount)" }),
    SwiftInterpolation("string", { "\(swiftName)" }),
  ])
  fileprivate func aSwiftValueShowsWhatARemoteTextOfItShows(_ interpolation: SwiftInterpolation)
    throws
  {
    let shownByText = try play(RemoteText(interpolation.text())).texts(atFrame: 0)
    let played = try play(tapView(.set(status, toText: interpolation.text())))

    try played.tap(at: firstSecond)

    #expect(try played.texts(atFrame: laterSecond) == shownByText)
  }

  /// Canonically equal literals with different bytes are two texts, each written as given.
  @Test func canonicallyEqualLiteralsKeepTheirOwnBytes() throws {
    let played = try play(
      RemoteVStack {
        RemoteText(status)
        RemoteText(copy)
        tapBox.onTapGesture(
          .set(status, toText: RemoteString(composedE)),
          .set(copy, toText: RemoteString(decomposedE)))
      })

    try played.tap(at: firstSecond)

    #expect(
      try played.texts(atFrame: 1).map { Array($0.utf8) }
        == [Array(composedE.utf8), Array(decomposedE.utf8)])
  }

  /// Two variables each set from the other plus a suffix: a tap copies the other's text as of
  /// the last frame, so each tap grows one step.
  @Test func twoVariablesSetFromEachOtherGrowOneStepPerTap() throws {
    let first = RemoteVariable("first", default: "a")
    let second = RemoteVariable("second", default: "b")
    let played = try play(
      RemoteVStack {
        RemoteText(first)
        RemoteText(second)
        tapBox.onTapGesture(.set(first, toText: "\(second)x"))
        tapBox.onTapGesture(.set(second, toText: "\(first)x"))
      })

    try played.tap(0, at: firstSecond)
    #expect(try played.texts(atFrame: 1) == ["bx", "b"])
    try played.tap(1, at: laterSecond)
    #expect(try played.texts(atFrame: thirdSecond) == ["bx", "bxx"])
    try played.tap(0, at: fourthSecond)

    #expect(try played.texts(atFrame: fifthSecond) == ["bxxx", "bxx"])
  }

  /// A clock source is read once, at the tap: later frames keep the tapped value.
  @Test func aClockTextIsFrozenAtTheTap() throws {
    let played = try play(tapView(.set(status, toText: "\(RemoteInt(.secondOfHour))")))

    try played.tap(at: firstSecond, wallClock: clockAtTap)

    #expect(try played.texts(atFrame: 1, wallClock: clockAtTap) == ["600"])
    #expect(try played.texts(atFrame: laterSecond, wallClock: clockAfterTap) == ["600"])
  }

  /// One `RemoteString` shown by a `RemoteText` and used as the source of a setter: the
  /// setter's copy stops following it, the shown one keeps following.
  @Test func oneTextShownAndUsedAsASetterSourceStaysRightInBoth() throws {
    let shared: RemoteString = "Count \(hostCount)"
    let played = try play(
      RemoteVStack {
        RemoteText(status)
        RemoteText(shared)
        tapBox.onTapGesture(.set(status, toText: shared))
      })
    try played.tap(at: firstSecond)
    #expect(try played.texts(atFrame: 1) == ["Count 3", "Count 3"])

    played.apply([.integer(countName, rewrittenCount)])

    #expect(try played.texts(atFrame: laterSecond) == ["Count 3", "Count 7"])
  }

  /// The shared text is declared once, so the setter reuses its id (SetValueAction.kt:109-110).
  @Test func oneTextShownAndUsedAsASetterSourceIsWrittenOnce() throws {
    let shared: RemoteString = "Count \(hostCount)"
    let view = RemoteVStack {
      RemoteText(status)
      RemoteText(shared)
      tapBox.onTapGesture(.set(status, toText: shared))
    }

    let merges = try operations(view).filter { $0.opCode == .textMerge }

    #expect(merges.count == 1)
  }

  /// Each tap copies the merge status+status computed at the last frame (AndroidRemoteContext.java:559-563),
  /// so the lengths after the taps are 2000, 4000, 8000; the merges computed on those frames
  /// (4000, 8000, 16000) are within the limit.
  @Test func aSelfDoublingTextDoublesOnEveryTapBeforeTheMergeLimit() throws {
    let played = try play(doublingView)
    played.apply([.string(statusName, doublingStart)])

    let lengths = try (0..<tapBeforeMergeLimitFrame).map { tapNumber in
      try played.tap(at: Double(tapNumber))
      return try played.texts(atFrame: Double(tapNumber) + halfSecond).map(\.utf16.count)
    }

    #expect(lengths == (1...tapBeforeMergeLimitFrame).map { [doublingStartUnits << $0] })
  }

  /// The next tap makes the status 16000; the frame after it recomputes status+status = 32000
  /// units and AndroidX throws "Text too long" (RemoteComposeState.java:428-436,
  /// TextMerge.java:139-140). Known issue: the player shows the merge instead.
  @Test func aSelfDoublingTextThrowsOnTheFrameAfterTheTapThatMakesTheMergeTooLong() throws {
    let played = try play(doublingView)
    played.apply([.string(statusName, doublingStart)])
    for tapNumber in 0..<tapBeforeMergeLimitFrame {
      try played.tap(at: Double(tapNumber))
      _ = try played.texts(atFrame: Double(tapNumber) + halfSecond)
    }
    try played.tap(at: Double(tapBeforeMergeLimitFrame))

    withKnownIssue("merge limit not enforced by the player (tracked separately)") {
      #expect(throws: (any Error).self) {
        _ = try played.texts(atFrame: Double(tapBeforeMergeLimitFrame) + halfSecond)
      }
    }
  }

  /// A clock-based select encodes in a `RemoteText`, so it encodes in a setter too; only a
  /// `@RemoteState` initial value refuses it.
  @Test func aClockSelectEncodesInATapAsInARemoteText() {
    let text: RemoteString = (RemoteFloat(.hour) > RemoteFloat(dayStartHour)).select(
      ifTrue: "day", ifFalse: "night")

    let setter = encoded(tapView(.set(status, toText: text)))
    let shown = encoded(
      RemoteVStack {
        RemoteText(status)
        RemoteText(text)
        tapBox.onTapGesture(.set(status, to: "x"))
      })

    #expect(shown.refusal == nil)
    #expect(setter.refusal == nil)
  }

  /// Every reader of the written variable shows or sends the same text after tap and frame
  /// (RemoteComposeState.java:278 listeners).
  @Test func everyReaderOfTheWrittenVariableAgreesAfterTheTapAndFrame() throws {
    let played = try play(
      RemoteVStack {
        tapBox.onTapGesture(.set(status, toText: "Count \(hostCount)"))
        tapBox.onTapGesture(.host("n", value: "\(status)"))
        tapBox.onTapGesture(.set(copy, toText: "\(status)"))
        RemoteText(status)
        RemoteText("\(status)!")
        RemoteText(flagSelect("\(status)", "-"))
        RemoteText("label").accessibilityLabel("\(status)").accessibilityValue("\(status)")
        RemoteText(copy)
        RemoteButton("\(status)", action: .host("button"))
      })
    played.apply([flagOne])

    try played.tap(0, at: firstSecond)
    let shown = try played.texts(atFrame: 1)
    let sent = try played.tap(1, at: laterSecond)
    try played.tap(2, at: thirdSecond)
    let afterCopy = try played.texts(atFrame: fourthSecond)
    let accessibility = flatten(try played.player.snapshot(timeSeconds: 5).root)
      .compactMap(\.accessibility).first { $0.contentDescription != nil }

    #expect(shown == ["Count 3", "Count 3!", "Count 3", "label", "", "Count 3"])
    #expect(sent.first == .namedAction(name: "n", value: .text("Count 3")))
    #expect(afterCopy == ["Count 3", "Count 3!", "Count 3", "label", "Count 3", "Count 3"])
    #expect(accessibility?.contentDescription == "Count 3")
    #expect(accessibility?.stateDescription == "Count 3")
  }
}

extension Result where Failure == RemoteEncodingError {
  fileprivate var refusal: RemoteEncodingError? {
    if case .failure(let error) = self { error } else { nil }
  }
}

/// A Swift-valued interpolation and its name.
private struct SwiftInterpolation: Sendable, CustomTestStringConvertible {
  let testDescription: String
  let text: @Sendable () -> RemoteString

  init(_ testDescription: String, _ text: @escaping @Sendable () -> RemoteString) {
    (self.testDescription, self.text) = (testDescription, text)
  }
}

#if RemoteState
  private let editedNote = "edited"

  /// A text state: the first box rewrites it, the second box writes its text to `status`.
  private struct NoteWriter: RemoteView {
    @RemoteState private var note: RemoteString

    init(_ initial: RemoteString) { _note = RemoteState(wrappedValue: initial) }

    var body: some RemoteView {
      RemoteVStack {
        RemoteText(status)
        tapBox.onTapGesture($note.set(to: editedNote))
        tapBox.onTapGesture(.set(status, toText: "Note \(note)"))
      }
    }
  }

  extension RemoteSetTextTests {
    /// The text copies the state's value at the last frame, not the one it started with.
    @Test func aRemoteStateTextIsWrittenWithItsCurrentValue() throws {
      let played = try play(NoteWriter("saved"))

      try played.tap(0, at: firstSecond)
      _ = try played.texts(atFrame: 1)
      try played.tap(1, at: laterSecond)

      #expect(try played.texts(atFrame: thirdSecond) == ["Note \(editedNote)"])
    }
  }
#endif
