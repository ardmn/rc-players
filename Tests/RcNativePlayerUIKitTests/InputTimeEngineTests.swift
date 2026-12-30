import Foundation
import RcNativePlayerTestDocuments
import Testing

@testable import RcNativePlayerCore
@testable import RcNativePlayerUIKit

/// The engine resolves an input at the time it is given and does no work of a frame for it.
/// Expected values: `InputAnimationDocument.value(of:after:from:to:)`.
@Suite struct InputTimeEngineTests {
  typealias Animation = InputAnimationDocument.Animation

  enum HostInput: CaseIterable, Sendable {
    case write
    /// Takes back a write made when the document opened.
    case clear

    var origin: Float {
      self == .write ? InputAnimationDocument.start : InputAnimationDocument.target
    }
    var target: Float {
      self == .write ? InputAnimationDocument.target : InputAnimationDocument.start
    }
  }

  struct Cell: CustomTestStringConvertible, Sendable {
    let input: HostInput
    let animation: Animation
    let pauseSeconds: TimeInterval

    var testDescription: String { "\(input), \(animation), after \(pauseSeconds) s" }
  }

  private static let framesPerSecond: TimeInterval = 60
  private static let frameSeconds = 1 / framesPerSecond
  /// None, a part of either animation, and longer than either.
  private static let pauses: [TimeInterval] = [0, 0.3, 5]
  /// 1.5 s: the tween takes 1 s, the spring stops after about 1.2 s.
  private static let framesPastTheEnd = 90
  private static let framesOfACount = 10
  /// How far the player's spring may be from the exact motion: 0.002 of the way.
  private static let tolerance = 0.2

  static let cells: [Cell] = HostInput.allCases.flatMap { input in
    Animation.allCases.flatMap { animation in
      pauses.map { Cell(input: input, animation: animation, pauseSeconds: $0) }
    }
  }

  private func engine(
    _ animation: Animation, playsHaptics: Bool = false, bindsSize: Bool = false,
    wallClock: NativeSwiftWallClock? = nil
  ) async throws -> NativePlayerEngine {
    let encodedDocument = InputTimeReadoutDocument(
      animation, playsHaptics: playsHaptics, bindsSize: bindsSize
    ).encoded
    return try await NativePlayerEngine.open(
      data: encodedDocument, maximumDocumentBytes: encodedDocument.count, wallClock: wallClock
    ).0
  }

  /// The numbers of the document right after `input` at `seconds`.
  private func snapshot(
    of engine: NativePlayerEngine, after input: NativePlayerEngine.Input, at seconds: TimeInterval
  ) async throws -> NativeSwiftDocumentSnapshot {
    try #require(try await engine.apply(input, at: seconds).frame).snapshot
  }

  private func writeTarget(_ target: Float) -> NativePlayerEngine.Input {
    .setNamed(InputTimeReadoutDocument.targetName, value: .float(target))
  }

  /// A write that changes no animation. Each needs a number of its own to change the document.
  private func probe(_ number: Int) -> NativePlayerEngine.Input {
    .setNamed(InputTimeReadoutDocument.probeName, value: .float(Float(number)))
  }

  // MARK: The time of an input

  @Test(arguments: cells)
  func anAnimationStartsAtItsInput(cell: Cell) async throws {
    let engine = try await engine(cell.animation)
    let clear = NativePlayerEngine.Input.clearNamed(InputTimeReadoutDocument.targetName)
    if cell.input == .clear {
      _ = try await engine.apply(writeTarget(cell.input.origin), at: 0)
      for frame in 1...Self.framesPastTheEnd {
        _ = try await engine.frame(at: Double(frame) * Self.frameSeconds, wallClock: nil)
      }
    }
    let lastFrameSeconds =
      cell.input == .clear ? Double(Self.framesPastTheEnd) * Self.frameSeconds : 0
    let inputSeconds = lastFrameSeconds + cell.pauseSeconds

    var shown = try await snapshot(
      of: engine, after: cell.input == .clear ? clear : writeTarget(cell.input.target),
      at: inputSeconds)

    for frame in 0...Self.framesPastTheEnd {
      let elapsed = Double(frame) * Self.frameSeconds
      if frame > 0 {
        shown = try await snapshot(of: engine, after: probe(frame), at: inputSeconds + elapsed)
      }
      let animated = try #require(shown.shown(.animated))
      let expected = InputAnimationDocument.value(
        of: cell.animation, after: elapsed, from: cell.input.origin, to: cell.input.target)
      try #require(
        abs(animated - expected) <= Self.tolerance,
        "\(elapsed) s after the input: \(animated), not \(expected)")
    }
  }

  @Test(arguments: pauses)
  func anInputMovesTheClockOfTheDocument(pauseSeconds: TimeInterval) async throws {
    let engine = try await engine(.tween)

    let shown = try await snapshot(of: engine, after: probe(1), at: pauseSeconds)

    #expect(shown.shown(.clock) == Double(Float(pauseSeconds)))
  }

  /// AndroidX resolves the target once, in the next frame, and finds it where it was.
  private func shownAfterThereAndBack(_ animation: Animation) async throws -> [Double?] {
    let engine = try await engine(animation)
    let inputSeconds: TimeInterval = 5
    _ = try await engine.apply(writeTarget(InputAnimationDocument.target), at: inputSeconds)
    let back = try await snapshot(
      of: engine, after: writeTarget(InputAnimationDocument.start), at: inputSeconds)
    let nextFrame = try await snapshot(
      of: engine, after: probe(1), at: inputSeconds + Self.frameSeconds)
    return [back.shown(.animated), nextFrame.shown(.animated)]
  }

  @Test func aSpringSentThereAndBackInOneFrameStays() async throws {
    let start = Double(InputAnimationDocument.start)

    #expect(try await shownAfterThereAndBack(.spring) == [start, start])
  }

  @Test func aTweenSentThereAndBackInOneFrameStays() async throws {
    let start = Double(InputAnimationDocument.start)
    let shown = try await shownAfterThereAndBack(.tween)

    withKnownIssue("a tween retargeted before its next frame starts from its previous target") {
      #expect(shown == [start, start])
    }
  }

  // MARK: The wall clock of an input

  /// The wall clock `seconds` after the document's load.
  private func wallClock(after seconds: TimeInterval) -> NativeSwiftWallClock {
    NativeSwiftWallClock(
      epochMillis: InputTimeReadoutDocument.loadMillis
        + Int64((seconds * InputTimeReadoutDocument.millisPerSecond).rounded()))
  }

  /// The instant is fixed, so it stays as far from the load (`TimeAttribute.java:314`).
  @Test(arguments: [0.016, 5])
  func anInputReadsBothClocksOfOneInstant(pauseSeconds: TimeInterval) async throws {
    let engine = try await engine(.tween, wallClock: wallClock(after: 0))

    let update = try await engine.apply(
      probe(1), at: pauseSeconds, wallClock: wallClock(after: pauseSeconds))

    let shown = try #require(update.frame).snapshot.shown(.secondsFromLoad)
    #expect(shown == InputTimeReadoutDocument.secondsToInstant)
  }

  @Test func aScrollLayoutKeepsTheWallClockOfTheLastFrame() async throws {
    let engine = try await engine(.tween, wallClock: wallClock(after: 0))
    let layout = NativeScrollLayoutHandOff(measurements: [:], isShown: false)

    let update = try await engine.apply(
      .scrollLayout(layout), at: 0, wallClock: wallClock(after: 5))

    let shown = try #require(update.frame).snapshot.shown(.secondsFromLoad)
    #expect(shown == InputTimeReadoutDocument.secondsToInstant)
  }

  // MARK: Reduce Motion

  /// A player that opened under Reduce Motion, as its timeline is.
  private func pausedTimeline(at now: TimeInterval) -> NativeAnimationTimeline {
    var timeline = NativeAnimationTimeline()
    timeline.reset(at: now, active: false)
    return timeline
  }

  @Test func writesUnderReduceMotionMoveNoClock() async throws {
    let openedAt: TimeInterval = 1000
    let engine = try await engine(.tween)
    var timeline = pausedTimeline(at: openedAt)
    var clocks: Set<Double> = []
    var marqueeClocks: Set<TimeInterval> = []

    for write in 1...60 {
      let now = openedAt + 3 + Double(write) * Self.frameSeconds
      let seconds = timeline.inputTime(at: now, isShown: true)
      let shown = try await snapshot(of: engine, after: probe(write), at: seconds)
      clocks.insert(try #require(shown.shown(.clock)))
      marqueeClocks.insert(shown.marqueeElapsedSeconds)
    }

    #expect(clocks.count == 1)
    #expect(marqueeClocks.count == 1)
  }

  @Test func aHostsFramesAfterALateWriteUnderReduceMotionPlayTheTween() async throws {
    let openedAt: TimeInterval = 1000
    let (writtenAfter, firstFrameSeconds): (TimeInterval, TimeInterval) = (5, 1)
    let engine = try await engine(.tween)
    var timeline = pausedTimeline(at: openedAt)
    let opening = timeline.advance(to: firstFrameSeconds, at: openedAt)
    _ = try await engine.frame(at: opening, wallClock: nil)
    let written = timeline.inputTime(at: openedAt + writtenAfter, isShown: true)
    _ = try await engine.apply(writeTarget(InputAnimationDocument.target), at: written)

    let steps = 10
    for step in 1...steps {
      let elapsed = Double(step) / Double(steps)
      let seconds = timeline.advance(
        to: firstFrameSeconds + elapsed, at: openedAt + writtenAfter + elapsed)
      let frame = try await engine.frame(at: seconds, wallClock: nil)

      let animated = try #require(frame.snapshot.shown(.animated))
      let expected = InputAnimationDocument.value(of: .tween, after: elapsed)
      #expect(abs(animated - expected) <= Self.tolerance, "\(animated), not \(expected)")
    }
  }

  // MARK: An input is not a frame

  /// AndroidX runs `RUN_ACTION` when it paints (`RunActionOperation.java:80`): the opening frame
  /// and one for each frame after it.
  @Test(arguments: [0, 1, 4])
  func aFrameRunsItsActionOnceWhateverIsWrittenInIt(writesPerFrame: Int) async throws {
    let engine = try await engine(.tween)
    var writes = 0
    for frame in 1...Self.framesOfACount {
      let seconds = Double(frame) * Self.frameSeconds
      _ = try await engine.frame(at: seconds, wallClock: nil)
      for index in 0..<writesPerFrame {
        writes += 1
        let share = Double(index) / Double(writesPerFrame)
        _ = try await engine.apply(probe(writes), at: seconds + share * Self.frameSeconds)
      }
    }

    let end = Double(Self.framesOfACount + 1) * Self.frameSeconds
    let shown = try await snapshot(of: engine, after: probe(writes + 1), at: end)

    #expect(shown.shown(.steps) == Double(Self.framesOfACount + 1))
  }

  @Test(arguments: pauses)
  func anInputPlaysNoHapticOfAFrame(pauseSeconds: TimeInterval) async throws {
    let engine = try await engine(.tween, playsHaptics: true)

    let update = try await engine.apply(probe(1), at: pauseSeconds)

    #expect(update.accepted)
    #expect(update.events.isEmpty)
  }

  /// A frame whose sizes follow a component is laid out again on a copy of the session.
  @Test func theSecondLayoutOfAnInputRunsNoWorkOfAFrame() async throws {
    let engine = try await engine(.tween, bindsSize: true)
    _ = try await engine.frame(at: Self.frameSeconds, wallClock: nil)
    let inputSeconds = 2 * Self.frameSeconds
    let update = try await engine.apply(probe(1), at: inputSeconds)
    let sessionCopy = try #require(update.frame?.sessionCopy)
    let side = InputTimeReadoutDocument.sizedBoxSide

    let laidOut = try sessionCopy.refinedSnapshot(
      timeSeconds: inputSeconds, wallClock: nil,
      measuredComponents: [
        InputTimeReadoutDocument.sizedBoxID: NativeSwiftMeasuredSize(width: side, height: side)
      ])

    let framesShown: Double = 2
    #expect(laidOut.shown(.steps) == framesShown)
  }

  // MARK: A scroll layout is not an event in time

  @Test func aScrollLayoutIsResolvedAtTheLastTimeAndOnlyOnce() async throws {
    let lastFrameSeconds: TimeInterval = 2
    let (engine, opened) = try await NativePlayerEngine.open(
      data: ScrollMetricsDocument.paged.encodedBytes,
      maximumDocumentBytes: ScrollMetricsDocument.maximumDocumentBytes)
    let pager = try #require(firstScroll(in: opened.snapshot.root)).componentID
    let page = try ScrollMetricsDocument.pagePixels
    let layout = NativeScrollLayoutHandOff(
      measurements: [
        pager: NativeSwiftScrollMeasurement(
          hostDimension: page, contentDimension: 2 * page, maxScrollPosition: page)
      ], isShown: true)
    _ = try await engine.frame(at: lastFrameSeconds, wallClock: nil)

    let first = try await engine.apply(.scrollLayout(layout), at: lastFrameSeconds)
    let again = try await engine.apply(.scrollLayout(layout), at: lastFrameSeconds)

    #expect(first.timeSeconds == lastFrameSeconds)
    #expect(first.frame != nil)
    #expect(again.frame == nil)
  }
}
