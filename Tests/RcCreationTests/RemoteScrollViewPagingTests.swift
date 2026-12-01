import Foundation
@_spi(RemoteComposeController) import RcNativePlayerCore
import RcWireOperations
import Testing

@testable import RcCreation

/// A paged `RemoteScrollView` released in the native player's session settles on a page as
/// AndroidX's `TouchExpression` settles `STOP_NOTCHES_EVEN` (touchUp, getStopPosition, apply).
@Suite struct RemoteScrollViewPagingTests {
  @Test func aReleaseAtRestPastHalfAPageSettlesOnTheNextPage() throws {
    let pagers = try OpenedPagers()

    try pagers.release(pager: .first, at: OpenedPagers.pastHalfAPage)

    #expect(
      try pagers.offset(of: .first, atSecondsAfterRelease: OpenedPagers.afterTheLongestSettle)
        == OpenedPagers.page)
  }

  @Test func aReleaseAtRestShortOfHalfAPageSettlesBack() throws {
    let pagers = try OpenedPagers()

    try pagers.release(pager: .first, at: OpenedPagers.shortOfHalfAPage)

    #expect(
      try pagers.offset(of: .first, atSecondsAfterRelease: OpenedPagers.afterTheLongestSettle) == 0)
  }

  /// `getStopPosition` aims half the slope further: a tenth of a page flung at a page per second
  /// aims at 0.6 of a page. The expression is `touch · -1`, so the finger moves towards the start.
  @Test func aFlingCarriesHalfItsSlopeBeforeSnapping() throws {
    let pagers = try OpenedPagers()
    let towardsTheEndAtAPagePerSecond = -OpenedPagers.page

    try pagers.release(
      pager: .first, at: OpenedPagers.flungFrom, fingerVelocity: towardsTheEndAtAPagePerSecond)

    #expect(
      try pagers.offset(of: .first, atSecondsAfterRelease: OpenedPagers.afterTheLongestSettle)
        == OpenedPagers.page)
  }

  /// A release whose slope is not a number does not settle, where AndroidX would ease to a NaN.
  @Test func aReleaseWithoutAFiniteVelocityIsNotSettled() throws {
    let pagers = try OpenedPagers()

    #expect(
      try !pagers.settlesOnRelease(
        pager: .first, at: OpenedPagers.pastHalfAPage, fingerVelocity: .nan))
  }

  /// Partway through, the position is AndroidX's `VelocityEasing` for this release, and the
  /// document keeps asking for frames.
  @Test func theSettleFollowsAndroidXsCurveOverFrames() throws {
    let pagers = try OpenedPagers()
    let referenceCurve = try AndroidXRelease.releaseAtRestForward()

    try pagers.release(pager: .first, at: OpenedPagers.pastHalfAPage)

    let midway = try pagers.frame(atSecondsAfterRelease: OpenedPagers.partwayThroughTheSettle)
    let expected = try referenceCurve.position(atSeconds: OpenedPagers.partwayThroughTheSettle)
    #expect(try pagers.offset(of: .first, in: midway) == expected)
    #expect(midway.needsContinuousFrames)
  }

  /// `apply` ends the settle once its duration is past: the last frame lands on the page and stops
  /// asking for frames, and a later write is not overwritten.
  @Test func theSettleEndsAndLeavesLaterWritesAlone() throws {
    let pagers = try OpenedPagers()
    let hostOffset = OpenedPagers.shortOfHalfAPage
    try pagers.release(pager: .first, at: OpenedPagers.pastHalfAPage)

    let ended = try pagers.frame(atSecondsAfterRelease: OpenedPagers.afterTheLongestSettle)
    try pagers.write(offset: hostOffset, to: .first)
    let later = try pagers.offset(
      of: .first, atSecondsAfterRelease: OpenedPagers.afterASettleStartedLast)

    #expect(!ended.needsContinuousFrames)
    #expect(later == hostOffset)
  }

  /// Port of AndroidX `TouchExpressionOperationTest.valueSetByAction_keepsValueAcrossFrames`
  /// (<https://android.googlesource.com/platform/frameworks/support/+/66ea9cc404a424fed77dbc050d7e6d3143ec8a6f/compose/remote/remote-player-view/src/test/java/androidx/compose/remote/core/operations/TouchExpressionOperationTest.kt#466>),
  /// with the write landing mid-settle, where `apply`'s override branch also ends the easing.
  @Test func aValueWrittenDuringTheSettleIsKeptAcrossFrames() throws {
    // The source's `ValueFloatChange(valueId, 60f)`, then three `drawFrame`s.
    let writtenValue: Float = 60
    let repeatedFrames = 3
    // Short enough that every frame falls inside the settle the write interrupts.
    let frameInterval: TimeInterval = 0.1
    let frameTimes = (1...repeatedFrames).map {
      OpenedPagers.partwayThroughTheSettle + TimeInterval($0) * frameInterval
    }
    let pagers = try OpenedPagers()
    try pagers.release(pager: .first, at: OpenedPagers.pastHalfAPage)
    _ = try pagers.frame(atSecondsAfterRelease: OpenedPagers.partwayThroughTheSettle)

    try pagers.write(offset: writtenValue, to: .first)

    for seconds in frameTimes {
      let frame = try pagers.frame(atSecondsAfterRelease: seconds)
      #expect(try pagers.offset(of: .first, in: frame) == writtenValue)
      #expect(!frame.needsContinuousFrames)
    }
    #expect(
      try pagers.offset(of: .first, atSecondsAfterRelease: OpenedPagers.afterTheLongestSettle)
        == writtenValue)
  }

  /// `touchDown` on the settling scroll stops its settle where its `VelocityEasing` curve is at the
  /// touch, even with no frame drawn since the release. AndroidX holds the last painted frame.
  @Test func aTouchOnTheSettlingScrollCatchesIt() throws {
    let pagers = try OpenedPagers()
    let referenceCurve = try AndroidXRelease.releaseAtRestForward()
    try pagers.release(pager: .first, at: OpenedPagers.pastHalfAPage)

    pagers.touch(pager: .first, atSecondsAfterRelease: OpenedPagers.partwayThroughTheSettle)

    let later = try pagers.offset(
      of: .first, atSecondsAfterRelease: OpenedPagers.afterTheLongestSettle)
    let atTheTouch = try referenceCurve.position(atSeconds: OpenedPagers.partwayThroughTheSettle)
    #expect(later == atTheTouch)
  }

  /// A touch at a time that is not a number is refused, as a release at one is: the settle runs on.
  @Test func aTouchAtATimeThatIsNotANumberLeavesTheSettleRunning() throws {
    let pagers = try OpenedPagers()
    let scroll = try pagers.componentID(of: .first)
    try pagers.release(pager: .first, at: OpenedPagers.pastHalfAPage)

    let caught = pagers.session.catchScroll(componentID: scroll, timeSeconds: .nan)

    #expect(caught == nil)
    #expect(
      try pagers.offset(of: .first, atSecondsAfterRelease: OpenedPagers.afterTheLongestSettle)
        == OpenedPagers.page)
  }

  /// `overrideFloat` makes no override of the value an id already holds, so `apply` eases on: a
  /// write of where the settle is now does not end it.
  @Test func aWriteOfTheSettlesOwnPositionLeavesItRunning() throws {
    let pagers = try OpenedPagers()
    try pagers.release(pager: .first, at: OpenedPagers.pastHalfAPage)
    let midway = try pagers.offset(
      of: .first, atSecondsAfterRelease: OpenedPagers.partwayThroughTheSettle)

    try pagers.write(offset: midway, to: .first)

    #expect(
      try pagers.offset(of: .first, atSecondsAfterRelease: OpenedPagers.afterTheLongestSettle)
        == OpenedPagers.page)
  }

  /// A release that starts no settle still ends the scroll's earlier one, as its touch down would.
  @Test func aRefusedReleaseEndsTheEarlierSettle() throws {
    let pagers = try OpenedPagers()
    try pagers.release(pager: .first, at: OpenedPagers.pastHalfAPage)

    let settles = try pagers.session.releaseScroll(
      componentID: try pagers.componentID(of: .first),
      sample: NativeSwiftPointerSample(x: 0, y: 0, velocityX: .nan, velocityY: 0),
      measurement: nil, timeSeconds: OpenedPagers.releasedAt)

    let later = try pagers.frame(atSecondsAfterRelease: OpenedPagers.partwayThroughTheSettle)
    #expect(!settles)
    #expect(!later.needsContinuousFrames)
  }

  /// The release resolves the document with the host's wall clock, as its frames do: a document
  /// that divides by the year settles rather than failing on a zero year.
  @Test func aReleaseReadsTheHostsWallClock() throws {
    let pagers = try OpenedPagers(alsoDividingByTheYear: true)
    let scroll = try pagers.componentID(of: .first)
    pagers.touch(pager: .first)
    try pagers.write(offset: OpenedPagers.pastHalfAPage, to: .first)

    let settles = try pagers.session.releaseScroll(
      componentID: scroll, sample: NativeSwiftPointerSample(x: 0, y: 0, velocityX: 0, velocityY: 0),
      measurement: nil, timeSeconds: OpenedPagers.releasedAt, wallClock: OpenedPagers.wallClock)

    #expect(settles)
  }

  /// Each touch expression keeps its own settle: touching and dragging the second pager leaves the
  /// first one settling onto its page.
  @Test func touchingAnotherScrollLeavesTheSettleRunning() throws {
    let pagers = try OpenedPagers()
    try pagers.release(pager: .first, at: OpenedPagers.pastHalfAPage)
    _ = try pagers.frame(atSecondsAfterRelease: OpenedPagers.partwayThroughTheSettle)

    pagers.touch(pager: .second, atSecondsAfterRelease: OpenedPagers.partwayThroughTheSettle)
    try pagers.write(offset: OpenedPagers.shortOfHalfAPage, to: .second)

    #expect(
      try pagers.offset(of: .first, atSecondsAfterRelease: OpenedPagers.afterTheLongestSettle)
        == OpenedPagers.page)
  }

  /// Two pagers released together settle independently, each onto its own nearest page.
  @Test func twoReleasedScrollsSettleIndependently() throws {
    let pagers = try OpenedPagers()

    try pagers.release(pager: .first, at: OpenedPagers.pastHalfAPage)
    try pagers.release(pager: .second, at: OpenedPagers.page + OpenedPagers.shortOfHalfAPage)

    let settled = try pagers.frame(atSecondsAfterRelease: OpenedPagers.afterTheLongestSettle)
    #expect(try pagers.offset(of: .first, in: settled) == OpenedPagers.page)
    #expect(try pagers.offset(of: .second, in: settled) == OpenedPagers.page)
  }

  /// A host that stops drawing (the app in the background) and draws again ten minutes later gets
  /// the settle's end in one frame.
  @Test func aFrameLongAfterTheReleaseLandsOnThePage() throws {
    let pagers = try OpenedPagers()
    let tenMinutes: TimeInterval = 600

    try pagers.release(pager: .first, at: OpenedPagers.pastHalfAPage)

    let back = try pagers.frame(atSecondsAfterRelease: tenMinutes)
    #expect(try pagers.offset(of: .first, in: back) == OpenedPagers.page)
    #expect(!back.needsContinuousFrames)
  }

  /// A copy taken mid-settle (a host's refining copy) settles on as the session does; a session
  /// opened again from the document starts at rest.
  @Test func aCopyCarriesTheSettleAndAReopenStartsAtRest() throws {
    let pagers = try OpenedPagers()
    try pagers.release(pager: .first, at: OpenedPagers.pastHalfAPage)
    _ = try pagers.frame(atSecondsAfterRelease: OpenedPagers.partwayThroughTheSettle)

    let copy = try pagers.copied()
    let reopened = try OpenedPagers()
    let copyLater = try copy.frame(atSecondsAfterRelease: OpenedPagers.afterTheLongestSettle)
    let atRest = try reopened.frame(atSecondsAfterRelease: OpenedPagers.afterTheLongestSettle)

    #expect(try copy.offset(of: .first, in: copyLater) == OpenedPagers.page)
    #expect(try reopened.offset(of: .first, in: atRest) == 0)
    #expect(!atRest.needsContinuousFrames)
  }

  /// Only even notches settle in the session; a plain scroll's release is left to the host.
  @Test func aScrollWithoutPagesIsNotSettled() throws {
    let plain = try OpenedPagers(pageCount: nil)

    #expect(try !plain.settlesOnRelease(pager: .first, at: OpenedPagers.pastHalfAPage))
  }

  /// The session keeps its settles under the lock that guards all its state, so releases,
  /// touches, writes, frames and copies from many threads neither crash nor corrupt a settle.
  @Test func settlesStayConsistentUnderConcurrentCalls() throws {
    let pagers = try OpenedPagers()
    let failures = ConcurrentFailures()

    DispatchQueue.concurrentPerform(iterations: OpenedPagers.concurrentCalls) { callIndex in
      do {
        try pagers.callFromAnyThread(numbered: callIndex)
      } catch {
        failures.append("call \(callIndex): \(error)")
      }
    }
    // Every concurrent call is within `afterTheLongestSettle` of the release, so a frame that long
    // after the last one has every settle over and each pager inside its travel.
    let afterTheConcurrentCalls = try pagers.frame(
      atSecondsAfterRelease: OpenedPagers.afterASettleStartedLast)
    let travel = OpenedPagers.page * Float(OpenedPagers.pageCount - 1)
    let offsetsLeft = try OpenedPagers.Pager.allCases.map {
      try pagers.offset(of: $0, in: afterTheConcurrentCalls)
    }
    try pagers.release(pager: .first, at: OpenedPagers.pastHalfAPage)
    try pagers.release(pager: .second, at: OpenedPagers.page + OpenedPagers.shortOfHalfAPage)
    let settled = try pagers.frame(
      atSecondsAfterRelease: OpenedPagers.afterASettleStartedLast
        + OpenedPagers.afterTheLongestSettle)

    #expect(failures.messages.isEmpty, "\(failures.messages)")
    #expect(!afterTheConcurrentCalls.needsContinuousFrames)
    #expect(offsetsLeft.allSatisfy { (0...travel).contains($0) }, "\(offsetsLeft)")
    #expect(try pagers.offset(of: .first, in: settled) == OpenedPagers.page)
    #expect(try pagers.offset(of: .second, in: settled) == OpenedPagers.page)
    #expect(!settled.needsContinuousFrames)
  }

  /// AndroidX `apply` adopts a float override as the position and ends the easing: a host's write
  /// by name lands, as a write by id does.
  @Test func aWriteByNameEndsTheSettle() throws {
    let pagers = try OpenedPagers(namingTheFirstPosition: NamedVariable.float)
    let hostOffset = OpenedPagers.shortOfHalfAPage
    try pagers.release(pager: .first, at: OpenedPagers.pastHalfAPage)

    #expect(pagers.session.setFloat(hostOffset, for: OpenedPagers.positionName))

    #expect(
      try pagers.offset(of: .first, atSecondsAfterRelease: OpenedPagers.afterTheLongestSettle)
        == hostOffset)
  }

  /// Clearing a float position writes the document's value back through `setFloat` (Kotlin's
  /// clear), which ends the settle there.
  @Test func clearingAFloatPositionEndsTheSettle() throws {
    let pagers = try OpenedPagers(namingTheFirstPosition: NamedVariable.float)
    let recorded = try pagers.offset(of: .first, atSecondsAfterRelease: 0)
    try pagers.release(pager: .first, at: OpenedPagers.pastHalfAPage)

    #expect(pagers.session.clearNamedValue(OpenedPagers.positionName))

    #expect(
      try pagers.offset(of: .first, atSecondsAfterRelease: OpenedPagers.afterTheLongestSettle)
        == recorded)
  }

  /// AndroidX's `updateInteger` sets no float override, so `apply` keeps easing over an integer
  /// write, and so does clearing an integer position, which Kotlin writes back with `setInteger`.
  @Test func anIntegerWriteOrClearLeavesTheSettleRunning() throws {
    let written = try OpenedPagers(namingTheFirstPosition: NamedVariable.int)
    let cleared = try OpenedPagers(namingTheFirstPosition: NamedVariable.int)
    let hostPage = 1
    try written.release(pager: .first, at: OpenedPagers.pastHalfAPage)
    try cleared.release(pager: .first, at: OpenedPagers.pastHalfAPage)

    #expect(written.session.setInteger(hostPage, for: OpenedPagers.positionName))
    #expect(cleared.session.clearNamedValue(OpenedPagers.positionName))

    for pagers in [written, cleared] {
      #expect(
        try pagers.offset(of: .first, atSecondsAfterRelease: OpenedPagers.afterTheLongestSettle)
          == OpenedPagers.page)
    }
  }

  /// A value carried from a previous session restores the float view as an override, which ends
  /// the settle as any float override does.
  @Test func aCarriedValueEndsTheSettle() throws {
    let pagers = try OpenedPagers(namingTheFirstPosition: NamedVariable.int)
    let carriedOffset = OpenedPagers.shortOfHalfAPage
    let carried = NativeSwiftNamedValue.integer(Int(carriedOffset), float: carriedOffset)
    try pagers.release(pager: .first, at: OpenedPagers.pastHalfAPage)

    #expect(pagers.session.restoreNamedValue(carried, forDeclaredName: OpenedPagers.positionName))

    #expect(
      try pagers.offset(of: .first, atSecondsAfterRelease: OpenedPagers.afterTheLongestSettle)
        == carriedOffset)
  }

  /// The player reads the stop modes RcCreation writes: one value per AndroidX `STOP_*`.
  @Test func theWritersStopModesAreThePlayers() {
    typealias Written = RemoteWriter.TouchStopMode
    typealias Read = NativeSwiftTouchStopMode
    let pairs: [(Int32, Int)] = [
      (Written.gently, Read.gently), (Written.instantly, Read.instantly), (Written.ends, Read.ends),
      (Written.notchesEven, Read.notchesEven), (Written.notchesPercents, Read.notchesPercents),
      (Written.notchesAbsolute, Read.notchesAbsolute),
      (Written.absolutePosition, Read.absolutePosition),
      (Written.notchesSingleEven, Read.notchesSingleEven),
    ]

    for (written, read) in pairs { #expect(Int(written) == read) }
  }
}

/// AndroidX's own `VelocityEasing` for `pastHalfAPage` released at rest, recorded on the JVM in
/// the core suite's fixture.
private struct AndroidXRelease: Decodable {
  let name: String
  let samples: [Sample]

  /// AndroidX's position `seconds` after the release.
  struct Sample: Decodable {
    let seconds: Float
    let position: Float
  }

  /// The fixture's case for this release.
  private static let caseName = "releaseAtRestForward"

  static func releaseAtRestForward() throws -> AndroidXRelease {
    struct Reference: Decodable { let cases: [AndroidXRelease] }
    let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .appendingPathComponent("../RcNativePlayerCoreTests/Fixtures/velocity-easing.reference.json")
    let reference = try JSONDecoder().decode(Reference.self, from: Data(contentsOf: fixture))
    return try #require(reference.cases.first { $0.name == caseName })
  }

  func position(atSeconds seconds: TimeInterval) throws -> Float {
    try #require(samples.first { TimeInterval($0.seconds) == seconds }).position
  }
}

/// Two horizontal pagers of four pages each, one viewport wide, opened in a session, and what a
/// host's layout and touches hand it.
private struct OpenedPagers {
  enum Pager: Int, CaseIterable { case first, second }

  /// One page: the viewport's width, in document pixels; AndroidX's fixture releases 0.6 of it.
  static let page: Float = 480
  static let pastHalfAPage = 0.6 * page
  static let shortOfHalfAPage = 0.4 * page
  /// Where a page-per-second fling starts: half its slope carries it on to `pastHalfAPage`.
  static let flungFrom = pastHalfAPage - page / 2
  /// As many calls as `NativeSwiftCoreTests`' concurrent session test makes.
  static let concurrentCalls = 1_000
  /// Four pages, as the AppKit suite's paged fixture has.
  static let pageCount = 4
  /// AndroidX's settles last at most two seconds (`touchUp`'s `Math.min(2, …)`).
  static let longestSettle: TimeInterval = 2
  /// A quarter of the longest settle, and one of the fixture's sample times.
  static let partwayThroughTheSettle = longestSettle / 4
  /// Past every settle, by a quarter of the longest one.
  static let afterTheLongestSettle = longestSettle + partwayThroughTheSettle
  /// Later than `afterTheLongestSettle` by as much again: past a settle started at its end.
  static let afterASettleStartedLast = 2 * afterTheLongestSettle
  /// When the tests let go, on the session's clock.
  static let releasedAt: TimeInterval = 1

  let session: NativeSwiftDocumentSession
  private let scrolls: [NativeSwiftNodeSnapshot]

  init(pageCount: Int? = Self.pageCount, alsoDividingByTheYear: Bool = false) throws {
    try self.init(
      session: NativeSwiftDocumentSession.open(
        data: Self.document(pageCount: pageCount, dividingByTheYear: alsoDividingByTheYear)
          .encodedData()))
  }

  /// Any instant: a host's frames read the year from it.
  static let wallClock = NativeSwiftWallClock(epochMillis: 0)

  /// The name a host writes the first pager's position by, when the document declares one.
  static let positionName = userNamespace + "pagerPosition"
  /// AndroidX's namespace for the named values a host writes.
  static let userNamespace = "USER:"

  /// The pagers with the first one's position also named `positionName`, of `variableType` (a
  /// `NamedVariable` type): RcCreation never names a position, but another writer may.
  init(namingTheFirstPosition variableType: Int32) throws {
    let positionID = try #require(try OpenedPagers().scrolls[Pager.first.rawValue].scrollPositionID)
    var wire = try WireDocument.load(from: Self.document(pageCount: Self.pageCount).encode())
    wire.operations.append(
      .namedVariable(
        NamedVariable(varId: Int32(positionID), varType: variableType, name: Self.positionName)))
    try self.init(session: NativeSwiftDocumentSession.open(data: Data(wire.save())))
  }

  private static func document(pageCount: Int?, dividingByTheYear: Bool = false) -> RemoteDocument {
    let year = RemoteFloat(node: .declared(Int32(NativeSwiftSystemVariables.year)))
    // The pages' own sizes do not matter: the host's measurement of each scroll is handed in.
    return RemoteDocument(width: Double(Self.page), height: Double(Self.page)) {
      RemoteVStack {
        RemoteScrollView(.horizontal, pageCount: pageCount) { Self.pages() }
        RemoteScrollView(.horizontal, pageCount: pageCount) { Self.pages() }
        if dividingByTheYear { RemoteText("\(RemoteInt(truncating: 1 / year))") }
      }
    }
  }

  private static func pages() -> some RemoteView {
    RemoteForEach(1...pageCount) { index in RemoteText("Page \(index)") }
  }

  private init(session: NativeSwiftDocumentSession) throws {
    self.session = session
    scrolls = Self.scrolls(in: try session.snapshot(timeSeconds: 0, wallClock: Self.wallClock).root)
    try #require(scrolls.count == Pager.allCases.count)
  }

  func copied() throws -> OpenedPagers {
    try OpenedPagers(session: session.detachedCopy())
  }

  /// A drag that left `pager` at `offset`, then a release with the finger at `fingerVelocity`
  /// pixels per second along the scroll.
  func release(pager: Pager, at offset: Float, fingerVelocity: Float = 0) throws {
    try #require(try settlesOnRelease(pager: pager, at: offset, fingerVelocity: fingerVelocity))
  }

  func settlesOnRelease(pager: Pager, at offset: Float, fingerVelocity: Float = 0) throws
    -> Bool
  {
    touch(pager: pager)
    try write(offset: offset, to: pager)
    // Inside the scroll; the touch expression reads only the finger's movement.
    let fingerAt = Self.page / 2
    return try session.releaseScroll(
      componentID: scrolls[pager.rawValue].componentID,
      sample: NativeSwiftPointerSample(
        x: fingerAt, y: fingerAt, velocityX: fingerVelocity, velocityY: 0),
      measurement: measurement, timeSeconds: Self.releasedAt)
  }

  /// The host's layout of either pager: one page wide, `pageCount` pages long.
  private var measurement: NativeSwiftScrollMeasurement {
    NativeSwiftScrollMeasurement(
      hostDimension: Self.page, contentDimension: Float(Self.pageCount) * Self.page,
      maxScrollPosition: nil)
  }

  func componentID(of pager: Pager) throws -> Int {
    try #require(scrolls[safe: pager.rawValue]).componentID
  }

  /// A touch down on `pager`, `seconds` after the release.
  func touch(pager: Pager, atSecondsAfterRelease seconds: TimeInterval = 0) {
    session.catchScroll(
      componentID: scrolls[pager.rawValue].componentID, timeSeconds: Self.releasedAt + seconds)
  }

  /// A write by id, as a drag or a host writes the position.
  func write(offset: Float, to pager: Pager) throws {
    let positionID = try #require(scrolls[pager.rawValue].scrollPositionID)
    try #require(session.setFloat(offset, forID: positionID))
  }

  /// The session's entry points a host may call from any thread.
  enum SessionCall: CaseIterable { case release, touch, frame, write, copy }

  /// The entry point, pager and time picked by `callIndex`, called as a host thread would: without
  /// `#require`, since a worker thread has no test to report to.
  func callFromAnyThread(numbered callIndex: Int) throws {
    let call = SessionCall.allCases[callIndex % SessionCall.allCases.count]
    let scroll = scrolls[callIndex % scrolls.count]
    let progress = Double(callIndex) / Double(Self.concurrentCalls)
    let seconds = Self.releasedAt + progress * Self.afterTheLongestSettle
    guard let positionID = scroll.scrollPositionID else { throw PagerError.noPositionVariable }

    switch call {
    case .release:
      _ = session.setFloat(Self.pastHalfAPage, forID: positionID)
      _ = try session.releaseScroll(
        componentID: scroll.componentID,
        sample: NativeSwiftPointerSample(x: 0, y: 0, velocityX: 0, velocityY: 0),
        measurement: measurement, timeSeconds: seconds)
    case .touch: session.catchScroll(componentID: scroll.componentID, timeSeconds: seconds)
    case .frame: _ = try session.snapshot(timeSeconds: seconds)
    case .write: _ = session.setFloat(Self.shortOfHalfAPage, forID: positionID)
    case .copy: _ = try session.detachedCopy().snapshot(timeSeconds: seconds)
    }
  }

  enum PagerError: Error { case noPositionVariable }

  func frame(atSecondsAfterRelease seconds: TimeInterval) throws -> NativeSwiftDocumentSnapshot {
    try session.snapshot(timeSeconds: Self.releasedAt + seconds, wallClock: Self.wallClock)
  }

  func offset(of pager: Pager, atSecondsAfterRelease seconds: TimeInterval) throws -> Float {
    try offset(of: pager, in: frame(atSecondsAfterRelease: seconds))
  }

  func offset(of pager: Pager, in frame: NativeSwiftDocumentSnapshot) throws -> Float {
    let scroll = try #require(Self.scrolls(in: frame.root)[safe: pager.rawValue])
    return scroll.scrollOffset
  }

  private static func scrolls(in node: NativeSwiftNodeSnapshot) -> [NativeSwiftNodeSnapshot] {
    (node.scrollDirection != nil ? [node] : []) + node.children.flatMap(scrolls)
  }
}

/// Failures from worker threads, which have no test context, reported by the test afterwards.
private final class ConcurrentFailures: @unchecked Sendable {
  private let lock = NSLock()
  private var recorded: [String] = []

  var messages: [String] {
    lock.withLock { recorded }
  }

  func append(_ message: String) {
    lock.withLock { recorded.append(message) }
  }
}

extension Array {
  fileprivate subscript(safe index: Int) -> Element? {
    indices.contains(index) ? self[index] : nil
  }
}
