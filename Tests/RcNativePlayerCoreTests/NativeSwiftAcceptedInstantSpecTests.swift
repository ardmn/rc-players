import Foundation
import Testing

@testable @_spi(Conformance) @_spi(LayoutAnimation) import RcNativePlayerCore

/// A request at the accepted frame's instant is no new frame but a paint of that frame: its
/// `RUN_ACTION`, effects and particles run once, it draws at the requested sizes, and a host write
/// after the frame shows from the next frame. A frame's instant is its animation time plus the
/// wall-clock fields the document reads.
@Suite struct NativeSwiftAcceptedInstantSpecTests {
  typealias Spec = SizeAnimationPaintSpec
  typealias Boundary = NativeSwiftFrameBoundaryTests
  typealias Visibility = NativeSwiftVisibilityTransitionTests

  /// The accepted frame's animation time, and the next frame's.
  static let acceptedSeconds = 1.0
  static let nextFrameSeconds = 2.0
  /// A frame's wall clock, and the fresh one a UIKit host sends with its next request a display
  /// frame (16 ms) later, in the same wall-clock second.
  static let acceptedWallClock = NativeSwiftWallClock(epochMillis: 11_000)
  static let freshWallClock = NativeSwiftWallClock(epochMillis: 11_016)

  // MARK: A fresh wall clock the document does not read

  static let counterID = 60
  static let counterPlusOneID = 61
  static let soundID = 62
  static let soundBytes = Data([1])
  static let hapticType = 3
  static let particleSystemID = 63
  static let particlePositionID = 64
  static let boxID = 7

  /// A root whose `RUN_ACTION` steps `counter`, a sound and a haptic each frame plays, and a
  /// particle its loop moves one unit a step; nothing reads the wall clock.
  static let counterSoundHapticAndParticleDocument = ResolutionTestDocument.data { document in
    document.floatConstant(counterID, 0)
    document.floatExpression(counterPlusOneID, [.variable(counterID), .literal(1), .add])
    document.sound(soundID, soundBytes)
    document.particles(particleSystemID, variableID: particlePositionID, initially: [.literal(0)])
    document.particleLoop(
      particleSystemID, restart: [.literal(0)],
      update: [.variable(particlePositionID), .literal(1), .add])
    document.root { root in
      root.runAction { $0.setFloat(counterID, toExpression: counterPlusOneID) }
      root.playSound(soundID)
      root.haptic(hapticType)
      root.box(componentID: boxID) { $0.width(.literal(1)) }
    }
  }

  static let oneFramesEffects: [NativeSwiftEvent] = [
    .playSound(id: soundID, data: soundBytes), .haptic(type: hapticType),
  ]

  /// What a session holds after a request: the counter, the particle and the effects delivered.
  struct AfterARequest: Equatable {
    let counter: Float?
    let particlePosition: Float?
    let effects: [NativeSwiftEvent]

    init(_ session: NativeSwiftDocumentSession) {
      let floats = session.currentValues().floats
      counter = floats[counterID]
      particlePosition = floats[particlePositionID]
      effects = session.takeFrameEffects()
    }
  }

  @Test func aFreshWallClockTheDocumentDoesNotReadIsTheSameFrame() throws {
    let session = try NativeSwiftDocumentSession.open(
      data: Self.counterSoundHapticAndParticleDocument)
    _ = try session.snapshot(timeSeconds: Self.acceptedSeconds, wallClock: Self.acceptedWallClock)
    let afterTheFrame = AfterARequest(session)

    _ = try session.snapshot(timeSeconds: Self.acceptedSeconds, wallClock: Self.freshWallClock)
    let afterTheRequest = AfterARequest(session)

    #expect(afterTheFrame.effects == Self.oneFramesEffects)
    #expect(afterTheRequest.counter == afterTheFrame.counter)
    #expect(afterTheRequest.particlePosition == afterTheFrame.particlePosition)
    #expect(afterTheRequest.effects.isEmpty)
  }

  // MARK: A fresh wall clock whose field the document reads

  static let wallSecondsID = 65
  /// The time attribute's instant: an id nothing declares, so the attribute reads the wall clock.
  static let undeclaredInstantID = 0
  /// Two wall clocks 16 ms apart on either side of a second boundary, so their seconds differ.
  static let lastDisplayFrameOfASecond = NativeSwiftWallClock(epochMillis: 11_990)
  static let firstDisplayFrameOfTheNextSecond = NativeSwiftWallClock(epochMillis: 12_006)

  /// A root whose `RUN_ACTION` steps `counter` and that reads the wall clock's seconds.
  static let counterReadingWallSecondsDocument = ResolutionTestDocument.data { document in
    document.floatConstant(counterID, 0)
    document.floatExpression(counterPlusOneID, [.variable(counterID), .literal(1), .add])
    document.timeAttribute(
      wallSecondsID, NativeSwiftTimeAttributeType.second, of: undeclaredInstantID)
    document.root { root in
      root.runAction { $0.setFloat(counterID, toExpression: counterPlusOneID) }
      root.box(componentID: boxID) { $0.width(.variable(wallSecondsID)) }
    }
  }

  @Test func aFreshWallClockWhoseReadFieldDiffersIsANewFrame() throws {
    let session = try NativeSwiftDocumentSession.open(data: Self.counterReadingWallSecondsDocument)
    _ = try session.snapshot(
      timeSeconds: Self.acceptedSeconds, wallClock: Self.lastDisplayFrameOfASecond)
    let counterAfterTheFrame = try #require(session.currentValues().floats[Self.counterID])

    _ = try session.snapshot(
      timeSeconds: Self.acceptedSeconds, wallClock: Self.firstDisplayFrameOfTheNextSecond)

    #expect(session.currentValues().floats[Self.counterID] == counterAfterTheFrame + 1)
  }

  // MARK: A size refinement at the accepted instant

  /// The box's `ComponentValue` width drawn by the canvas, beside a root `RUN_ACTION` stepping
  /// `counter`.
  static let refinedCounterDocument = Spec.document(
    values: { document in
      document.floatConstant(counterID, 0)
      document.floatExpression(counterPlusOneID, [.variable(counterID), .literal(1), .add])
    },
    canvas: { $0.drawRect(widthFrom: Spec.widthID) },
    besideTheCanvas: { root in
      root.runAction { $0.setFloat(counterID, toExpression: counterPlusOneID) }
    })

  @Test func aSizeRefinementDrawsTheNewSizesWithoutRunningRunActionAgain() throws {
    let session = try NativeSwiftDocumentSession.open(data: Self.refinedCounterDocument)
    _ = try session.snapshot(
      timeSeconds: Self.acceptedSeconds, wallClock: Self.acceptedWallClock,
      measuredComponents: Spec.box(width: Spec.laidOutWidth))
    let counterAfterTheFrame = session.currentValues().floats[Self.counterID]

    let refined = try session.snapshot(
      timeSeconds: Self.acceptedSeconds, wallClock: Self.freshWallClock,
      measuredComponents: Spec.box(width: Spec.shownWidth))

    let canvas = try #require(Spec.node(Spec.canvasID, in: refined.root))
    #expect(Spec.rectRightEdges(canvas.commands) == [Spec.shownWidth])
    #expect(session.currentValues().floats[Self.counterID] == counterAfterTheFrame)
  }

  // MARK: Visibility animations turned off and on after a frame mid custom exit

  /// The exit's state at a request after visibility animations were turned off and on again,
  /// following a frame accepted mid custom exit.
  struct ExitAfterTheToggle: Equatable {
    let playsATransition: Bool
    let needsContinuousFrames: Bool
  }

  /// A new frame after the accepted one: the time a display frame later.
  static let displayFrameSeconds = 0.02

  static func exitAfterTheToggle(requestedAt seconds: TimeInterval) throws -> ExitAfterTheToggle {
    let session = try NativeSwiftDocumentSession.open(data: Boundary.customExitDocument)
    _ = try session.snapshot(timeSeconds: Boundary.beforeTheExitSeconds)
    #expect(session.setInteger(NativeSwiftVisibility.gone, for: Boundary.shownName))
    _ = try session.snapshot(timeSeconds: Boundary.exitStartSeconds)
    let midExit = try session.snapshot(timeSeconds: Boundary.midExitSeconds)
    try #require(try Visibility.box(midExit).visibilityTransition != nil)
    session.setVisibilityAnimationsEnabled(false)
    session.setVisibilityAnimationsEnabled(true)

    let requested = try session.snapshot(timeSeconds: seconds)

    return ExitAfterTheToggle(
      playsATransition: try Visibility.box(requested).visibilityTransition != nil,
      needsContinuousFrames: requested.needsContinuousFrames)
  }

  @Test func aRequestAtTheAcceptedInstantAfterAToggleOfVisibilityAnimationsPlaysNoTransition()
    throws
  {
    let atTheAcceptedInstant = try Self.exitAfterTheToggle(requestedAt: Boundary.midExitSeconds)

    let atTheNextFrame = try Self.exitAfterTheToggle(
      requestedAt: Boundary.midExitSeconds + Self.displayFrameSeconds)

    let noTransition = ExitAfterTheToggle(playsATransition: false, needsContinuousFrames: false)
    #expect(atTheAcceptedInstant == noTransition)
    #expect(atTheNextFrame == noTransition)
  }

  // MARK: A host write after the accepted frame

  static let hostValueID = 66
  static let initialHostValue: Float = 1
  static let hostWrite: Float = 5

  /// A root drawing a rect as wide as a host-written value.
  static let hostValueDocument = ResolutionTestDocument.data { document in
    document.floatConstant(hostValueID, initialHostValue)
    document.root { $0.drawRect(widthFrom: hostValueID) }
  }

  @Test func aHostWriteAfterTheAcceptedFrameShowsFromTheNextFrame() throws {
    let session = try NativeSwiftDocumentSession.open(data: Self.hostValueDocument)
    _ = try session.snapshot(timeSeconds: Self.acceptedSeconds)
    #expect(session.setFloat(Self.hostWrite, forID: Self.hostValueID))

    let atTheAcceptedInstant = try session.snapshot(timeSeconds: Self.acceptedSeconds)
    let atTheNextFrame = try session.snapshot(timeSeconds: Self.nextFrameSeconds)

    #expect(atTheAcceptedInstant.drawnWidths == [Self.initialHostValue])
    #expect(atTheNextFrame.drawnWidths == [Self.hostWrite])
  }
}

extension Writer {
  /// The `HapticFeedback` operation of `hapticType`.
  func haptic(_ hapticType: Int) {
    u8(NativeSwiftWireOpcode.hapticFeedback).int(hapticType)
  }
}
