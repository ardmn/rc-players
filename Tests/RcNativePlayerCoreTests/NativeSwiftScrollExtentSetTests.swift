import Foundation
import Testing

@testable @_spi(Conformance) import RcNativePlayerCore

/// Each host layout replaces the measured scroll-extent set, as AndroidX loads extents only for
/// painted scrolls (ScrollModifierOperation.java:268-286, LayoutComponent.java:573 @eea249910d72).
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

  /// A layout with no scroll loads nothing: once the host clears its write to the maximum, the next
  /// request keeps the value the clear restored. Swift's clear restores the document's value;
  /// AndroidX keeps the last one (RemoteComposeState.java:492-498), tracked separately.
  @Test(arguments: Route.allCases)
  func aLayoutWithNoScrollLoadsNothingAfterAHostClear(route: Route) throws {
    let maximum = try Self.maximumAfterAGoneScrollAndAHostClear(via: route)

    #expect(maximum == Self.documentMaximum * Self.maximumMultiplier)
  }

  /// Both hosts state a layout with no scroll the same way, so they agree after a host clear.
  @Test func bothHostsAgreeAfterALayoutWithNoScrollAndAHostClear() throws {
    let requestMeasured = try Self.maximumAfterAGoneScrollAndAHostClear(via: .measuredInTheRequest)
    let published = try Self.maximumAfterAGoneScrollAndAHostClear(via: .publishedBeforeTheRequest)

    #expect(requestMeasured == published)
  }

  /// A request's scroll layout is its only scroll input: measured sizes without a layout keep the
  /// published set, and a layout with them replaces it.
  @Test func aRequestLoadsOnlyTheScrollLayoutItCarries() throws {
    let session = try Self.openCountingDocument()
    session.publishScrollLayout(Self.scrollLayout([Self.lateBoxID: Self.shortContent]))
    let sizes = [
      Self.lateBoxID: NativeSwiftMeasuredSize(width: Self.viewport, height: Self.viewport)
    ]
    let requestLayout = Self.scrollLayout([Self.lateBoxID: Self.longContent])

    _ = try session.snapshot(timeSeconds: Self.shownInstant, measuredComponents: sizes)
    let withoutALayout = Self.doubledMaximum(session)
    _ = try session.snapshot(
      timeSeconds: Self.laterInstant, measuredComponents: sizes, scrollLayout: requestLayout)

    #expect(withoutALayout == Self.doubled(Self.shortContent))
    #expect(Self.doubledMaximum(session) == Self.doubled(Self.longContent))
  }

  /// Two scrolls write one maximum variable. The layout measures the later scroll, then only the
  /// earlier one; the later one is gone, so only the earlier one loads.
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

  /// At the shown instant the replaced set refines the frame, so the shared maximum follows the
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

  /// A non-finite measurement on a document that reads nothing else changes nothing, so every
  /// later request reuses the accepted frame.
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

  /// A non-finite measurement rejects only its own scroll: the other scrolls of the same layout
  /// load, and the same layout again reuses the frame.
  @Test(arguments: Route.allCases, nonFiniteMeasurements)
  func aNonFiniteMeasurementRejectsOnlyItsScroll(
    route: Route, measurement: NativeSwiftScrollMeasurement
  ) throws {
    let session = try NativeSwiftDocumentSession.open(data: Self.stillDocument)
    try Self.request(
      session, at: Self.shownInstant, layingOut: [Self.lateBoxID: Self.longContent], via: route)
    let mixedLayout = Self.scrollLayout([Self.earlyBoxID: Self.shortContent])
      .merging([Self.lateBoxID: measurement]) { $1 }

    try Self.request(session, at: Self.laterInstant, measuring: mixedLayout, via: route)
    let accepted = try #require(session.accepted)
    try Self.request(session, at: Self.laterInstant, measuring: mixedLayout, via: route)

    #expect(Self.doubledMaximum(session) == Self.doubled(Self.shortContent))
    #expect(session.accepted === accepted)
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

  /// A copy carries the set, so a request at the shown instant reuses the copied frame and
  /// publishing the same set to it loads nothing.
  @Test func aCopyCarriesThePublishedSet() throws {
    let session = try Self.openCountingDocument()
    _ = try session.snapshot(timeSeconds: Self.shownInstant)
    let layout = Self.scrollLayout([Self.lateBoxID: Self.longContent])
    session.publishScrollLayout(layout)
    _ = try session.snapshot(timeSeconds: Self.shownInstant)

    let copy = session.detachedCopy()
    let copiedFrame = try #require(copy.accepted)
    _ = try copy.snapshot(timeSeconds: Self.shownInstant)

    #expect(copy.accepted === copiedFrame)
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

  // MARK: A release

  /// A release loads the extents it measured of the scroll it releases.
  @Test func aReleaseLoadsItsOwnScrollsMeasurement() throws {
    let session = try NativeSwiftDocumentSession.open(data: Self.releasableDocument)
    session.publishScrollLayout(Self.releasableLayout)
    let released = Self.scrollLayout([Self.releasableBoxID: Self.longContent])

    try Self.release(session, measuring: released[Self.releasableBoxID])

    #expect(
      session.currentValues().floats[Self.releasableMaxID] == Self.longContent - Self.viewport)
  }

  /// A release that measures nothing, what the layout measured, or a non-finite length keeps
  /// every scroll of the latest layout: the same layout again at the next frame's instant reuses
  /// that frame.
  @Test(
    arguments: [nil, scrollLayout(releasableLayoutContents)[releasableBoxID]]
      + nonFiniteMeasurements)
  func aReleaseWithoutANewValidMeasurementKeepsTheLatestLayout(
    measurement: NativeSwiftScrollMeasurement?
  ) throws {
    let session = try NativeSwiftDocumentSession.open(data: Self.releasableDocument)
    session.publishScrollLayout(Self.releasableLayout)
    _ = try session.snapshot(timeSeconds: Self.shownInstant)
    try Self.release(session, measuring: measurement)
    _ = try session.snapshot(timeSeconds: Self.laterInstant)
    let frameAfterTheRelease = try #require(session.accepted)

    session.publishScrollLayout(Self.releasableLayout)
    _ = try session.snapshot(timeSeconds: Self.laterInstant)

    #expect(session.accepted === frameAfterTheRelease)
  }

  // MARK: A refused frame

  typealias Boundary = NativeSwiftFrameBoundaryTests

  /// A layout a UIKit host publishes after the accepted frame, longer than the one that frame
  /// loaded.
  static let publishedAfterTheFrameLayout = [
    Boundary.settlingScrollBoxID: NativeSwiftScrollMeasurement(
      hostDimension: Boundary.settlingScrollMeasurement.hostDimension,
      contentDimension: 2 * Boundary.settlingScrollMeasurement.contentDimension,
      maxScrollPosition: nil)
  ]

  /// The values after the UIKit route: a layout published and resolved at the accepted instant, a
  /// second layout published, a refused frame when `refusingInBetween`, then a repeat of the
  /// accepted instant.
  static func valuesAfterAPublishedLayout(refusingInBetween: Bool) throws -> [Int: Float] {
    let session = try NativeSwiftDocumentSession.open(
      data: Boundary.refusableSettlingScrollDocument)
    session.publishScrollLayout(Boundary.settlingScrollLayout)
    _ = try session.snapshot(timeSeconds: Boundary.acceptedSeconds)
    session.publishScrollLayout(publishedAfterTheFrameLayout)
    if refusingInBetween {
      Boundary.refuse(
        session, writing: Boundary.refusingFontSize, to: Boundary.fontSizeID,
        restoring: Boundary.goodFontSize
      ) {
        _ = try session.snapshot(timeSeconds: Boundary.laterSeconds)
      }
    } else {
      #expect(session.setFloat(Boundary.goodFontSize, forID: Boundary.fontSizeID))
    }

    _ = try session.snapshot(timeSeconds: Boundary.acceptedSeconds)

    return session.currentValues().floats
  }

  /// A refused frame on the UIKit route leaves the published set: the repeat after it refines from
  /// the layout published before the refusal, as with no refused frame (frame-model invariant 6).
  @Test func aRefusedFrameLeavesThePublishedScrollLayout() throws {
    let control = try Self.valuesAfterAPublishedLayout(refusingInBetween: false)

    let afterARefusal = try Self.valuesAfterAPublishedLayout(refusingInBetween: true)

    let published = try #require(
      Self.publishedAfterTheFrameLayout[Boundary.settlingScrollBoxID])
    #expect(
      control[Boundary.settlingScrollMaximumID]
        == published.contentDimension - published.hostDimension)
    #expect(afterARefusal == control)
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
  /// The shared maximum's host name and its value in the document.
  static let maximumName = "maximum"
  static let documentMaximum: Float = 0
  /// A host write to the shared maximum.
  static let hostMaximum: Float = 50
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
  static let lastInstant: TimeInterval = 2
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
        earlyPositionID, earlyNotchMaxID, latePositionID, lateNotchMaxID,
      ] {
        document.floatConstant(valueID, 0)
      }
      document.floatConstant(sharedMaxID, documentMaximum)
      document.namedVariable(
        id: sharedMaxID, type: NativeSwiftNamedVariableType.float, name: maximumName)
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

  /// The early scroll, then one that settles on even notches with its own maximum.
  static let releasableBoxID = 11
  static let releasablePositionID = 395
  static let releasableMaxID = 396
  static let releasableNotchMaxID = 397
  static let releasableDocument = ResolutionTestDocument.data(
    side: ResolutionTestDocument.largeSide
  ) { document in
    for valueID in [earlyPositionID, earlyNotchMaxID, sharedMaxID] {
      document.floatConstant(valueID, 0)
    }
    document.root { root in
      root.box(componentID: earlyBoxID) { box in
        box.scroll(
          .vertical, positionID: earlyPositionID, maxID: sharedMaxID, notchMaxID: earlyNotchMaxID)
      }
      root.box(componentID: releasableBoxID) { box in
        box.scrollFollowingTouchOnEvenNotches(
          positionID: releasablePositionID, maximumID: releasableMaxID,
          notchMaximumID: releasableNotchMaxID)
      }
    }
  }

  /// The latest layout of `releasableDocument`'s two scrolls.
  static let releasableLayoutContents = [earlyBoxID: longContent, releasableBoxID: shortContent]
  static let releasableLayout = scrollLayout(releasableLayoutContents)

  /// Releases the releasable scroll at rest at the shown instant, with the host's `measurement`.
  static func release(
    _ session: NativeSwiftDocumentSession, measuring measurement: NativeSwiftScrollMeasurement?
  ) throws {
    _ = try session.releaseScroll(
      componentID: releasableBoxID,
      sample: NativeSwiftPointerSample(x: 0, y: 0, velocityX: 0, velocityY: 0),
      measurement: measurement, timeSeconds: shownInstant)
  }

  static func openCountingDocument() throws -> NativeSwiftDocumentSession {
    try NativeSwiftDocumentSession.open(data: document(counting: true))
  }

  static func doubledMaximum(_ session: NativeSwiftDocumentSession) -> Float? {
    session.currentValues().floats[doubledMaxID]
  }

  static func runActionCount(_ session: NativeSwiftDocumentSession) -> Float? {
    session.currentValues().floats[counterID]
  }

  /// The doubled maximum after the late scroll is laid out, leaves the layout, and the host writes
  /// the maximum and clears it; the last request lays out no scroll.
  static func maximumAfterAGoneScrollAndAHostClear(via route: Route) throws -> Float? {
    let session = try NativeSwiftDocumentSession.open(data: stillDocument)
    try request(session, at: shownInstant, layingOut: [lateBoxID: longContent], via: route)
    try request(session, at: laterInstant, layingOut: [:], via: route)
    _ = session.setFloat(hostMaximum, for: maximumName)
    _ = session.clearNamedValue(maximumName)

    try request(session, at: lastInstant, layingOut: [:], via: route)
    return doubledMaximum(session)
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
        measuredComponents: scrolls.mapValues { _ in
          NativeSwiftMeasuredSize(width: viewport, height: viewport)
        }, scrollLayout: scrolls)
    case .publishedBeforeTheRequest:
      session.publishScrollLayout(scrolls)
      _ = try session.snapshot(timeSeconds: timeSeconds)
    }
  }
}
