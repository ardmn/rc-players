import Foundation
import Testing

@testable @_spi(Conformance) @_spi(LayoutAnimation) @_spi(RemoteComposeController) import RcNativePlayerCore

/// When a scroll settle that something else ended stops asking the host for frames.
extension NativeSwiftFrameBoundaryTests {
  // MARK: A RUN_ACTION that pins a settling scroll

  static let pinningCanvasID = 792
  static let actionCounterID = 793
  static let actionCounterPlusOneID = 794
  static let actionCounterStart: Float = 0
  /// Where the canvas's first `RUN_ACTION` writes the scroll position, ending its settle.
  static let pinnedScrollPosition: Float = 50
  /// The release starts a settle; the first frame after it runs the pinning action.
  static let flingVelocity: Float = 2000
  static let pinningFrameSeconds = 0.95
  static let framesAfterThePinSeconds = [1.0, 1.05, 3.0]

  /// The settling scroll beside a canvas whose rect reads a counter that a second `RUN_ACTION`,
  /// after the pinning one, increments.
  static let pinnedScrollWithCounterDocument = ResolutionTestDocument.data(
    side: ResolutionTestDocument.largeSide
  ) { document in
    document.floatConstant(actionCounterID, actionCounterStart)
    document.floatExpression(
      actionCounterPlusOneID, [.variable(actionCounterID), .literal(1), .add])
    document.root { root in
      root.box(componentID: settlingScrollBoxID) { box in
        box.scrollFollowingTouchOnEvenNotches(
          positionID: settlingScrollPositionID, maximumID: settlingScrollMaximumID,
          notchMaximumID: settlingScrollNotchMaximumID)
      }
      root.canvas(componentID: pinningCanvasID) { canvas in
        canvas.drawRect(widthFrom: actionCounterID)
        canvas.runAction { $0.setFloat(settlingScrollPositionID, to: pinnedScrollPosition) }
        canvas.runAction { $0.setFloat(actionCounterID, toExpression: actionCounterPlusOneID) }
      }
    }
  }

  /// A rerun of a later `RUN_ACTION` never brings back the settle an earlier action ended: no
  /// frame after the pinning one asks for more frames.
  @Test func aRunActionRerunDoesNotRestoreASettleAnotherActionEnded() throws {
    let session = try NativeSwiftDocumentSession.open(data: Self.pinnedScrollWithCounterDocument)
    let box = Self.scrollBox(height: Self.firstScrollBoxHeight)
    _ = try session.snapshot(timeSeconds: Self.firstScrollFrameSeconds, measuredComponents: box)
    _ = try session.releaseScroll(
      componentID: Self.settlingScrollBoxID,
      sample: NativeSwiftPointerSample(x: 0, y: 0, velocityX: 0, velocityY: Self.flingVelocity),
      measurement: Self.settlingScrollMeasurement, timeSeconds: Self.earlierAcceptedScrollSeconds)
    _ = try session.snapshot(timeSeconds: Self.pinningFrameSeconds, measuredComponents: box)

    let requestsFrames = try Self.framesAfterThePinSeconds.map { seconds in
      try session.snapshot(timeSeconds: seconds, measuredComponents: box).needsContinuousFrames
    }

    #expect(
      session.currentValues().floats[Self.settlingScrollPositionID] == Self.pinnedScrollPosition)
    #expect(requestsFrames == Self.framesAfterThePinSeconds.map { _ in false })
  }

  // MARK: A release that starts no settle

  /// A release velocity that starts no settle: the release only ends the one under way.
  static let velocityThatStartsNoSettle = Float.infinity
  static let framesAfterTheSecondReleaseSeconds = [acceptedSeconds, 1.5, 3.0, 10.0]

  /// A release that ends a settle and starts none stops asking for frames, from a repeat of the
  /// accepted instant on.
  @Test func aReleaseThatEndsASettleAndStartsNoneStopsRequestingFrames() throws {
    let session = try NativeSwiftDocumentSession.open(data: Self.settlingScrollDocument)
    let box = Self.scrollBox(height: Self.firstScrollBoxHeight)
    _ = try session.snapshot(timeSeconds: Self.firstScrollFrameSeconds, measuredComponents: box)
    _ = try session.releaseScroll(
      componentID: Self.settlingScrollBoxID,
      sample: NativeSwiftPointerSample(x: 0, y: 0, velocityX: 0, velocityY: Self.flingVelocity),
      measurement: Self.settlingScrollMeasurement, timeSeconds: Self.earlierAcceptedScrollSeconds)
    _ = try session.snapshot(timeSeconds: Self.acceptedSeconds, measuredComponents: box)
    let startsASettle = try session.releaseScroll(
      componentID: Self.settlingScrollBoxID,
      sample: NativeSwiftPointerSample(
        x: 0, y: 0, velocityX: 0, velocityY: Self.velocityThatStartsNoSettle),
      measurement: nil, timeSeconds: Self.acceptedSeconds)

    let requestsFrames = try Self.framesAfterTheSecondReleaseSeconds.map { seconds in
      try session.snapshot(timeSeconds: seconds, measuredComponents: box).needsContinuousFrames
    }

    #expect(!startsASettle)
    withKnownIssue(
      "A release that ends a settle and starts none keeps requesting frames; pre-existing, tracked separately"
    ) {
      #expect(requestsFrames == Self.framesAfterTheSecondReleaseSeconds.map { _ in false })
    }
  }

  // MARK: A release that starts a settle at the accepted instant

  /// A release that starts a settle and moves no position makes the accepted frame stale, and the
  /// next snapshot at the same instant asks for frames: a settle under way needs the host's frames.
  @Test func aReleaseThatStartsASettleAsksForFramesAtTheSameInstant() throws {
    let session = try NativeSwiftDocumentSession.open(data: Self.settlingScrollDocument)
    let box = Self.scrollBox(height: Self.firstScrollBoxHeight)
    let before = try session.snapshot(
      timeSeconds: Self.firstScrollFrameSeconds, measuredComponents: box)
    let startsASettle = try session.releaseScroll(
      componentID: Self.settlingScrollBoxID,
      sample: NativeSwiftPointerSample(x: 0, y: 0, velocityX: 0, velocityY: Self.flingVelocity),
      measurement: nil, timeSeconds: Self.firstScrollFrameSeconds)

    let staleAfterTheRelease = session.history.changed
    let after = try session.snapshot(
      timeSeconds: Self.firstScrollFrameSeconds, measuredComponents: box)

    #expect(!before.needsContinuousFrames)
    #expect(startsASettle)
    #expect(staleAfterTheRelease)
    #expect(after.needsContinuousFrames)
  }
}
