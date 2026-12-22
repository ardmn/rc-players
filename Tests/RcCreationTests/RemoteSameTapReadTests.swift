import Foundation
@_spi(RemoteComposeController) import RcNativePlayerCore
import Testing

@testable import RcCreation

private let countName = "count"
private let otherName = "other"
private let levelName = "level"
private let resultName = "result"
private let statusName = "status"
private let flagName = "flag"
private let textName = "text"
private let hostActionName = "n"
/// The values the host variables start with; a frame is drawn before the tap.
private let initialCount = 3
private let initialLevel = 1.5
private let initialStatus = "idle"
private let writtenCount = 7
private let writtenLevel = 2.0
private let writtenText = "x"
private let doubled = 2
private let incrementedCount = initialCount + 1
private let countTimesTwoBeforeTap = Double(initialCount * doubled)
private let levelTimesTwoBeforeTap = Int(initialLevel * Double(doubled))
private let countPlusOneBeforeTap = Double(initialCount + 1)
private let countPlusOneBeforeTapText = String(initialCount + 1)
private let countPlusOneAfterTap = incrementedCount + 1
/// Terms added to `count` so the sum is longer than the integer expression word limit (32) and the
/// writer splits it.
private let termsOfALongSum = 20
/// Values two tap modifiers write to one variable.
private let firstWrittenOther = 1
private let secondWrittenOther = 2
/// The incremented count, plus 1, shown as a float.
private let writtenCountPlusOne = Double(incrementedCount + 1)
private let compoundPadding = 8.0
private let firstSecond = 0.0
private let laterSecond = 2.0

private let count = RemoteVariable(countName, default: initialCount)
private let other = RemoteVariable(otherName, default: 0)
private let level = RemoteVariable(levelName, default: initialLevel)
private let result = RemoteVariable(resultName, default: 0.0)
private let status = RemoteVariable(statusName, default: initialStatus)
private let flag = RemoteVariable(flagName, default: false)
private let text = RemoteVariable(textName, default: initialStatus)
private let flagSelect = RemoteBool(flag).select(ifTrue: "On", ifFalse: "Off")

private let incrementCount = RemoteAction.set(count, to: RemoteInt(count) + 1)
private let showCount = RemoteAction.set(status, toText: "\(count)")

private var tapBox: some RemoteView {
  RemoteColor.blue.frame(width: ConditionReaders.tapBoxSide, height: ConditionReaders.tapBoxSide)
}

/// The tap modifiers of one box: `inner` applied first, then `outer` when given.
private struct Tap: Sendable {
  let inner: [RemoteAction]
  let outer: [RemoteAction]?

  init(_ inner: RemoteAction..., outer: [RemoteAction]? = nil) {
    (self.inner, self.outer) = (inner, outer)
  }
}

/// The variables shown, then one box with the tap modifiers.
private struct Shown: RemoteView {
  let tap: Tap

  var body: some RemoteView {
    RemoteVStack {
      RemoteText("\(status)|\(count)|\(other)|\(RemoteFloat(level), decimals: 1)|\(flagSelect)")
      if let outer = tap.outer {
        tapBox.onTapGesture(tap.inner).onTapGesture(outer)
      } else {
        tapBox.onTapGesture(tap.inner)
      }
    }
  }
}

/// What `Shown` displays for the given values; every default is the value before the tap.
private func shownValues(
  status shownStatus: String = initialStatus, count shownCount: Int = initialCount,
  other shownOther: Int = 0, level shownLevel: Double = initialLevel, flag shownFlag: String = "Off"
) -> String {
  "\(shownStatus)|\(shownCount)|\(shownOther)|\(shownLevel)|\(shownFlag)"
}

/// The first shown text after one tap on the first box, and the host events the tap sent.
private func playedTap(_ view: some RemoteView) throws -> (
  shown: String?, sent: [NativeSwiftEvent]
) {
  let played = try ConditionReaders.hosted(view)
  let sent = try played.tap(at: firstSecond)
  return (try played.texts(atFrame: laterSecond).first, sent)
}

/// One cell: a description, the tap, and the reading action the encoder refuses (when it does).
private struct Row: Sendable, CustomTestStringConvertible {
  let testDescription: String
  let tap: Tap
  let refusedName: String?
  let refusedAction: Int?

  init(_ testDescription: String, _ tap: Tap, refusing name: String? = nil, atAction: Int? = nil) {
    (self.testDescription, self.tap) = (testDescription, tap)
    (refusedName, refusedAction) = (name, atAction)
  }
}

/// A text reading a variable after its write in one tap differs (TextMerge.java:135-142); across
/// tap modifiers any read does (ComponentModifiers.java:812-826).
private let refusedRows: [Row] = [
  Row(
    "a set text, then a merge reading it",
    Tap(.set(text, to: writtenText), .set(status, toText: "\(text)!")),
    refusing: textName, atAction: 1),
  Row(
    "a set level, then its formatted text",
    Tap(
      .set(level, to: RemoteFloat(writtenLevel)),
      .set(status, toText: "\(RemoteFloat(level), decimals: 1)")),
    refusing: levelName, atAction: 1),
  Row(
    "a count increment, then a merge of the count variable",
    Tap(incrementCount, .set(status, toText: "n=\(count)")), refusing: countName, atAction: 1),
  Row(
    "a text set to a merge of itself",
    Tap(.set(status, to: writtenText), .set(status, toText: "\(status)!")),
    refusing: statusName, atAction: 1),
  Row(
    "a count increment, then a host text of the count",
    Tap(incrementCount, .host(hostActionName, value: "\(count)")),
    refusing: countName, atAction: 1),
  Row(
    "the inner modifier copies the count, the outer one increments it",
    Tap(showCount, outer: [incrementCount]), refusing: countName, atAction: 1),
  Row(
    "the inner modifier increments, the outer one copies the count",
    Tap(incrementCount, outer: [showCount]), refusing: countName, atAction: 0),
  Row(
    "a bare text read by the outer modifier after the inner one writes it",
    Tap(.set(text, to: writtenText), outer: [.set(status, toText: "\(text)")]),
    refusing: textName, atAction: 0),
  Row(
    "a bare text read by the inner modifier before the outer one writes it",
    Tap(.set(status, toText: "\(text)"), outer: [.set(text, to: writtenText)]),
    refusing: textName, atAction: 1),
  Row(
    "a number set from a count the other modifier increments",
    Tap(.set(other, to: RemoteInt(count)), outer: [incrementCount]),
    refusing: countName, atAction: 1),
  Row(
    "a number set from a count the other modifier increments, other order",
    Tap(incrementCount, outer: [.set(other, to: RemoteInt(count))]),
    refusing: countName, atAction: 0),
  Row(
    "a float set from a level the other modifier sets",
    Tap(.set(level, to: writtenLevel), outer: [.set(result, to: RemoteFloat(level) * 2)]),
    refusing: levelName, atAction: 0),
  Row(
    "a toggle of a flag the other modifier toggles",
    Tap(.toggle(flag), outer: [.toggle(flag)]), refusing: flagName, atAction: 0),
  Row(
    "two modifiers writing one variable, the outer one last",
    Tap(.set(other, to: firstWrittenOther), outer: [.set(other, to: secondWrittenOther)]),
    refusing: otherName, atAction: 0),
  Row(
    "two modifiers writing one variable, the inner one last",
    Tap(.set(other, to: secondWrittenOther), outer: [.set(other, to: firstWrittenOther)]),
    refusing: otherName, atAction: 0),
  Row(
    "a computed text over a count the other modifier increments",
    Tap(incrementCount, outer: [.set(status, toText: "\(RemoteInt(count) + 1)")]),
    refusing: countName, atAction: 0),
  Row(
    "a computed text over a count the other modifier increments, other order",
    Tap(.set(status, toText: "\(RemoteInt(count) + 1)"), outer: [incrementCount]),
    refusing: countName, atAction: 1),
  Row(
    "a host text over a count the other modifier increments",
    Tap(incrementCount, outer: [.host(hostActionName, value: "\(RemoteInt(count) + 1)")]),
    refusing: countName, atAction: 0),
  Row(
    "an integer host value of a count the other modifier increments",
    Tap(incrementCount, outer: [.host(hostActionName, value: count)]),
    refusing: countName, atAction: 0),
  Row(
    "a float host value of a level the other modifier sets",
    Tap(
      .set(level, to: writtenLevel),
      outer: [.host(hostActionName, value: RemoteFloat(level))]),
    refusing: levelName, atAction: 0),
]

/// Cells that encode: the read comes first, writes no key it reads, is a bare text id, or reads
/// a number or Bool through an expression id (IntegerExpression.java:86-98).
private let allowedRows: [Row] = [
  Row("the text is read before the count is incremented", Tap(showCount, incrementCount)),
  Row(
    "a select on a condition no action writes",
    Tap(
      .toggle(flag),
      .set(status, toText: (RemoteInt(count) > 2).select(ifTrue: "On", ifFalse: "Off")))
  ),
  Row(
    "a bare text read after its write",
    Tap(.set(text, to: writtenText), .set(status, toText: "\(text)"))),
  Row("a text read with no earlier write", Tap(.set(status, toText: "\(status)!"))),
  Row(
    "an integer host value after the write",
    Tap(incrementCount, .host(hostActionName, value: count))),
  Row(
    "a number set from the written count",
    Tap(incrementCount, .set(other, to: RemoteInt(count) + 1))),
  Row(
    "two writes of one variable in one modifier",
    Tap(.set(other, to: firstWrittenOther), .set(other, to: secondWrittenOther))),
  Row("a toggle after a toggle", Tap(.toggle(flag), .toggle(flag))),
  Row("an increment and a toggle", Tap(incrementCount, .toggle(flag))),
  Row(
    "two modifiers touching disjoint keys",
    Tap(incrementCount, outer: [.set(status, toText: "\(other)")])),
  Row(
    "a text of an expression over the written count",
    Tap(incrementCount, .set(status, toText: "\(RemoteInt(count) + 1)"))),
  Row(
    "a select on the toggled flag",
    Tap(.toggle(flag), .set(status, toText: flagSelect))),
]

@Suite struct RemoteSameTapReadTests {
  @Test(arguments: refusedRows)
  fileprivate func aReadOfAnotherActionsWriteIsRefused(row: Row) throws {
    let name = try #require(row.refusedName)
    let action = try #require(row.refusedAction)

    let result = encoded(Shown(tap: row.tap))

    #expect(result == .failure(.tapTouchesAKeyAnotherActionWrites(name: name, action: action)))
  }

  @Test(arguments: allowedRows)
  fileprivate func aReadThatPlaysAlikeEncodes(row: Row) {
    let result = encoded(Shown(tap: row.tap))

    #expect(result.refusal == nil)
  }

  @Test func aTextReadBeforeTheWriteShowsThePreTapCount() throws {
    let played = try playedTap(Shown(tap: Tap(showCount, incrementCount)))

    #expect(played.shown == shownValues(status: String(initialCount), count: incrementedCount))
  }

  @Test func aBareTextReadAfterItsWriteShowsTheWrittenText() throws {
    let played = try playedTap(
      Shown(tap: Tap(.set(text, to: writtenText), .set(status, toText: "\(text)"))))

    #expect(played.shown == shownValues(status: writtenText))
  }

  @Test func aNumberSetFromTheWrittenCountSeesTheWrittenCount() throws {
    let played = try playedTap(
      Shown(tap: Tap(incrementCount, .set(other, to: RemoteInt(count) + 1))))

    #expect(
      played.shown
        == shownValues(count: incrementedCount, other: countPlusOneAfterTap))
  }

  /// A number read directly sees the value just written (IntegerExpression.java:86-98).
  @Test func aHostCountAfterTheIncrementSendsTheIncrementedCount() throws {
    let played = try playedTap(Shown(tap: Tap(incrementCount, .host(hostActionName, value: count))))

    #expect(
      played.sent == [.namedAction(name: hostActionName, value: .integer(incrementedCount))])
  }

  /// A host float of the count reads the variable's own id, just written (HostNamedActionOperation.java:104-106).
  @Test func aHostFloatOfTheCountAfterTheIncrementSendsTheIncrementedCount() throws {
    let played = try playedTap(
      Shown(tap: Tap(incrementCount, .host(hostActionName, value: RemoteFloat(RemoteInt(count))))))

    #expect(
      played.sent
        == [.namedAction(name: hostActionName, value: .float(Float(incrementedCount)))])
  }

  /// A host text of an expression reads its stored id from the last frame (IntegerExpression.java:86-98).
  @Test func aHostTextOfACountExpressionSendsTheTextFromBeforeTheTap() throws {
    let played = try playedTap(
      Shown(
        tap: Tap(incrementCount, .host(hostActionName, value: "\(RemoteInt(count) + 1)"))))

    #expect(
      played.sent
        == [.namedAction(name: hostActionName, value: .text(countPlusOneBeforeTapText))])
  }

  @Test func aFloatSetterOverAFloatViewOfTheCountSeesTheIncrementedCount() throws {
    let played = try playedTap(
      Shown(tap: Tap(incrementCount, .set(level, to: RemoteFloat(RemoteInt(count)) + 1))))

    #expect(
      played.shown == shownValues(count: incrementedCount, level: writtenCountPlusOne))
  }

  @Test func aToggleAfterAToggleSeesTheToggledFlag() throws {
    let played = try playedTap(Shown(tap: Tap(.toggle(flag), .toggle(flag))))

    #expect(played.shown == shownValues())
  }

  /// AndroidX copies the last drawn text, which read the expression's stored id
  /// (AndroidRemoteContext.java:560-562, IntegerExpression.java:86-98): 3 + 1.
  @Test func aTextOfAnExpressionOverTheWrittenCountShowsTheValueFromBeforeTheTap() throws {
    let played = try playedTap(
      Shown(tap: Tap(incrementCount, .set(status, toText: "\(RemoteInt(count) + 1)"))))

    #expect(
      played.shown == shownValues(status: countPlusOneBeforeTapText, count: incrementedCount))
  }

  /// AndroidX copies the last drawn lookup, which read the flag's stored expression id
  /// (TextLookup.java:161-169): the flag was false then.
  @Test func aSelectOnTheToggledFlagShowsTheTextFromBeforeTheTap() throws {
    let played = try playedTap(Shown(tap: Tap(.toggle(flag), .set(status, toText: flagSelect))))

    #expect(played.shown == shownValues(status: "Off", flag: "On"))
  }

  /// AndroidX stores an expression's value at the frame and reads it by id (IntegerExpression.java:
  /// 86-98, 111-118), so a number read through a nested expression sees the value before the tap.
  @Test func aHostFloatOfAnExpressionSendsTheValueFromBeforeTheTap() throws {
    let played = try playedTap(
      Shown(
        tap: Tap(incrementCount, .host(hostActionName, value: RemoteFloat(RemoteInt(count)) * 2))))

    #expect(
      played.sent
        == [.namedAction(name: hostActionName, value: .float(Float(countTimesTwoBeforeTap)))])
  }

  @Test func aFloatReadingACountExpressionSeesTheValueFromBeforeTheTap() throws {
    let played = try playedTap(
      Shown(tap: Tap(incrementCount, .set(level, to: RemoteFloat(RemoteInt(count) + 1)))))

    #expect(played.shown == shownValues(count: incrementedCount, level: countPlusOneBeforeTap))
  }

  @Test func anIntegerReadingAFloatExpressionSeesTheValueFromBeforeTheTap() throws {
    let played = try playedTap(
      Shown(
        tap: Tap(
          .set(level, to: RemoteFloat(writtenLevel)),
          .set(other, to: RemoteInt(truncating: RemoteFloat(level) * 2)))))

    #expect(
      played.shown
        == shownValues(other: levelTimesTwoBeforeTap, level: writtenLevel))
  }

  /// The writer splits a sum past the word limit: the first terms are a nested expression read by
  /// its id (before the tap), the last term is the variable itself (just written).
  @Test func aSumLongerThanTheWordLimitIsPartlyStaleAfterTheCountChanges() throws {
    let sum = (0..<termsOfALongSum).reduce(RemoteInt(count)) { total, _ in
      total + RemoteInt(count)
    }

    let played = try playedTap(Shown(tap: Tap(incrementCount, .set(other, to: sum))))

    let staleTerms = initialCount * termsOfALongSum
    #expect(
      played.shown
        == shownValues(count: incrementedCount, other: staleTerms + incrementedCount)
    )
  }

  /// A write of one name and a read of the same name declared with another default: the
  /// declaration conflict is the error, not the read.
  @Test func aConflictingDeclarationIsReportedBeforeTheRead() {
    let written = RemoteVariable("n", default: 0)
    let formatted = RemoteVariable("n", default: 1)

    let result = encoded(
      Shown(tap: Tap(.set(written, to: writtenCount), .set(status, toText: "\(formatted)"))))

    #expect(result == .failure(.conflictingVariable(name: "n")))
  }
}

/// Two boxes are two components: a tap reaches one (Component.java:1631-1633), so what one box's
/// actions write and the other's read is no read of the same tap.
private struct TwoBoxes: RemoteView {
  let first: [RemoteAction]
  let second: [RemoteAction]

  var body: some RemoteView {
    RemoteVStack {
      tapBox.onTapGesture(first)
      tapBox.onTapGesture(second)
    }
  }
}

extension RemoteSameTapReadTests {
  @Test func readsOfWritesInAnotherBoxEncode() {
    let result = encoded(
      TwoBoxes(
        first: [incrementCount, .toggle(flag), .set(level, to: writtenLevel)],
        second: [
          .set(other, to: RemoteInt(count)), .toggle(flag),
          .host(hostActionName, value: RemoteFloat(level)), showCount,
        ]))

    #expect(result.refusal == nil)
  }

  @Test func twoBoxesWritingOneVariableEncode() {
    let result = encoded(
      TwoBoxes(
        first: [.set(other, to: firstWrittenOther)],
        second: [.set(other, to: secondWrittenOther)]))

    #expect(result.refusal == nil)
  }
}

private let compoundMultiplier = RemoteVariable("multiplier", default: 1)

/// Encodes buttons and tap modifiers. A button's own action is its innermost tap modifier
/// (AndroidX runs a component's click modifiers together: ComponentModifiers.java:812-826); a tap on
/// another component is a separate tap (Component.java:1631-1633).
private func buttonTaps(
  @RemoteViewBuilder _ build: () -> some RemoteView
) -> Result<[UInt8], RemoteEncodingError> {
  encoded(RemoteVStack { build() })
}

extension RemoteSameTapReadTests {
  @Test func aButtonActionReadByAnOuterTapModifierIsRefused() {
    let result = buttonTaps {
      RemoteButton("Add", action: incrementCount).onTapGesture(showCount)
    }

    #expect(result == .failure(.tapTouchesAKeyAnotherActionWrites(name: countName, action: 0)))
  }

  @Test func aPaddingBetweenTheTwoTapModifiersDoesNotSeparateThem() {
    let result = buttonTaps {
      RemoteButton("Add", action: incrementCount).padding(RemoteFloat(compoundPadding))
        .onTapGesture(showCount)
    }

    #expect(result == .failure(.tapTouchesAKeyAnotherActionWrites(name: countName, action: 0)))
  }

  @Test func aParentTapAndAChildButtonAreSeparateTaps() {
    let result = buttonTaps {
      RemoteVStack { RemoteButton("Show", action: showCount) }.onTapGesture(incrementCount)
    }

    #expect(result.refusal == nil)
  }

  @Test func twoButtonsAreSeparateTaps() {
    let result = buttonTaps {
      RemoteButton("Add", action: incrementCount)
      RemoteButton("Show", action: showCount)
    }

    #expect(result.refusal == nil)
  }

  /// A nested expression read by its id sees the value from the last frame (IntegerExpression.java:
  /// 86-98, 111-118): the right side is 3, not the incremented 4, so `4 > 3` holds.
  @Test func aComparisonOfACompoundCountSeesTheCountFromBeforeTheTap() throws {
    let comparison =
      RemoteInt(other) + RemoteInt(incrementedCount)
      > RemoteInt(count) * RemoteInt(compoundMultiplier)

    let played = try playedTap(Shown(tap: Tap(incrementCount, .set(other, to: comparison.int))))

    #expect(played.shown == shownValues(count: incrementedCount, other: 1))
  }
}
