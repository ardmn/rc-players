import Foundation
import Testing

@testable @_spi(Conformance) @_spi(LayoutAnimation) import RcNativePlayerCore

/// A request at the accepted frame's instant (animation time plus the wall-clock fields the
/// document reads) is a paint of that frame, not a new frame.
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

  /// A display frame earlier in the same wall-clock second as `lastDisplayFrameOfASecond`.
  static let earlierDisplayFrameOfTheSameSecond = NativeSwiftWallClock(epochMillis: 11_974)

  @Test func aFreshWallClockInTheSameReadTimeAttributeFieldIsTheSameFrame() throws {
    let session = try NativeSwiftDocumentSession.open(data: Self.counterReadingWallSecondsDocument)
    _ = try session.snapshot(
      timeSeconds: Self.acceptedSeconds, wallClock: Self.earlierDisplayFrameOfTheSameSecond)
    let counterAfterTheFrame = session.currentValues().floats[Self.counterID]

    _ = try session.snapshot(
      timeSeconds: Self.acceptedSeconds, wallClock: Self.lastDisplayFrameOfASecond)

    #expect(session.currentValues().floats[Self.counterID] == counterAfterTheFrame)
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

  /// The box's `ComponentValue` width and a host-written value, each drawn by the canvas as a rect.
  static let hostValueBesideTheWidthDocument = Spec.document(
    values: { $0.floatConstant(hostValueID, initialHostValue) },
    canvas: { canvas in
      canvas.drawRect(widthFrom: Spec.widthID)
      canvas.drawRect(widthFrom: hostValueID)
    })

  @Test func aHostWriteShowsInTheNextRequestAtTheAcceptedInstantNotInAPaintOfTheFrame() throws {
    // The host's first layout is the accepted frame, at instant 0.
    let frames = try Spec.HostFrames(
      session: NativeSwiftDocumentSession.open(data: Self.hostValueBesideTheWidthDocument))
    #expect(frames.session.setFloat(Self.hostWrite, forID: Self.hostValueID))

    let paintOfTheAcceptedFrame = try frames.paint(boxWidth: Spec.shownWidth)
    let nextRequestAtTheAcceptedInstant = try frames.layOut()

    #expect(
      Spec.rectRightEdges(paintOfTheAcceptedFrame) == [Spec.shownWidth, Self.initialHostValue])
    #expect(
      Spec.rectRightEdges(nextRequestAtTheAcceptedInstant) == [Spec.laidOutWidth, Self.hostWrite])
  }

  // MARK: Input on a static document at the instant already shown

  static let staticValueName = "USER:shown"
  static let tappedValue: Float = 7

  /// A static root drawing a rect as wide as a named value, which a tap on its box writes.
  static let staticNamedValueDocument = ResolutionTestDocument.data { document in
    document.floatConstant(hostValueID, initialHostValue)
    document.namedVariable(
      id: hostValueID, type: NativeSwiftNamedVariableType.float, name: staticValueName)
    document.root { root in
      root.drawRect(widthFrom: hostValueID)
      root.clickableBox { $0.setFloat(hostValueID, to: tappedValue) }
    }
  }

  /// The instant an AppKit host resolves every snapshot of a document at, before and after input.
  static let appKitSeconds = 0.0

  /// A static document's snapshot at `appKitSeconds` after `input`, which follows a first one.
  static func staticSnapshot(
    after input: (NativeSwiftDocumentSession) throws -> Void
  ) throws -> NativeSwiftDocumentSnapshot {
    let session = try NativeSwiftDocumentSession.open(data: Self.staticNamedValueDocument)
    let first = try session.snapshot(timeSeconds: Self.appKitSeconds)
    #expect(!first.needsContinuousFrames)
    try input(session)
    return try session.snapshot(timeSeconds: Self.appKitSeconds)
  }

  @Test func aStaticDocumentShowsANamedValueWriteAtTheSameInstant() throws {
    let shown = try Self.staticSnapshot { session in
      #expect(session.setFloat(Self.hostWrite, for: Self.staticValueName))
    }

    #expect(shown.drawnWidths == [Self.hostWrite])
  }

  @Test func aStaticDocumentShowsATapAtTheSameInstant() throws {
    let shown = try Self.staticSnapshot { session in
      _ = try session.click(
        componentID: ResolutionTestDocument.clickBoxID, timeSeconds: Self.appKitSeconds)
    }

    #expect(shown.drawnWidths == [Self.tappedValue])
  }

  // MARK: An unchanged refinement at the accepted instant

  @Test func anUnchangedRefinementAtTheAcceptedInstantRunsNoRunActionAndPlaysNoEffect() throws {
    let session = try NativeSwiftDocumentSession.open(data: Self.refinedCounterDocument)
    _ = try session.snapshot(
      timeSeconds: Self.acceptedSeconds, wallClock: Self.acceptedWallClock,
      measuredComponents: Spec.box(width: Spec.laidOutWidth))
    let counterAfterTheFrame = session.currentValues().floats[Self.counterID]
    _ = session.takeFrameEffects()

    _ = try session.snapshot(
      timeSeconds: Self.acceptedSeconds, wallClock: Self.acceptedWallClock,
      measuredComponents: Spec.box(width: Spec.shownWidth))

    #expect(session.currentValues().floats[Self.counterID] == counterAfterTheFrame)
    #expect(session.takeFrameEffects().isEmpty)
  }

  // MARK: A scroll-extent refinement at the accepted instant

  static let scrolledBox = (componentID: 9, positionID: 195, maxID: 196, notchMaxID: 197)
  static let doubledScrollMaxID = 198
  static let scrollMaxMultiplier: Float = 2
  /// A box laid out with content four times its viewport, uncapped: AndroidX's maximum is the
  /// overflow, content minus host.
  static let scrollViewport: Float = 100
  static let scrollContent = 4 * scrollViewport
  static let measuredScrolledBox = [
    scrolledBox.componentID: NativeSwiftMeasuredSize(
      width: scrollViewport, height: scrollViewport,
      scroll: NativeSwiftScrollMeasurement(
        hostDimension: scrollViewport, contentDimension: scrollContent, maxScrollPosition: nil))
  ]

  /// A root whose `RUN_ACTION` steps `counter` and plays a sound each frame, and a box scrolled
  /// over a maximum an expression doubles, so the host measures its extents.
  static let counterSoundAndScrollDocument = ResolutionTestDocument.data { document in
    document.floatConstant(counterID, 0)
    document.floatExpression(counterPlusOneID, [.variable(counterID), .literal(1), .add])
    for variableID in [scrolledBox.positionID, scrolledBox.maxID, scrolledBox.notchMaxID] {
      document.floatConstant(variableID, 0)
    }
    document.floatExpression(
      doubledScrollMaxID, [.variable(scrolledBox.maxID), .literal(scrollMaxMultiplier), .multiply])
    document.sound(soundID, soundBytes)
    document.root { root in
      root.runAction { $0.setFloat(counterID, toExpression: counterPlusOneID) }
      root.playSound(soundID)
      root.box(componentID: scrolledBox.componentID) { box in
        box.scroll(
          .vertical, positionID: scrolledBox.positionID, maxID: scrolledBox.maxID,
          notchMaxID: scrolledBox.notchMaxID)
      }
    }
  }

  /// How a host hands over the scroll extents its layout measured.
  enum ScrollExtentRoute: CaseIterable {
    /// In the request's `measuredComponents`, as the AppKit player does.
    case measuredComponents
    /// Through `publishScrollLayout` before the request, as the UIKit player does.
    case publishedLayout

    /// A request at `timeSeconds` on `session` after the extents of `measured` came this way.
    func request(
      _ session: NativeSwiftDocumentSession, at timeSeconds: TimeInterval,
      measured: [Int: NativeSwiftMeasuredSize]
    ) throws {
      switch self {
      case .measuredComponents:
        _ = try session.snapshot(timeSeconds: timeSeconds, measuredComponents: measured)
      case .publishedLayout:
        session.publishScrollLayout(measured.compactMapValues(\.scroll))
        _ = try session.snapshot(timeSeconds: timeSeconds)
      }
    }
  }

  /// A host's first layout measures the scroll extents after the first frame, at its instant:
  /// AndroidX measures before its first paint (RemoteComposeView onMeasure, then onDraw), so the
  /// shown frame reads the extents and steps `RUN_ACTION` and plays its sound once, whichever way
  /// the host hands the extents over.
  @Test(arguments: ScrollExtentRoute.allCases)
  func aScrollExtentRefinementRecomputesValuesWithoutRunningTheFrameAgain(
    route: ScrollExtentRoute
  ) throws {
    let session = try NativeSwiftDocumentSession.open(data: Self.counterSoundAndScrollDocument)
    _ = try session.snapshot(timeSeconds: Self.acceptedSeconds)
    let counterAfterTheFrame = session.currentValues().floats[Self.counterID]
    _ = session.takeFrameEffects()

    try route.request(session, at: Self.acceptedSeconds, measured: Self.measuredScrolledBox)

    let doubledOverflow = (Self.scrollContent - Self.scrollViewport) * Self.scrollMaxMultiplier
    #expect(session.currentValues().floats[Self.doubledScrollMaxID] == doubledOverflow)
    #expect(session.currentValues().floats[Self.counterID] == counterAfterTheFrame)
    #expect(session.takeFrameEffects().isEmpty)
  }

  // MARK: A conformance query at the accepted instant

  /// A particle query keeps the values it computes and, asked at a later time, moves the particles:
  /// a change, so the next request at the accepted instant is a new frame, whichever value probe
  /// resolved that later time first.
  @Test(arguments: [nil] + ValueProbe.allCases.map(Optional.some))
  func aRequestAfterAParticleQueryIsANewFrameAtTheAcceptedInstant(probeFirst: ValueProbe?) throws {
    let session = try NativeSwiftDocumentSession.open(
      data: Self.counterSoundHapticAndParticleDocument)
    _ = try session.snapshot(timeSeconds: Self.acceptedSeconds, wallClock: Self.acceptedWallClock)
    let afterTheFrame = AfterARequest(session)
    try probeFirst?.run(on: session, at: Self.nextFrameSeconds)
    _ = try session.particleSnapshots(timeSeconds: Self.nextFrameSeconds)

    _ = try session.snapshot(timeSeconds: Self.acceptedSeconds, wallClock: Self.acceptedWallClock)
    let afterTheRequest = AfterARequest(session)

    #expect(afterTheRequest.counter == afterTheFrame.counter.map { $0 + 1 })
    #expect(afterTheRequest.effects == Self.oneFramesEffects)
  }

  /// A read-only value probe: values, a matrix or a float list at an instant.
  enum ValueProbe: CaseIterable {
    case values, matrix, floatList

    /// An id the document does not declare: the probe still resolves the instant it is asked at.
    static let undeclaredID = 999

    func run(on session: NativeSwiftDocumentSession, at timeSeconds: TimeInterval) throws {
      switch self {
      case .values:
        _ = try session.probeValues(timeSeconds: timeSeconds, wallClock: acceptedWallClock)
      case .matrix: _ = try session.probeMatrix(id: Self.undeclaredID, timeSeconds: timeSeconds)
      case .floatList:
        _ = try session.probeFloatList(
          id: Self.undeclaredID, dynamic: true, timeSeconds: timeSeconds)
      }
    }
  }

  /// Every value probe and the instant it is asked at, except `probeValues` at a later time: that
  /// probe draws, so it steps the particles there.
  static let probesThatMoveNoParticles: [(ValueProbe, TimeInterval)] =
    ValueProbe.allCases.flatMap { probe in
      [acceptedSeconds, nextFrameSeconds].map { (probe, $0) }
    }.filter { $0 != (.values, nextFrameSeconds) }

  /// A value probe that moves no particles leaves the accepted frame as it was: a request at
  /// the accepted instant is the same frame and runs no `RUN_ACTION` or effect again.
  @Test(arguments: probesThatMoveNoParticles)
  func aRequestAfterAValueProbeIsTheSameFrame(probe: ValueProbe, probeSeconds: TimeInterval)
    throws
  {
    let session = try NativeSwiftDocumentSession.open(
      data: Self.counterSoundHapticAndParticleDocument)
    _ = try session.snapshot(timeSeconds: Self.acceptedSeconds, wallClock: Self.acceptedWallClock)
    let afterTheFrame = AfterARequest(session)
    try probe.run(on: session, at: probeSeconds)

    _ = try session.snapshot(timeSeconds: Self.acceptedSeconds, wallClock: Self.acceptedWallClock)
    let afterTheRequest = AfterARequest(session)

    #expect(afterTheRequest.counter == afterTheFrame.counter)
    #expect(afterTheRequest.effects.isEmpty)
  }

  /// `probeValues` at a later time steps the particles to it, a change like a particle query's,
  /// so the next request at the accepted instant is a new frame.
  @Test func aRequestAfterAValuesProbeThatMovesParticlesIsANewFrame() throws {
    let session = try NativeSwiftDocumentSession.open(
      data: Self.counterSoundHapticAndParticleDocument)
    _ = try session.snapshot(timeSeconds: Self.acceptedSeconds, wallClock: Self.acceptedWallClock)
    let afterTheFrame = AfterARequest(session)
    try ValueProbe.values.run(on: session, at: Self.nextFrameSeconds)

    _ = try session.snapshot(timeSeconds: Self.acceptedSeconds, wallClock: Self.acceptedWallClock)
    let afterTheRequest = AfterARequest(session)

    #expect(afterTheRequest.counter == afterTheFrame.counter.map { $0 + 1 })
    #expect(afterTheRequest.effects == Self.oneFramesEffects)
  }

  // MARK: A refinement retargets a tween over a measured size

  /// The box a tween follows, the width it publishes, the tween (1 s, linear) and the canvas.
  static let followedBoxID = 5
  static let followedWidthID = 90
  static let followingTweenID = 91
  static let tweenCanvasID = 16
  static let tweenSeconds: Float = 1
  /// The box's width at the first frame, at its refinement, and the two later frames.
  static let firstMeasuredWidth: Float = 40
  static let refinedWidth: Float = 100
  static let midTweenSeconds = 0.5
  static let afterTheTweenSeconds = 2.0

  static let followingTweenDocument = ResolutionTestDocument.data(
    side: ResolutionTestDocument.largeSide
  ) { document in
    document.floatConstant(counterID, 0)
    document.floatExpression(counterPlusOneID, [.variable(counterID), .literal(1), .add])
    document.componentWidth(of: followedBoxID, into: followedWidthID)
    document.animatedFloat(
      followingTweenID, .variable(followedWidthID),
      animation: [
        Writer.literal(tweenSeconds), Int(NativeSwiftFloatEasingType.cubicLinear.rawValue),
      ])
    document.root { root in
      root.box(componentID: followedBoxID)
      root.canvas(componentID: tweenCanvasID) { canvas in
        canvas.runAction { $0.setFloat(counterID, toExpression: counterPlusOneID) }
        canvas.drawRect(widthFrom: followingTweenID)
      }
    }
  }

  /// A deliberate deviation from AndroidX's one-paint lag: AndroidX paints
  /// (RemoteComposeView.java:1362 at eea249910d72) before layout publishes the width. A refinement
  /// retargets from its last target (FloatExpression.java:137-143): 40, then 70; one RUN_ACTION.
  @Test func aRefinementRetargetsATweenOverTheMeasuredSizeWithoutAFrameOfLag() throws {
    let session = try NativeSwiftDocumentSession.open(data: Self.followingTweenDocument)
    func drawnWidth(at seconds: TimeInterval, boxWidth: Float) throws -> [Float] {
      let box = [
        Self.followedBoxID: NativeSwiftMeasuredSize(width: boxWidth, height: boxWidth)
      ]
      return try session.snapshot(timeSeconds: seconds, measuredComponents: box).drawnWidths
    }
    let firstFrame = try drawnWidth(at: Self.acceptedSeconds, boxWidth: Self.firstMeasuredWidth)
    let counterAfterTheFrame = session.currentValues().floats[Self.counterID]

    let refined = try drawnWidth(at: Self.acceptedSeconds, boxWidth: Self.refinedWidth)
    let counterAfterTheRefinement = session.currentValues().floats[Self.counterID]
    let midTween = try drawnWidth(
      at: Self.acceptedSeconds + Self.midTweenSeconds, boxWidth: Self.refinedWidth)
    let landed = try drawnWidth(
      at: Self.acceptedSeconds + Self.afterTheTweenSeconds, boxWidth: Self.refinedWidth)

    let halfway = (Self.firstMeasuredWidth + Self.refinedWidth) / 2
    #expect(refined == [Self.firstMeasuredWidth], "first frame \(firstFrame)")
    #expect(midTween == [halfway])
    #expect(landed == [Self.refinedWidth])
    #expect(counterAfterTheRefinement == counterAfterTheFrame)
  }
}

extension Writer {
  /// The `HapticFeedback` operation of `hapticType`.
  func haptic(_ hapticType: Int) {
    u8(NativeSwiftWireOpcode.hapticFeedback).int(hapticType)
  }
}
