import Foundation
import Testing

@testable @_spi(Conformance) import RcNativePlayerCore

/// The measured scroll-extent set: each host layout pass replaces it, a scroll that left the layout
/// loads nothing, and a change of it at the shown instant refines that frame without running it
/// again. AndroidX loads a scroll's extents in its `layout`, which only a painted component runs
/// (`ScrollModifierOperation.layout`, ScrollModifierOperation.java:268-286, called from
/// `LayoutComponent.internalPaintingComponent`, LayoutComponent.java:573, at eea249910d72).
@Suite struct NativeSwiftScrollExtentSetTests {
  /// How a host hands its layout to the session.
  enum Route: CaseIterable, CustomStringConvertible {
    /// AppKit: each request carries the layout it measured (`refineBoundGeometry`).
    case measuredInTheRequest
    /// UIKit: the layout is published, then the next request resolves it.
    case publishedBeforeTheRequest

    var description: String {
      switch self {
      case .measuredInTheRequest: "measured in the request"
      case .publishedBeforeTheRequest: "published before the request"
      }
    }
  }

  // MARK: A scroll appears, leaves, shrinks

  /// A scroll first laid out at the shown instant loads its maximum into that frame, which still
  /// runs its RUN_ACTION and effects once (CoreDocument.paint runs actions once per paint,
  /// CoreDocument.java:2350-2490).
  @Test(arguments: Route.allCases)
  func aScrollThatAppearsAtTheShownInstantLoadsWithoutRunningTheFrameAgain(route: Route) throws {
    let session = try Self.openCountingDocument()
    _ = try session.snapshot(timeSeconds: Self.shownInstant)
    _ = session.takeFrameEffects()

    try Self.request(
      session, at: Self.shownInstant, layingOut: [Self.lateBoxID: Self.longContent], via: route)

    #expect(Self.doubledMaximum(session) == Self.doubled(Self.longContent))
    #expect(Self.runActionCount(session) == 1)
    #expect(session.takeFrameEffects().isEmpty)
  }

  /// A scroll that left the layout loads nothing, so its maximum keeps the value it loaded last,
  /// as an AndroidX variable keeps its last `loadFloat`.
  @Test(arguments: Route.allCases)
  func aScrollThatLeftTheLayoutKeepsTheMaximumItLoadedLast(route: Route) throws {
    let session = try Self.openCountingDocument()
    try Self.request(
      session, at: Self.shownInstant, layingOut: [Self.lateBoxID: Self.longContent], via: route)

    try Self.request(session, at: Self.laterInstant, layingOut: [:], via: route)

    #expect(Self.doubledMaximum(session) == Self.doubled(Self.longContent))
    #expect(Self.runActionCount(session) == 2)
  }

  /// Reviewer case S17: two scrolls write one maximum variable. The layout measures the later
  /// scroll, then only the earlier one; the later one is gone, so only the earlier one loads.
  @Test(arguments: Route.allCases)
  func onlyTheScrollStillLaidOutLoadsASharedMaximumAtTheNextFrame(route: Route) throws {
    let session = try Self.openCountingDocument()
    try Self.request(
      session, at: Self.shownInstant, layingOut: [Self.lateBoxID: Self.longContent], via: route)
    let whileTheLaterScrollIsLaidOut = Self.doubledMaximum(session)

    try Self.request(
      session, at: Self.laterInstant, layingOut: [Self.earlyBoxID: Self.shortContent], via: route)

    #expect(whileTheLaterScrollIsLaidOut == Self.doubled(Self.longContent))
    #expect(Self.doubledMaximum(session) == Self.doubled(Self.shortContent))
    #expect(Self.runActionCount(session) == 2)
  }

  /// S17 at the shown instant: the replaced set refines the frame, so the shared maximum follows the
  /// scroll still laid out and nothing runs again.
  @Test(arguments: Route.allCases)
  func onlyTheScrollStillLaidOutLoadsASharedMaximumAtTheShownInstant(route: Route) throws {
    let session = try Self.openCountingDocument()
    try Self.request(
      session, at: Self.shownInstant, layingOut: [Self.lateBoxID: Self.longContent], via: route)
    _ = session.takeFrameEffects()

    try Self.request(
      session, at: Self.shownInstant, layingOut: [Self.earlyBoxID: Self.shortContent], via: route)

    #expect(Self.doubledMaximum(session) == Self.doubled(Self.shortContent))
    #expect(Self.runActionCount(session) == 1)
    #expect(session.takeFrameEffects().isEmpty)
  }

  /// Two scrolls laid out together load a shared maximum in paint order, so the later sibling's
  /// load is the one that stays, whichever is longer.
  @Test(arguments: Route.allCases, [(shortContent, longContent), (longContent, shortContent)])
  func theLaterOfTwoLaidOutScrollsLoadsASharedMaximumLast(
    route: Route, contents: (early: Float, late: Float)
  ) throws {
    let session = try Self.openCountingDocument()

    try Self.request(
      session, at: Self.shownInstant,
      layingOut: [Self.earlyBoxID: contents.early, Self.lateBoxID: contents.late], via: route)

    #expect(Self.doubledMaximum(session) == Self.doubled(contents.late))
  }

  /// A shorter content loads the shorter maximum (content less viewport), at the next frame and at
  /// the shown instant alike; at the shown instant nothing runs again.
  @Test(arguments: Route.allCases, [shownInstant, laterInstant])
  func aShrinkingContentLoadsTheShorterMaximum(route: Route, secondInstant: TimeInterval) throws {
    let session = try Self.openCountingDocument()
    try Self.request(
      session, at: Self.shownInstant, layingOut: [Self.lateBoxID: Self.longContent], via: route)

    try Self.request(
      session, at: secondInstant, layingOut: [Self.lateBoxID: Self.shortContent], via: route)

    #expect(Self.doubledMaximum(session) == Self.doubled(Self.shortContent))
    #expect(Self.runActionCount(session) == (secondInstant == Self.shownInstant ? 1 : 2))
  }

  // MARK: Non-finite measurements

  /// A non-finite measurement is rejected at the boundary: the maximum keeps its finite value and
  /// nothing runs again at the shown instant.
  @Test(arguments: Route.allCases, nonFiniteMeasurements)
  func aNonFiniteMeasurementLoadsNothing(
    route: Route, measurement: NativeSwiftScrollMeasurement
  ) throws {
    let session = try Self.openCountingDocument()
    try Self.request(
      session, at: Self.shownInstant, layingOut: [Self.lateBoxID: Self.longContent], via: route)
    _ = session.takeFrameEffects()

    try Self.request(
      session, at: Self.shownInstant, measuring: [Self.lateBoxID: measurement], via: route)
    let atTheShownInstant = Self.doubledMaximum(session)
    try Self.request(session, at: Self.laterInstant, measuring: [:], via: route)

    #expect(atTheShownInstant == Self.doubled(Self.longContent))
    #expect(Self.doubledMaximum(session) == Self.doubled(Self.longContent))
    #expect(Self.runActionCount(session) == 2)
  }

  /// Reviewer cases S14 and S15: a non-finite measurement on a document that reads nothing else
  /// changes nothing, so every later request reuses the accepted frame.
  @Test(arguments: Route.allCases, nonFiniteMeasurements)
  func aNonFiniteMeasurementKeepsTheAcceptedFrameReused(
    route: Route, measurement: NativeSwiftScrollMeasurement
  ) throws {
    let session = try NativeSwiftDocumentSession.open(data: Self.stillDocument)
    // The AppKit host measures the box in every request, so its first frame already has it.
    let firstLayout = route == .measuredInTheRequest ? [Self.lateBoxID: measurement] : [:]
    try Self.request(session, at: Self.shownInstant, measuring: firstLayout, via: route)
    let accepted = try #require(session.accepted)

    for seconds in [Self.shownInstant, Self.shownInstant, Self.laterInstant] {
      try Self.request(session, at: seconds, measuring: [Self.lateBoxID: measurement], via: route)
      #expect(session.accepted === accepted, "request at \(seconds)")
    }
    #expect(Self.doubledMaximum(session) == 0)
  }

  // MARK: The same set again

  /// The same set again is no change: the published one reports nothing loaded, and every later
  /// request reuses the accepted frame of a document that reads nothing else.
  @Test(arguments: Route.allCases)
  func theSameSetAgainReusesTheAcceptedFrame(route: Route) throws {
    let session = try NativeSwiftDocumentSession.open(data: Self.stillDocument)
    let layout = [Self.lateBoxID: Self.longContent]
    try Self.request(session, at: Self.shownInstant, layingOut: layout, via: route)
    let accepted = try #require(session.accepted)

    for seconds in [Self.shownInstant, Self.shownInstant, Self.laterInstant] {
      try Self.request(session, at: seconds, layingOut: layout, via: route)
      #expect(session.accepted === accepted, "request at \(seconds)")
    }
    #expect(Self.doubledMaximum(session) == Self.doubled(Self.longContent))
  }

  /// Publishing the set the session already holds reports that nothing loaded.
  @Test func publishingTheSameSetAgainLoadsNothing() throws {
    let session = try Self.openCountingDocument()
    _ = try session.snapshot(timeSeconds: Self.shownInstant)
    let layout = Self.scrollLayout([Self.lateBoxID: Self.longContent])

    let first = session.publishScrollLayout(layout)
    let again = session.publishScrollLayout(layout)

    #expect(first)
    #expect(!again)
  }

  /// The same set again at the shown instant runs nothing again on a counting document.
  @Test(arguments: Route.allCases)
  func theSameSetAgainAtTheShownInstantRunsNothing(route: Route) throws {
    let session = try Self.openCountingDocument()
    let layout = [Self.lateBoxID: Self.longContent]
    try Self.request(session, at: Self.shownInstant, layingOut: layout, via: route)
    _ = session.takeFrameEffects()

    try Self.request(session, at: Self.shownInstant, layingOut: layout, via: route)

    #expect(Self.runActionCount(session) == 1)
    #expect(session.takeFrameEffects().isEmpty)
  }

  // MARK: Session copy and a new document

  /// Reviewer case M12: a copy carries the set, so publishing the same set to it loads nothing.
  @Test func aCopyCarriesThePublishedSet() throws {
    let session = try Self.openCountingDocument()
    _ = try session.snapshot(timeSeconds: Self.shownInstant)
    let layout = Self.scrollLayout([Self.lateBoxID: Self.longContent])
    session.publishScrollLayout(layout)
    _ = try session.snapshot(timeSeconds: Self.shownInstant)

    let copy = session.detachedCopy()

    #expect(!copy.publishScrollLayout(layout))
  }

  /// A copy taken between a publish and the request that resolves it still resolves the published
  /// set at the shown instant.
  @Test func aCopyResolvesASetPublishedBeforeItWasTaken() throws {
    let session = try Self.openCountingDocument()
    _ = try session.snapshot(timeSeconds: Self.shownInstant)
    session.publishScrollLayout(Self.scrollLayout([Self.lateBoxID: Self.longContent]))

    let copy = session.detachedCopy()
    _ = try copy.snapshot(timeSeconds: Self.shownInstant)

    #expect(Self.doubledMaximum(copy) == Self.doubled(Self.longContent))
  }

  /// A copy's set is its own: a layout published to the copy leaves the original's set and values
  /// as they were.
  @Test func aCopysLayoutLeavesTheOriginalAsItWas() throws {
    let session = try Self.openCountingDocument()
    _ = try session.snapshot(timeSeconds: Self.shownInstant)
    let layout = Self.scrollLayout([Self.lateBoxID: Self.longContent])
    session.publishScrollLayout(layout)
    _ = try session.snapshot(timeSeconds: Self.shownInstant)
    let copy = session.detachedCopy()

    copy.publishScrollLayout(Self.scrollLayout([Self.lateBoxID: Self.shortContent]))
    _ = try copy.snapshot(timeSeconds: Self.laterInstant)
    _ = try session.snapshot(timeSeconds: Self.laterInstant)

    #expect(Self.doubledMaximum(copy) == Self.doubled(Self.shortContent))
    #expect(Self.doubledMaximum(session) == Self.doubled(Self.longContent))
    #expect(!session.publishScrollLayout(layout))
  }

  /// A new document starts with no set: nothing is loaded until its host lays it out, and the
  /// first layout loads.
  @Test func aNewDocumentStartsWithNoSet() throws {
    let earlier = try Self.openCountingDocument()
    _ = try earlier.snapshot(timeSeconds: Self.shownInstant)
    let layout = Self.scrollLayout([Self.lateBoxID: Self.longContent])
    earlier.publishScrollLayout(layout)

    let session = try Self.openCountingDocument()
    _ = try session.snapshot(timeSeconds: Self.shownInstant)

    #expect(Self.doubledMaximum(session) == 0)
    #expect(session.publishScrollLayout(layout))
  }

  // MARK: Documents and measurements

  /// Two scrolled boxes, in this order, whose scrolls write one maximum variable, as two
  /// state-layout variants of one scroller would.
  static let earlyBoxID = 9
  static let lateBoxID = 10
  static let earlyPositionID = 195
  static let earlyNotchMaxID = 197
  static let latePositionID = 295
  static let lateNotchMaxID = 297
  static let sharedMaxID = 196
  /// An expression that doubles the shared maximum.
  static let doubledMaxID = 198
  static let maximumMultiplier: Float = 2
  /// The RUN_ACTION counter, its successor, and the sound the root plays once per frame.
  static let counterID = 500
  static let counterPlusOneID = 501
  static let soundID = 62
  /// Any non-empty sound.
  static let soundBytes = Data([1])
  /// A vertical viewport and two contents longer than it. With no touch expression AndroidX caps
  /// nothing, so the maximum is content less viewport (ScrollModifierOperation.java:276-283).
  static let viewport: Float = 100
  static let shortContent = 2 * viewport
  static let longContent = 4 * viewport
  /// Two instants, so the second request is a new frame.
  static let shownInstant: TimeInterval = 0
  static let laterInstant: TimeInterval = 1
  /// Measurements a host could report that hold a non-finite length.
  static let nonFiniteMeasurements = [
    NativeSwiftScrollMeasurement(
      hostDimension: .nan, contentDimension: longContent, maxScrollPosition: nil),
    NativeSwiftScrollMeasurement(
      hostDimension: viewport, contentDimension: .infinity, maxScrollPosition: nil),
    NativeSwiftScrollMeasurement(
      hostDimension: viewport, contentDimension: .nan, maxScrollPosition: nil),
  ]

  /// The doubled maximum AndroidX loads for a scroll whose content is `content` long.
  static func doubled(_ content: Float) -> Float { (content - viewport) * maximumMultiplier }

  /// The two scrolls and the doubled maximum; `counting` adds a RUN_ACTION that steps the counter
  /// and a sound played once per frame.
  static func document(counting: Bool) -> Data {
    ResolutionTestDocument.data(side: ResolutionTestDocument.largeSide) { document in
      for valueID in [
        earlyPositionID, earlyNotchMaxID, latePositionID, lateNotchMaxID, sharedMaxID,
      ] {
        document.floatConstant(valueID, 0)
      }
      document.floatExpression(
        doubledMaxID, [.variable(sharedMaxID), .literal(maximumMultiplier), .multiply])
      if counting {
        document.floatConstant(counterID, 0)
        document.floatExpression(counterPlusOneID, [.variable(counterID), .literal(1), .add])
        document.sound(soundID, soundBytes)
      }
      document.root { root in
        if counting {
          root.runAction { $0.setFloat(counterID, toExpression: counterPlusOneID) }
          root.playSound(soundID)
        }
        for (boxID, positionID, notchMaxID) in [
          (earlyBoxID, earlyPositionID, earlyNotchMaxID),
          (lateBoxID, latePositionID, lateNotchMaxID),
        ] {
          root.box(componentID: boxID) { box in
            box.scroll(
              .vertical, positionID: positionID, maxID: sharedMaxID, notchMaxID: notchMaxID)
          }
        }
      }
    }
  }

  static let stillDocument = document(counting: false)

  static func openCountingDocument() throws -> NativeSwiftDocumentSession {
    try NativeSwiftDocumentSession.open(data: document(counting: true))
  }

  static func doubledMaximum(_ session: NativeSwiftDocumentSession) -> Float? {
    session.currentValues().floats[doubledMaxID]
  }

  static func runActionCount(_ session: NativeSwiftDocumentSession) -> Float? {
    session.currentValues().floats[counterID]
  }

  /// Each box's scroll laid out over its content's length in the viewport.
  static func scrollLayout(_ contentLengths: [Int: Float]) -> [Int: NativeSwiftScrollMeasurement] {
    contentLengths.mapValues {
      NativeSwiftScrollMeasurement(
        hostDimension: viewport, contentDimension: $0, maxScrollPosition: nil)
    }
  }

  /// A request at `timeSeconds` after a layout of each box over its content's length, via `route`.
  static func request(
    _ session: NativeSwiftDocumentSession, at timeSeconds: TimeInterval,
    layingOut contentLengths: [Int: Float], via route: Route
  ) throws {
    try request(session, at: timeSeconds, measuring: scrollLayout(contentLengths), via: route)
  }

  /// A request at `timeSeconds` after a layout that measured `scrolls`, via `route`.
  static func request(
    _ session: NativeSwiftDocumentSession, at timeSeconds: TimeInterval,
    measuring scrolls: [Int: NativeSwiftScrollMeasurement], via route: Route
  ) throws {
    switch route {
    case .measuredInTheRequest:
      _ = try session.snapshot(
        timeSeconds: timeSeconds,
        measuredComponents: scrolls.mapValues {
          NativeSwiftMeasuredSize(width: viewport, height: viewport, scroll: $0)
        })
    case .publishedBeforeTheRequest:
      session.publishScrollLayout(scrolls)
      _ = try session.snapshot(timeSeconds: timeSeconds)
    }
  }
}
