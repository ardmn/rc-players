import Foundation
import Testing

@testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

@Suite struct NativeFrameTimingTests {
  @Test func frameTiming() {
    let staticSchedule = NativeFrameSchedule.idle
    #expect(
      staticSchedule.driverMode(isActive: true, isVisible: true, reduceMotion: false) == .idle)

    let continuous = NativeFrameSchedule(
      needsContinuousFrames: true, requestsNextFrame: false, wakeAfter: nil)
    #expect(
      continuous.driverMode(isActive: true, isVisible: true, reduceMotion: false) == .displayLink)
    #expect(
      continuous.driverMode(isActive: true, isVisible: true, reduceMotion: true) == .idle)
    #expect(
      continuous.driverMode(isActive: false, isVisible: true, reduceMotion: false) == .idle)

    let oneFrame = NativeFrameSchedule(
      needsContinuousFrames: false, requestsNextFrame: true, wakeAfter: 10)
    #expect(
      oneFrame.driverMode(isActive: true, isVisible: true, reduceMotion: true) == .displayLink)

    let delayed = NativeFrameSchedule(
      needsContinuousFrames: false, requestsNextFrame: false, wakeAfter: 0.25)
    #expect(
      delayed.driverMode(isActive: true, isVisible: true, reduceMotion: false)
        == .wake(after: 0.25))

    var wake = NativeWakeCountdown()
    wake.reset(after: 10)
    #expect(wake.start(after: 10, at: 20) == 10)
    wake.pause(at: 29)
    #expect(wake.remaining == 1)
    #expect(wake.start(after: 10, at: 100) == 1)
    wake.pause(at: 100.25)
    #expect(wake.remaining == 0.75)
    wake.complete()
    #expect(wake.remaining == nil)

    var timeline = NativeAnimationTimeline()
    timeline.reset(at: 10, active: true)
    #expect(timeline.sample(at: 10.25) == 0.25)
    timeline.pause(at: 11)
    #expect(timeline.elapsed == 1)
    timeline.resume(at: 100)
    #expect(timeline.sample(at: 101) == 2)
    #expect(timeline.sample(at: 100.5) == 2, "a backward clock must not reverse animation")
    #expect(timeline.advance(to: 10, at: 101) == 10)
    #expect(timeline.sample(at: 102) == 11)
    #expect(timeline.advance(to: 5, at: 102) == 11)
    #expect(timeline.sample(at: 103) == 12, "an older explicit frame must not rewind time")

    timeline.pause(at: 104)
    #expect(timeline.sampleFunctional(at: 104.25) == 13.25)
    #expect(timeline.sampleFunctional(at: 104.75) == 13.75)
    #expect(
      timeline.sampleFunctional(at: 104.5) == 13.75,
      "a backward clock must not reverse paused functional time")
    timeline.pause(at: 200)
    #expect(
      timeline.sampleFunctional(at: 201) == 14.75,
      "resynchronizing paused time must exclude suspension")
  }

  /// A timeline that ran for a second, up to `leftAt`.
  private static let startedAt = 1000.0
  private static let leftAt = 1001.0
  /// Clock readings around `startedAt` and `leftAt`, each named by what has passed since.
  private static let quarterSecondIn = 1000.25
  private static let halfSecondIn = 1000.5
  private static let fiveSecondsAfterLeaving = 1006.0
  private static let nineSecondsAfterLeaving = 1010.0
  private static let quarterAfterLeaving = 1001.25
  private static let threeQuartersAfterLeaving = 1001.75

  /// The document's time of an input when the clock reads `now`; nil for one at the last instant.
  private func inputSeconds(
    of timeline: inout NativeAnimationTimeline, at now: TimeInterval, isShown: Bool
  ) -> TimeInterval? {
    timeline.inputInstant(on: ClockStandingAt(reading: now), happensNow: isShown)?.time
  }

  private static func timelineLeftAfterASecond() -> NativeAnimationTimeline {
    var timeline = NativeAnimationTimeline()
    timeline.reset(at: startedAt, active: true)
    timeline.pause(at: leftAt)
    return timeline
  }

  @Test func theTimeOfAShownDocumentRuns() {
    var timeline = NativeAnimationTimeline()
    timeline.reset(at: Self.startedAt, active: true)

    let clockReadings = [Self.quarterSecondIn, Self.leftAt, Self.fiveSecondsAfterLeaving]
    let times = clockReadings.map {
      inputSeconds(of: &timeline, at: $0, isShown: true)
    }

    let quarterSecond = 0.25
    #expect(times == [quarterSecond, 1, 6])
  }

  @Test func theTimeOfAShownDocumentNeverGoesBack() {
    var timeline = NativeAnimationTimeline()
    timeline.reset(at: Self.startedAt, active: true)

    let clockReadings = [Self.leftAt, Self.halfSecondIn]
    let times = clockReadings.map {
      inputSeconds(of: &timeline, at: $0, isShown: true)
    }

    #expect(times == [1, 1])
  }

  @Test func theTimeOfADocumentThatIsNotShownStands() {
    var timeline = Self.timelineLeftAfterASecond()

    let clockReadings = [
      Self.fiveSecondsAfterLeaving, Self.nineSecondsAfterLeaving,
    ]
    let times = clockReadings.map {
      inputSeconds(of: &timeline, at: $0, isShown: false)
    }

    #expect(times == [nil, nil])
    #expect(timeline.elapsed == 1)
  }

  /// Reading the time during an absence does not start the timeline.
  @Test func nothingOfAnAbsenceIsCountedAfterItsTimeWasRead() {
    var timeline = Self.timelineLeftAfterASecond()
    _ = inputSeconds(of: &timeline, at: 1006, isShown: false)

    timeline.resume(at: 1010)

    #expect(timeline.elapsed == 1)
    #expect(inputSeconds(of: &timeline, at: 1011, isShown: true) == 2)
  }

  /// A paused timeline is one of Reduce Motion: an input moves no motion there.
  @Test func theTimeOfAnInputStandsOnAPausedTimeline() {
    var timeline = Self.timelineLeftAfterASecond()

    let clockReadings = [Self.quarterAfterLeaving, Self.threeQuartersAfterLeaving]
    let times = clockReadings.map {
      inputSeconds(of: &timeline, at: $0, isShown: true)
    }

    #expect(times == [nil, nil])
    #expect(timeline.elapsed == 1)
  }
}
