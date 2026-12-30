import Foundation
import Testing

@testable @_spi(Conformance) @_spi(RemoteComposeController) import RcNativePlayerCore

/// An input has a time of its own: an animation it starts begins then, and the work of a frame
/// waits for the next frame.
/// Expected values: `InputTimeDocument.value(after:from:to:)`.
@Suite struct InputTimeSpaceTests {
  typealias Animation = InputTimeDocument.Animation
  typealias FrameWork = InputTimeDocument.FrameWork

  /// How the target of the animation changes.
  enum Input: CaseIterable, Sendable {
    case tap, tapThatAlsoCopies, hostWrite
    /// Takes back a host write made before the first frame.
    case hostClear

    var tapAction: InputTimeDocument.TapAction {
      self == .tapThatAlsoCopies ? .writesThenCopies : .writes
    }
    var origin: Float {
      self == .hostClear ? InputTimeDocument.target : InputTimeDocument.start
    }
    var target: Float {
      self == .hostClear ? InputTimeDocument.start : InputTimeDocument.target
    }
  }

  struct Cell: CustomTestStringConvertible, Sendable {
    let input: Input
    let animation: Animation
    let pauseSeconds: Double
    let frameWork: FrameWork

    var testDescription: String {
      "\(input), \(animation), after \(pauseSeconds) s, beside \(frameWork)"
    }
  }

  /// The inputs that come between two frames.
  struct Crowd: CustomTestStringConvertible, Sendable {
    let input: Input
    let count: Int
    /// All at the time of the frame that follows, not spread over the time before it.
    let isAtTheFrame: Bool

    var testDescription: String {
      "\(count) x \(input) \(isAtTheFrame ? "at the time of" : "before") each frame"
    }

    func seconds(ofInput index: Int, beforeFrame frame: Int) -> Double {
      let share = isAtTheFrame ? 1 : Double(index + 1) / Double(count + 1)
      return (Double(frame - 1) + share) * frameSeconds
    }
  }

  private static let framesPerSecond = 60.0
  private static let frameSeconds = 1 / framesPerSecond
  /// None, a part of either animation, and longer than either.
  private static let pauses: [Double] = [0, 0.3, 5]
  /// 1.5 s: the tween takes 1 s, the spring stops after about 1.2 s.
  private static let framesPastTheEnd = 90
  private static let framesToTheMiddle = 10
  /// How far the player's spring may be from the exact motion, over the whole way.
  private static let tolerance =
    NativeSwiftAnimationResolutionTests.exactSolutionTolerance * Double(InputTimeDocument.target)

  static let cells: [Cell] = Input.allCases.flatMap { input in
    Animation.allCases.flatMap { animation in
      pauses.flatMap { pauseSeconds in
        FrameWork.allCases.map {
          Cell(input: input, animation: animation, pauseSeconds: pauseSeconds, frameWork: $0)
        }
      }
    }
  }

  static let crowds: [Crowd] = [Input.tap, .hostWrite].flatMap { input in
    [0, 1, 4].flatMap { count in
      [false, true].map { Crowd(input: input, count: count, isAtTheFrame: $0) }
    }
  }

  /// Applies `input` and resolves the document for it, as the engine does.
  private static func send(
    _ input: Input, to session: NativeSwiftDocumentSession, at seconds: Double
  ) throws {
    switch input {
    case .tap, .tapThatAlsoCopies:
      _ = try session.gesture(
        .tap, componentID: InputTimeDocument.tapBoxID,
        sample: NativeSwiftPointerSample(x: 0, y: 0, velocityX: 0, velocityY: 0),
        timeSeconds: seconds)
    case .hostWrite:
      try #require(session.setFloat(InputTimeDocument.target, for: InputTimeDocument.targetName))
    case .hostClear: try #require(session.clearNamedValue(InputTimeDocument.targetName))
    }
    _ = try session.snapshot(timeSeconds: seconds, wallClock: nil, isFrame: false)
  }

  private static func animatedNumber(
    in session: NativeSwiftDocumentSession, at seconds: Double
  ) throws -> Double {
    Double(try #require(try session.snapshot(timeSeconds: seconds).shown(.animated)))
  }

  // MARK: The animation starts at the input

  @Test(arguments: cells)
  func anAnimationStartsAtItsInput(cell: Cell) throws {
    let document = InputTimeDocument(
      animation: cell.animation, tapAction: cell.input.tapAction, frameWork: cell.frameWork)
    let session = try document.session()
    if cell.input == .hostClear { try Self.send(.hostWrite, to: session, at: 0) }
    _ = try session.snapshot(timeSeconds: 0)

    try Self.send(cell.input, to: session, at: cell.pauseSeconds)

    for frame in 0...Self.framesPastTheEnd {
      let elapsed = Double(frame) * Self.frameSeconds
      let shown = try Self.animatedNumber(in: session, at: cell.pauseSeconds + elapsed)
      let expected = document.value(
        after: elapsed, from: cell.input.origin, to: cell.input.target)
      try #require(
        abs(shown - expected) <= Self.tolerance,
        "\(elapsed) s after the input: \(shown), not \(expected)")
    }
  }

  /// The first target is where the number starts: `FloatExpression.java:139`, `:146`.
  @Test(arguments: Animation.allCases)
  func aWriteBeforeTheFirstFrameStartsNoAnimation(animation: Animation) throws {
    let session = try InputTimeDocument(animation: animation).session()

    try Self.send(.hostWrite, to: session, at: 0)
    let shown = try (0...Self.framesToTheMiddle).map {
      try session.snapshot(timeSeconds: Double($0) * Self.frameSeconds).shown(.animated)
    }

    #expect(shown == shown.map { _ in InputTimeDocument.target })
  }

  /// The new target of a tween starts at the target before it (`FloatExpression.java:141`).
  @Test(arguments: pauses)
  func aSecondInputStartsTheTweenAtItsOwnTime(secondsWithoutAFrame: Double) throws {
    let document = InputTimeDocument(animation: .tween)
    let session = try document.session()
    _ = try session.snapshot(timeSeconds: 0)
    try Self.send(.tap, to: session, at: 0)
    _ = try session.snapshot(timeSeconds: Self.frameSeconds)
    let secondInputSeconds = Self.frameSeconds + secondsWithoutAFrame

    try #require(session.setFloat(InputTimeDocument.start, for: InputTimeDocument.targetName))
    _ = try session.snapshot(timeSeconds: secondInputSeconds, wallClock: nil, isFrame: false)

    for frame in 0...Self.framesPastTheEnd {
      let elapsed = Double(frame) * Self.frameSeconds
      let shown = try Self.animatedNumber(in: session, at: secondInputSeconds + elapsed)
      let expected = document.value(
        after: elapsed, from: InputTimeDocument.target, to: InputTimeDocument.start)
      try #require(
        abs(shown - expected) <= Self.tolerance,
        "\(elapsed) s after the second input: \(shown), not \(expected)")
    }
  }

  // MARK: An action copies the target of an animated number

  /// `FloatExpression.java:267` evaluates the expression; only `:202` eases it.
  @Test(arguments: Animation.allCases, [0, frameSeconds / 2, 0.3])
  func aTapCopiesTheTargetOfAnAnimation(
    animation: Animation, secondsSinceTheFrame: Double
  ) throws {
    let document = InputTimeDocument(animation: animation, tapAction: .copies)
    let session = try document.session()
    _ = try session.snapshot(timeSeconds: 0)
    try Self.send(.hostWrite, to: session, at: 0)
    for frame in 0...Self.framesToTheMiddle {
      _ = try session.snapshot(timeSeconds: Double(frame) * Self.frameSeconds)
    }
    let tapSeconds = Double(Self.framesToTheMiddle) * Self.frameSeconds + secondsSinceTheFrame

    try Self.send(.tap, to: session, at: tapSeconds)

    let copied = try #require(try session.snapshot(timeSeconds: tapSeconds).shown(.copied))
    withKnownIssue("an action copies the eased number") {
      #expect(copied == InputTimeDocument.target)
    }
  }

  @Test(arguments: Animation.allCases, pauses)
  func aTapThatStartsAnAnimationCopiesItsTarget(
    animation: Animation, pauseSeconds: Double
  ) throws {
    let session = try InputTimeDocument(animation: animation, tapAction: .writesThenCopies)
      .session()
    _ = try session.snapshot(timeSeconds: 0)

    try Self.send(.tapThatAlsoCopies, to: session, at: pauseSeconds)

    let copied = try session.snapshot(timeSeconds: pauseSeconds).shown(.copied)
    withKnownIssue("an action copies the eased number") {
      #expect(copied == InputTimeDocument.target)
    }
  }

  // MARK: An input is not a frame

  /// AndroidX does this work when it paints: `RunActionOperation.java:80`,
  /// `ParticlesLoop.java:371`.
  @Test(arguments: crowds, [FrameWork.runAction, .particle])
  func aFrameTakesOneStepWhateverComesBeforeIt(crowd: Crowd, frameWork: FrameWork) throws {
    let session = try InputTimeDocument(animation: .tween, frameWork: frameWork).session()
    var steps = [try session.snapshot(timeSeconds: 0).shown(.steps)]

    for frame in 1...Self.framesToTheMiddle {
      for index in 0..<crowd.count {
        try Self.send(
          crowd.input, to: session, at: crowd.seconds(ofInput: index, beforeFrame: frame))
      }
      steps.append(
        try session.snapshot(timeSeconds: Double(frame) * Self.frameSeconds).shown(.steps))
    }

    #expect(steps == (1...Self.framesToTheMiddle + 1).map(Float.init))
  }

  /// A frame whose sizes follow a component is laid out again after an input.
  @Test(arguments: [FrameWork.runAction, .particle])
  func aSecondLayoutAfterAnInputTakesNoStep(frameWork: FrameWork) throws {
    let session = try InputTimeDocument(animation: .tween, frameWork: frameWork).session()
    let opened = try session.snapshot(timeSeconds: 0).shown(.steps)
    let inputSeconds = Self.frameSeconds / 2
    try Self.send(.hostWrite, to: session, at: inputSeconds)

    let laidOut = try session.snapshot(
      timeSeconds: inputSeconds, wallClock: nil, measuredComponents: [:], isFrame: false)

    #expect(opened == 1)
    #expect(laidOut.shown(.steps) == opened)
  }

  /// The impulse has started by the time of the input, and no frame has shown it.
  @Test(arguments: [FrameWork.haptic, .impulse])
  func aSecondLayoutAfterAnInputPlaysNoHaptic(frameWork: FrameWork) throws {
    let session = try InputTimeDocument(animation: .tween, frameWork: frameWork).session()
    _ = try session.snapshot(timeSeconds: 0)
    _ = session.takeFrameEffects()
    let inputSeconds = Double(InputTimeDocument.impulseStartSeconds) + Self.frameSeconds
    try Self.send(.hostWrite, to: session, at: inputSeconds)

    _ = try session.snapshot(
      timeSeconds: inputSeconds, wallClock: nil, measuredComponents: [:], isFrame: false)

    #expect(session.takeFrameEffects().isEmpty)
  }

  /// The haptics of every frame after `crowd`, the opening frame first.
  private static func hapticsOfEachFrame(
    of frameWork: FrameWork, after crowd: Crowd
  ) throws -> [Int] {
    let session = try InputTimeDocument(animation: .tween, frameWork: frameWork).session()
    _ = try session.snapshot(timeSeconds: 0)
    var haptics = [session.takeFrameEffects().count]
    for frame in 1...framesToTheMiddle {
      for index in 0..<crowd.count {
        try send(crowd.input, to: session, at: crowd.seconds(ofInput: index, beforeFrame: frame))
        #expect(session.takeFrameEffects().isEmpty, "an input played a haptic of a frame")
      }
      _ = try session.snapshot(timeSeconds: Double(frame) * frameSeconds)
      haptics.append(session.takeFrameEffects().count)
    }
    return haptics
  }

  @Test(arguments: crowds)
  func aFramePlaysItsHapticOnceWhateverComesBeforeIt(crowd: Crowd) throws {
    let haptics = try Self.hapticsOfEachFrame(of: .haptic, after: crowd)

    #expect(haptics == Array(repeating: 1, count: Self.framesToTheMiddle + 1))
  }

  /// `ImpulseOperation.java:154`: the first frame after the start plays it, also when an input came
  /// between the start and that frame.
  @Test(arguments: crowds)
  func anImpulseOpensInItsFirstFrameWhateverComesBeforeIt(crowd: Crowd) throws {
    let firstFrame = Int(
      (Double(InputTimeDocument.impulseStartSeconds) / Self.frameSeconds).rounded(.up))

    let haptics = try Self.hapticsOfEachFrame(of: .impulse, after: crowd)

    #expect(haptics == (0...Self.framesToTheMiddle).map { $0 == firstFrame ? 1 : 0 })
  }
}
