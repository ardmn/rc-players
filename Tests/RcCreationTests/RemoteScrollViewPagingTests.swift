import Foundation
import RcNativePlayerCore
import Testing

@testable import RcCreation

/// A paged `RemoteScrollView` released in the native player's session settles on a page as
/// AndroidX's `TouchExpression` settles `STOP_NOTCHES_EVEN` (touchUp, getStopPosition, apply).
@Suite struct RemoteScrollViewPagingTests {
  @Test func aReleaseAtRestPastHalfAPageSettlesOnTheNextPage() throws {
    let pager = try OpenedPagers()

    try pager.release(.first, at: 0.6 * OpenedPagers.page)

    #expect(
      try pager.offset(.first, atSecondsAfterRelease: OpenedPagers.afterTheLongestSettle)
        == OpenedPagers.page)
  }

  @Test func aReleaseAtRestShortOfHalfAPageSettlesBack() throws {
    let pager = try OpenedPagers()

    try pager.release(.first, at: 0.4 * OpenedPagers.page)

    #expect(
      try pager.offset(.first, atSecondsAfterRelease: OpenedPagers.afterTheLongestSettle) == 0)
  }

  /// `getStopPosition` carries a fling half its slope further: a tenth of a page flung on at a page
  /// per second aims at 0.6 of a page, the next page. The touch expression is `touch · -1`, so a
  /// finger moving towards the start moves the position towards the end.
  @Test func aFlingCarriesHalfItsSlopeBeforeSnapping() throws {
    let pager = try OpenedPagers()
    let towardsTheEnd = -OpenedPagers.page

    try pager.release(.first, at: 0.1 * OpenedPagers.page, fingerVelocity: towardsTheEnd)

    #expect(
      try pager.offset(.first, atSecondsAfterRelease: OpenedPagers.afterTheLongestSettle)
        == OpenedPagers.page)
  }

  /// The settle is AndroidX's curve: partway through it, the position is between the release and
  /// the page, and the document keeps asking for frames.
  @Test func theSettleMovesOverFramesAndAsksForThem() throws {
    let pager = try OpenedPagers()
    let released = 0.6 * OpenedPagers.page

    try pager.release(.first, at: released)

    let midway = try pager.frame(atSecondsAfterRelease: OpenedPagers.partwayThroughTheSettle)
    let offset = try pager.offset(.first, in: midway)
    #expect(offset > released && offset < OpenedPagers.page)
    #expect(midway.needsContinuousFrames)
  }

  /// `apply` ends the settle once its duration is past: the last frame lands on the page, the
  /// document stops asking for frames, and a later write is not overwritten.
  @Test func theSettleEndsAndLeavesLaterWritesAlone() throws {
    let pager = try OpenedPagers()
    try pager.release(.first, at: 0.6 * OpenedPagers.page)
    let ended = try pager.frame(atSecondsAfterRelease: OpenedPagers.afterTheLongestSettle)
    let hostOffset: Float = 30

    try pager.write(hostOffset, to: .first)

    #expect(!ended.needsContinuousFrames)
    #expect(
      try pager.offset(.first, atSecondsAfterRelease: 2 * OpenedPagers.afterTheLongestSettle)
        == hostOffset)
  }

  /// A write to the position during the settle is adopted, as `apply` adopts an override: the
  /// settle stops and the written value stays.
  @Test func aWriteDuringTheSettleStopsItWhereItWrote() throws {
    let pager = try OpenedPagers()
    try pager.release(.first, at: 0.6 * OpenedPagers.page)
    _ = try pager.frame(atSecondsAfterRelease: OpenedPagers.partwayThroughTheSettle)
    let hostOffset: Float = 30

    try pager.write(hostOffset, to: .first)

    let later = try pager.frame(atSecondsAfterRelease: OpenedPagers.afterTheLongestSettle)
    #expect(try pager.offset(.first, in: later) == hostOffset)
    #expect(!later.needsContinuousFrames)
  }

  /// `touchDown` on the settling scroll stops its settle where a frame at the touch shows it, even
  /// when no frame was drawn between the release and the touch.
  @Test func aTouchOnTheSettlingScrollCatchesIt() throws {
    let pager = try OpenedPagers()
    let released = 0.6 * OpenedPagers.page
    try pager.release(.first, at: released)
    let shownAtTheTouch = try pager.copied().offset(
      .first, atSecondsAfterRelease: OpenedPagers.partwayThroughTheSettle)

    pager.touch(.first, atSecondsAfterRelease: OpenedPagers.partwayThroughTheSettle)

    let later = try pager.offset(.first, atSecondsAfterRelease: OpenedPagers.afterTheLongestSettle)
    #expect(shownAtTheTouch > released)
    #expect(later == shownAtTheTouch)
  }

  /// Each touch expression keeps its own settle: touching and dragging the second pager leaves the
  /// first one settling onto its page.
  @Test func touchingAnotherScrollLeavesTheSettleRunning() throws {
    let pager = try OpenedPagers()
    try pager.release(.first, at: 0.6 * OpenedPagers.page)
    _ = try pager.frame(atSecondsAfterRelease: OpenedPagers.partwayThroughTheSettle)

    pager.touch(.second, atSecondsAfterRelease: OpenedPagers.partwayThroughTheSettle)
    let draggedPartOfAPage: Float = 0.2
    try pager.write(draggedPartOfAPage * OpenedPagers.page, to: .second)

    #expect(
      try pager.offset(.first, atSecondsAfterRelease: OpenedPagers.afterTheLongestSettle)
        == OpenedPagers.page)
  }

  /// Two pagers released together settle independently, each onto its own page.
  @Test func twoReleasedScrollsSettleIndependently() throws {
    let pager = try OpenedPagers()

    try pager.release(.first, at: 0.6 * OpenedPagers.page)
    try pager.release(.second, at: 1.4 * OpenedPagers.page)

    let settled = try pager.frame(atSecondsAfterRelease: OpenedPagers.afterTheLongestSettle)
    #expect(try pager.offset(.first, in: settled) == OpenedPagers.page)
    #expect(try pager.offset(.second, in: settled) == OpenedPagers.page)
  }

  /// A host that stops drawing (the app in the background) and comes back much later gets the
  /// settle's end in one frame.
  @Test func aFrameLongAfterTheReleaseLandsOnThePage() throws {
    let pager = try OpenedPagers()
    let muchLater: TimeInterval = 600

    try pager.release(.first, at: 0.6 * OpenedPagers.page)

    let back = try pager.frame(atSecondsAfterRelease: muchLater)
    #expect(try pager.offset(.first, in: back) == OpenedPagers.page)
    #expect(!back.needsContinuousFrames)
  }

  /// A copy taken mid-settle (a host's refining copy) settles on as the session does; a session
  /// opened again from the document starts at rest.
  @Test func aCopyCarriesTheSettleAndAReopenStartsAtRest() throws {
    let pager = try OpenedPagers()
    try pager.release(.first, at: 0.6 * OpenedPagers.page)
    _ = try pager.frame(atSecondsAfterRelease: OpenedPagers.partwayThroughTheSettle)

    let copy = try pager.copied()
    let reopened = try OpenedPagers()

    #expect(
      try copy.offset(.first, atSecondsAfterRelease: OpenedPagers.afterTheLongestSettle)
        == OpenedPagers.page)
    let atRest = try reopened.frame(atSecondsAfterRelease: OpenedPagers.afterTheLongestSettle)
    #expect(try reopened.offset(.first, in: atRest) == 0)
    #expect(!atRest.needsContinuousFrames)
  }

  /// Only even notches settle in the session; a plain scroll's release is left to the host.
  @Test func aScrollWithoutPagesIsNotSettled() throws {
    let plain = try OpenedPagers(pageCount: nil)

    #expect(try !plain.releaseIsSettled(.first, at: 0.6 * OpenedPagers.page))
  }
}

/// Two horizontal pagers of four pages each, one viewport wide, opened in a session, and what a
/// host's layout and touches hand it.
private struct OpenedPagers {
  enum Pager: Int { case first, second }

  /// One page: the viewport's width, in document pixels.
  static let page: Float = 200
  static let pageCount = 4
  /// AndroidX's settles last at most two seconds (`touchUp`'s `Math.min(2, …)`).
  static let afterTheLongestSettle: TimeInterval = 2.5
  /// A quarter of a 0.4-page settle, which AndroidX's defaults make last the full two seconds.
  static let partwayThroughTheSettle: TimeInterval = 0.5
  /// When the tests let go, on the session's clock.
  static let releasedAt: TimeInterval = 1

  let session: NativeSwiftDocumentSession
  private let scrolls: [NativeSwiftNodeSnapshot]

  init(pageCount: Int? = Self.pageCount) throws {
    // The pages' own sizes do not matter: the host's measurement of each scroll is handed in.
    let document = RemoteDocument(width: Double(Self.page), height: Double(Self.page)) {
      RemoteVStack {
        RemoteScrollView(.horizontal, pageCount: pageCount) { Self.pages() }
        RemoteScrollView(.horizontal, pageCount: pageCount) { Self.pages() }
      }
    }
    try self.init(session: NativeSwiftDocumentSession.open(data: document.encodedData()))
  }

  private static func pages() -> some RemoteView {
    RemoteForEach(1...pageCount) { index in RemoteText("Page \(index)") }
  }

  private init(session: NativeSwiftDocumentSession) throws {
    self.session = session
    scrolls = Self.scrolls(in: try session.snapshot(timeSeconds: 0).root)
    try #require(scrolls.count == 2)
  }

  func copied() throws -> OpenedPagers {
    try OpenedPagers(session: session.detachedCopy())
  }

  /// A drag that left `pager` at `offset`, then a release with the finger at `fingerVelocity`
  /// pixels per second along the scroll.
  func release(_ pager: Pager, at offset: Float, fingerVelocity: Float = 0) throws {
    try #require(try releaseIsSettled(pager, at: offset, fingerVelocity: fingerVelocity))
  }

  func releaseIsSettled(_ pager: Pager, at offset: Float, fingerVelocity: Float = 0) throws
    -> Bool
  {
    touch(pager)
    try write(offset, to: pager)
    let fingerAt: Float = 100
    return try session.releaseScroll(
      componentID: scrolls[pager.rawValue].componentID,
      sample: NativeSwiftPointerSample(
        x: fingerAt, y: fingerAt, velocityX: fingerVelocity, velocityY: 0),
      measurement: NativeSwiftScrollMeasurement(
        viewport: Self.page, content: Float(Self.pageCount) * Self.page, travelLimit: nil),
      timeSeconds: Self.releasedAt)
  }

  /// A touch down on `pager`, `seconds` after the release.
  func touch(_ pager: Pager, atSecondsAfterRelease seconds: TimeInterval = 0) {
    session.catchScroll(
      componentID: scrolls[pager.rawValue].componentID, timeSeconds: Self.releasedAt + seconds)
  }

  /// A write by id, as a drag or a host writes the position.
  func write(_ offset: Float, to pager: Pager) throws {
    let positionID = try #require(scrolls[pager.rawValue].scrollPositionID)
    try #require(session.setFloat(offset, forID: positionID))
  }

  func frame(atSecondsAfterRelease seconds: TimeInterval) throws -> NativeSwiftDocumentSnapshot {
    try session.snapshot(timeSeconds: Self.releasedAt + seconds)
  }

  func offset(_ pager: Pager, atSecondsAfterRelease seconds: TimeInterval) throws -> Float {
    try offset(pager, in: frame(atSecondsAfterRelease: seconds))
  }

  func offset(_ pager: Pager, in frame: NativeSwiftDocumentSnapshot) throws -> Float {
    let scroll = try #require(Self.scrolls(in: frame.root)[safe: pager.rawValue])
    return scroll.scrollOffset
  }

  private static func scrolls(in node: NativeSwiftNodeSnapshot) -> [NativeSwiftNodeSnapshot] {
    (node.scrollDirection != nil ? [node] : []) + node.children.flatMap(scrolls)
  }
}

extension Array {
  fileprivate subscript(safe index: Int) -> Element? {
    indices.contains(index) ? self[index] : nil
  }
}
