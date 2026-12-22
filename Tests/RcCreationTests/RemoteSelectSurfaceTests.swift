@_spi(RemoteComposeController) import RcNativePlayerCore
import RcNativePlayerTestDocuments
import Testing

@testable import RcCreation

/// Where a text select can stand besides `RemoteText`'s content: accessibility, a host action
/// value, a button title, a formatted number branch and a nested select. A condition holds when
/// its integer is non-zero (AndroidX `RemoteBoolean.kt` 214-224 at be1fd5a015b8).
@Suite struct RemoteSelectSurfaceTests {
  private static let yesText = "yes"
  private static let noText = "no"
  private static let fullText = "full"
  private static let emptyText = "empty"
  private static let pickActionName = "pick"
  /// The button's action name; the test reads only the title.
  private static let tapActionName = "tap"
  private static let titleName = "title"
  private static let titleDefault = "A"
  private static let titleWritten = "B"
  private static let noTitle = "none"
  private static let levelName = "level"

  private let host = ConditionHost()
  private var flag: RemoteBool { host.a }
  private var flagName: String { host.boolA.name }

  private func tapBox() -> some RemoteView {
    RemoteColor.blue.frame(width: ConditionReaders.tapBoxSide, height: ConditionReaders.tapBoxSide)
  }

  private func open(_ view: some RemoteView) throws -> NativeSwiftDocumentSession {
    try ConditionReaders.open(view)
  }

  private func accessibilityStrings(_ session: NativeSwiftDocumentSession) throws -> [String?] {
    let node = try #require(
      try session.snapshot().root.allNodes().compactMap(\.accessibility).first)
    return [node.contentDescription, node.stateDescription]
  }

  private func setFlag(_ hostValue: Int, in session: NativeSwiftDocumentSession) {
    #expect(session.setInteger(hostValue, for: flagName))
  }

  @Test func aSelectAsAnAccessibilityLabelAndValueFollowsTheCondition() throws {
    let session = try open(
      tapBox().accessibilityLabel(
        flag.select(ifTrue: RemoteString(Self.yesText), ifFalse: RemoteString(Self.noText))
      )
      .accessibilityValue(
        flag.select(ifTrue: RemoteString(Self.fullText), ifFalse: RemoteString(Self.emptyText))))
    var states = [try accessibilityStrings(session)]

    setFlag(ConditionFixtures.oneHostInt, in: session)
    states.append(try accessibilityStrings(session))
    setFlag(ConditionFixtures.zeroHostInt, in: session)
    states.append(try accessibilityStrings(session))

    #expect(
      states == [
        [Self.noText, Self.emptyText], [Self.yesText, Self.fullText],
        [Self.noText, Self.emptyText],
      ])
  }

  @Test func aSelectAsAnAccessibilityLabelFollowsAHostTextBranch() throws {
    let title = RemoteVariable(Self.titleName, default: Self.titleDefault)
    let session = try open(
      tapBox().accessibilityLabel(
        flag.select(ifTrue: "\(title)", ifFalse: RemoteString(Self.noTitle))))
    var labels = [try accessibilityStrings(session)[0]]

    setFlag(ConditionFixtures.oneHostInt, in: session)
    labels.append(try accessibilityStrings(session)[0])
    #expect(session.setString(Self.titleWritten, for: Self.titleName))
    labels.append(try accessibilityStrings(session)[0])
    setFlag(ConditionFixtures.zeroHostInt, in: session)
    labels.append(try accessibilityStrings(session)[0])

    #expect(labels == [Self.noTitle, Self.titleDefault, Self.titleWritten, Self.noTitle])
  }

  @Test func aSelectAsAHostActionValueSendsTheChosenTextAfterEachConditionWrite() throws {
    let session = try open(
      tapBox().onTapGesture(
        .host(
          Self.pickActionName,
          value: flag.select(ifTrue: RemoteString(Self.yesText), ifFalse: RemoteString(Self.noText))
        )))
    let hostValues = [
      ConditionFixtures.zeroHostInt, ConditionFixtures.oneHostInt, ConditionFixtures.zeroHostInt,
    ]
    var sent: [NativeSwiftEvent?] = []

    for (second, hostValue) in hostValues.enumerated() {
      setFlag(hostValue, in: session)
      // Draws a frame, as a host does between a write and the next tap, then taps the box.
      _ = try session.snapshot(timeSeconds: Double(second))
      let box = try #require(
        try session.snapshot().root.allNodes().first(where: \.isClickable))
      sent.append(
        try session.click(componentID: box.componentID, timeSeconds: Double(second))?.first)
    }

    #expect(
      sent
        == [Self.noText, Self.yesText, Self.noText].map {
          .namedAction(name: Self.pickActionName, value: .text($0))
        })
  }

  @Test func aButtonTitledWithASelectShowsTheChosenText() throws {
    let session = try open(
      RemoteButton(
        flag.select(ifTrue: RemoteString(Self.yesText), ifFalse: RemoteString(Self.noText)),
        action: .host(Self.tapActionName)))
    var titles = [try session.shownTexts()]

    setFlag(ConditionFixtures.oneHostInt, in: session)
    titles.append(try session.shownTexts())
    setFlag(ConditionFixtures.zeroHostInt, in: session)
    titles.append(try session.shownTexts())

    #expect(titles == [[Self.noText], [Self.yesText], [Self.noText]])
  }

  /// StringUtils.java:131-247 at be1fd5a015b8 formats 2.5 and -1.25 with two decimals.
  @Test func aFloatBranchWithTwoDecimalsShowsTwoDecimals() throws {
    let defaultLevel = 2.5
    let writtenLevel: Float = -1.25
    let level: RemoteString =
      "\(RemoteFloat(RemoteVariable(Self.levelName, default: defaultLevel)), decimals: 2)"
    let session = try open(
      RemoteVStack {
        RemoteText(flag.select(ifTrue: level, ifFalse: RemoteString(Self.noText)))
        RemoteText(level)
      })
    setFlag(ConditionFixtures.oneHostInt, in: session)
    var shown = [try session.shownTexts()]

    #expect(session.setFloat(writtenLevel, for: Self.levelName))
    shown.append(try session.shownTexts())

    #expect(shown == [["2.50", "2.50"], ["-1.25", "-1.25"]])
  }

  @Test func aBoolVariableSelectShowsTheTextOfItsHostValue() throws {
    let session = try open(
      RemoteText(
        host.boolA.select(ifTrue: RemoteString(Self.yesText), ifFalse: RemoteString(Self.noText))))
    var titles = [try session.shownTexts()]

    setFlag(ConditionFixtures.oneHostInt, in: session)
    titles.append(try session.shownTexts())
    setFlag(ConditionFixtures.zeroHostInt, in: session)
    titles.append(try session.shownTexts())

    #expect(titles == [[Self.noText], [Self.yesText], [Self.noText]])
  }

  /// Nested selects pick as nested `RemoteIf`s do, over every non-zero and zero host value.
  @Test(
    arguments: ConditionFixtures.nonZeroHostInts + ConditionFixtures.boolContractHostInts,
    ConditionFixtures.innerHostInts)
  func nestedSelectsShowWhatNestedRemoteIfsShow(outerHost: Int, innerHost: Int) throws {
    let both = "AB"
    let outerOnly = "A-"
    let neither = "--"
    let session = try open(
      RemoteVStack {
        RemoteIf(host.a) {
          RemoteIf(host.b) {
            RemoteText(both)
          } else: {
            RemoteText(outerOnly)
          }
        } else: {
          RemoteText(neither)
        }
        RemoteText(
          host.a.select(
            ifTrue: host.b.select(
              ifTrue: RemoteString(both), ifFalse: RemoteString(outerOnly)),
            ifFalse: RemoteString(neither)))
      })
    #expect(session.setInteger(outerHost, for: host.boolA.name))
    #expect(session.setInteger(innerHost, for: host.boolB.name))

    let shown = try session.shownTexts()

    let branch = outerHost != 0 ? (innerHost != 0 ? both : outerOnly) : neither
    #expect(shown == [branch, branch])
  }
}
