import Foundation
import Testing

@testable @_spi(Conformance) @_spi(LayoutAnimation) @_spi(RemoteComposeController) import RcNativePlayerCore

/// What a frame delivers and computes: a paint or a repeat delivers no sound, a new wall clock
/// at the same instant delivers effects with recomputed values, and a forward read outside canvases
/// lags one frame. An open decision's departure from its rule is a known issue.
@Suite struct NativeSwiftFrameEffectsAndForwardReadTests {
  typealias Spec = SizeAnimationPaintSpec

  // MARK: A paint does not deliver the sound its frame played

  static let toneID = 784
  static let toneFrequencyHertz: Float = 440
  /// A long tone, so a needless delivery costs a large WAV payload.
  static let toneDurationSeconds: Float = 5
  static let firstFrameSeconds = 0.0
  static let nextFrameSeconds = 1.0

  /// A canvas whose `RUN_ACTION` plays a 5 s tone, then draws the box's width.
  static func toneFrames() throws -> Spec.HostFrames {
    try Spec.laidOutSession(
      values: {
        $0.tone(toneID, frequency: .literal(toneFrequencyHertz), seconds: toneDurationSeconds)
      },
      canvas: { canvas in
        canvas.runAction { $0.playSound(toneID) }
        canvas.drawRect(widthFrom: Spec.widthID)
      })
  }

  /// The ids of the sounds in `effects`.
  static func soundIDs(_ effects: [NativeSwiftEvent]) -> [Int] {
    effects.compactMap { effect in
      guard case .playSound(let soundID, _) = effect else { return nil }
      return soundID
    }
  }

  /// A frame delivers its tone once; a paint at a shown width, and a repeat of the frame's
  /// instant, deliver nothing; the next frame delivers it again.
  @Test func aPaintAndARepeatDoNotDeliverTheFramesTone() throws {
    let frames = try Self.toneFrames()
    let frameSounds = Self.soundIDs(frames.session.takeFrameEffects())

    _ = try frames.paint(boxWidth: Spec.shownWidth)
    let paintEffects = frames.session.takeFrameEffects()
    try frames.layOut(timeSeconds: Self.firstFrameSeconds)
    _ = try frames.paint(boxWidth: Spec.shownWidth)
    let repeatEffects = frames.session.takeFrameEffects()
    try frames.layOut(timeSeconds: Self.nextFrameSeconds)
    let nextFrameSounds = Self.soundIDs(frames.session.takeFrameEffects())

    #expect(frameSounds == [Self.toneID])
    #expect(paintEffects.isEmpty)
    #expect(repeatEffects.isEmpty)
    #expect(nextFrameSounds == [Self.toneID])
  }

  // MARK: A frame delivers its tone once

  static let particleSystemID = 785
  static let particlePositionID = 786
  /// Frames after the first, each at a new instant.
  static let laterFramesSeconds = [1.0, 2.0, 3.0]

  /// The tone canvas beside a particle system whose loop moves the particle one unit a frame.
  static func toneAndMovingParticleFrames() throws -> Spec.HostFrames {
    try Spec.laidOutSession(
      values: { values in
        values.tone(toneID, frequency: .literal(toneFrequencyHertz), seconds: toneDurationSeconds)
        values.particles(particleSystemID, variableID: particlePositionID, initially: [.literal(0)])
        values.particleLoop(
          particleSystemID, restart: [.literal(0)],
          update: [.variable(particlePositionID), .literal(1), .add])
      },
      canvas: { canvas in
        canvas.runAction { $0.playSound(toneID) }
        canvas.drawRect(widthFrom: Spec.widthID)
      })
  }

  /// Each frame delivers its tone once, while a particle loop moves every frame.
  @Test func eachFrameDeliversItsToneOnceBesideAParticleLoop() throws {
    let frames = try Self.toneAndMovingParticleFrames()
    _ = frames.session.takeFrameEffects()
    var soundsPerFrame: [[Int]] = []

    for frameSeconds in Self.laterFramesSeconds {
      try frames.layOut(timeSeconds: frameSeconds)
      soundsPerFrame.append(Self.soundIDs(frames.session.takeFrameEffects()))
    }

    #expect(soundsPerFrame == Self.laterFramesSeconds.map { _ in [Self.toneID] })
  }

  // MARK: A tone reading a parameter declared after its RUN_ACTION

  static let risingToneID = 787
  static let risingFrequencyID = 788
  /// The rising tone's frequency at time 0, and how much it rises each second.
  static let risingFrequencyAtZeroHertz: Float = 200
  static let risingHertzPerSecond: Float = 100
  /// The tone's frequency `200 + 100 * t` hertz, so each frame's tone differs.
  static let risingFrequency: [FloatWord] = [
    .literal(risingFrequencyAtZeroHertz), .literal(risingHertzPerSecond),
    .variable(NativeSwiftSystemVariables.continuousSeconds), .multiply, .add,
  ]

  /// A width the tone's `RUN_ACTION` writes for the canvas to draw, so the canvas reads it.
  static let actionWrittenWidthID = 789
  static let actionWrittenWidth: Float = 10

  /// A canvas whose `RUN_ACTION` plays a tone whose frequency the canvas declares before or after
  /// the action, and, when `feedingTheCanvas`, writes a width the canvas draws; the sounds each
  /// later frame delivers.
  static func risingToneSounds(frequencyAfterTheAction: Bool, feedingTheCanvas: Bool = false)
    throws -> [[NativeSwiftEvent]]
  {
    let frames = try Spec.laidOutSession(
      values: {
        $0.tone(
          risingToneID, frequency: .variable(risingFrequencyID), seconds: toneDurationSeconds)
      },
      canvas: { canvas in
        if !frequencyAfterTheAction { canvas.floatExpression(risingFrequencyID, risingFrequency) }
        canvas.runAction { actions in
          if feedingTheCanvas { actions.setFloat(actionWrittenWidthID, to: actionWrittenWidth) }
          actions.playSound(risingToneID)
        }
        if frequencyAfterTheAction { canvas.floatExpression(risingFrequencyID, risingFrequency) }
        canvas.drawRect(widthFrom: feedingTheCanvas ? actionWrittenWidthID : Spec.widthID)
      })
    _ = frames.session.takeFrameEffects()
    return try laterFramesSeconds.map { frameSeconds in
      try frames.layOut(timeSeconds: frameSeconds)
      return frames.session.takeFrameEffects()
    }
  }

  /// A tone plays the frame's frequency whether its parameter is declared before or after the
  /// `RUN_ACTION` that plays it.
  @Test func aToneReadsItsFramesParameterWhereverItIsDeclared() throws {
    let declaredBefore = try Self.risingToneSounds(frequencyAfterTheAction: false)

    let declaredAfter = try Self.risingToneSounds(frequencyAfterTheAction: true)

    withKnownIssue(
      "A tone parameter declared after its RUN_ACTION lags a frame; pre-existing, tracked separately"
    ) {
      #expect(declaredAfter == declaredBefore)
    }
  }

  /// A tone of a `RUN_ACTION` whose write the canvas draws plays the frame's frequency whether
  /// its parameter is declared before or after the action: the action's forward reads settle,
  /// its tone's parameters among them.
  @Test func aToneOfAnActionFeedingTheCanvasReadsItsFramesParameterWhereverItIsDeclared() throws {
    let declaredBefore = try Self.risingToneSounds(
      frequencyAfterTheAction: false, feedingTheCanvas: true)

    let declaredAfter = try Self.risingToneSounds(
      frequencyAfterTheAction: true, feedingTheCanvas: true)

    #expect(declaredAfter == declaredBefore)
  }

  // MARK: A new wall clock at the accepted frame's time

  static let wallSecondsID = 780
  static let wallSecondsCopyID = 781
  static let wallSecondsCopyExpressionID = 782
  static let soundID = 783
  static let soundBytes = Data([1])
  /// The time attribute's instant: an id nothing declares, so the attribute reads the wall clock.
  static let undeclaredInstantID = 0
  static let frameSeconds = 5.0
  static let laterFrameSeconds = 6.0
  /// Three wall clocks whose seconds field differs, so a value read at each shows which one it saw.
  static let firstWallClock = NativeSwiftWallClock(epochMillis: 11_000)
  static let secondWallClock = NativeSwiftWallClock(epochMillis: 22_000)
  static let thirdWallClock = NativeSwiftWallClock(epochMillis: 33_000)
  static let secondWallClockSeconds: Float = 22

  /// A root whose `RUN_ACTION` copies the wall clock's seconds and plays a sound.
  static let wallClockActionDocument = ResolutionTestDocument.data { document in
    document.timeAttribute(
      wallSecondsID, NativeSwiftTimeAttributeType.second, of: undeclaredInstantID)
    document.floatExpression(wallSecondsCopyExpressionID, [.variable(wallSecondsID)])
    document.sound(soundID, soundBytes)
    document.root { root in
      root.runAction { actions in
        actions.setFloat(wallSecondsCopyID, toExpression: wallSecondsCopyExpressionID)
        actions.playSound(soundID)
      }
    }
  }

  static let oneSound: [NativeSwiftEvent] = [.playSound(id: soundID, data: soundBytes)]

  /// What a snapshot at the accepted frame's time with a new wall clock left: the copied seconds
  /// and the effects it delivered.
  struct NewWallClockAtTheSameTime {
    let copiedSeconds: Float?
    let effects: [NativeSwiftEvent]
  }

  /// Takes a frame at `frameSeconds` with `firstWallClock`, then a snapshot of the same time with
  /// `secondWallClock`; returns the first frame's effects and what the second snapshot left.
  static func snapshotWithANewWallClock(
    _ session: NativeSwiftDocumentSession
  ) throws -> (firstEffects: [NativeSwiftEvent], second: NewWallClockAtTheSameTime) {
    _ = try session.snapshot(timeSeconds: frameSeconds, wallClock: firstWallClock)
    let firstEffects = session.takeFrameEffects()
    _ = try session.snapshot(timeSeconds: frameSeconds, wallClock: secondWallClock)
    let second = NewWallClockAtTheSameTime(
      copiedSeconds: session.currentValues().floats[wallSecondsCopyID],
      effects: session.takeFrameEffects())
    return (firstEffects, second)
  }

  /// A snapshot at the same time with a new wall clock is a new frame: its `RUN_ACTION` values
  /// follow the new clock and its effects are delivered.
  @Test func aNewWallClockAtTheSameTimeDeliversEffectsWithItsValues() throws {
    let session = try NativeSwiftDocumentSession.open(data: Self.wallClockActionDocument)
    let (firstEffects, second) = try Self.snapshotWithANewWallClock(session)
    let (copiedSeconds, secondEffects) = (second.copiedSeconds, second.effects)
    _ = try session.snapshot(timeSeconds: Self.laterFrameSeconds, wallClock: Self.thirdWallClock)
    let laterEffects = session.takeFrameEffects()

    #expect(firstEffects == Self.oneSound)
    #expect(copiedSeconds == Self.secondWallClockSeconds)
    #expect(secondEffects == Self.oneSound)
    #expect(laterEffects == Self.oneSound)
  }

  /// A new wall clock at the accepted frame's time leaves values and effects in step: the copy
  /// keeps the first clock's seconds and no effect, or takes the new clock's and its one sound.
  @Test func aNewWallClockAtTheSameTimeKeepsValuesAndEffectsInStep() throws {
    let session = try NativeSwiftDocumentSession.open(data: Self.wallClockActionDocument)

    let second = try Self.snapshotWithANewWallClock(session).second

    let valuesRecomputed = second.copiedSeconds == Self.secondWallClockSeconds
    let effectsDelivered = second.effects == Self.oneSound
    #expect(valuesRecomputed == effectsDelivered)
  }

  // MARK: A forward read outside canvases

  static let boxID = 5
  static let boxWidthID = 90
  static let forwardReaderID = 770
  static let readValueID = 771
  static let hostValueID = 772
  static let boxDeclaredWidth: Float = 30
  static let hostInitialValue: Float = 0
  /// A measured width other than the declared one, so a frame with it moves the box's width.
  static let measuredBoxWidth: Float = 99
  static let measuredBoxHeight: Float = 10
  static let measuredBox = [
    boxID: NativeSwiftMeasuredSize(width: measuredBoxWidth, height: measuredBoxHeight)
  ]

  static let unrelatedCanvasID = 16
  static let unrelatedCanvasWidthID = 773
  static let unrelatedCanvasWidth: Float = 7

  /// `A = B + 0` declared before `B = boxWidth + host`, at document level; the root holds the box
  /// and, `besideAnUnrelatedCanvas`, a canvas drawing a constant.
  static func forwardReadDocument(besideAnUnrelatedCanvas: Bool = false) -> Data {
    ResolutionTestDocument.data { document in
      document.componentWidth(of: boxID, into: boxWidthID)
      document.floatConstant(hostValueID, hostInitialValue)
      document.floatConstant(unrelatedCanvasWidthID, unrelatedCanvasWidth)
      document.floatExpression(forwardReaderID, [.variable(readValueID), .literal(0), .add])
      document.floatExpression(
        readValueID, [.variable(boxWidthID), .variable(hostValueID), .add])
      document.root { root in
        root.box(componentID: boxID) { $0.width(.literal(boxDeclaredWidth)) }
        if besideAnUnrelatedCanvas {
          root.canvas(componentID: unrelatedCanvasID) {
            $0.drawRect(widthFrom: unrelatedCanvasWidthID)
          }
        }
      }
    }
  }

  /// One frame of the forward-read document: the host's write, then the measured sizes.
  struct ForwardReadFrame {
    let hostWrite: Float?
    let measured: [Int: NativeSwiftMeasuredSize]
  }

  /// Frames with no size, then with a measured box; each host write differs from the last.
  static let forwardReadFrames = [
    ForwardReadFrame(hostWrite: nil, measured: [:]),
    ForwardReadFrame(hostWrite: 5, measured: [:]),
    ForwardReadFrame(hostWrite: 7, measured: measuredBox),
    ForwardReadFrame(hostWrite: 9, measured: measuredBox),
  ]

  /// Frames measuring the box at a new width each (laid out, midway, shown), with no host write.
  static let resizingFrames = [
    Spec.laidOutWidth, (Spec.laidOutWidth + Spec.shownWidth) / 2, Spec.shownWidth,
  ].map { width in
    ForwardReadFrame(
      hostWrite: nil,
      measured: [boxID: NativeSwiftMeasuredSize(width: width, height: measuredBoxHeight)])
  }

  /// What a float id nothing has written reads: AndroidX IntFloatMap.get returns 0 for a missing
  /// key (IntFloatMap.java:78-83@eea249910d72).
  static let unwrittenFloat: Float = 0
  /// The first frame's reader: the read value as declared, the box width unwritten plus the host's
  /// initial value.
  static let readerBeforeAnyWalk: Float? = unwrittenFloat + hostInitialValue

  /// The reader `A` and the read value `B` after each of `frames`, one frame per second.
  static func readerAndReadPerFrame(
    _ document: Data, frames: [ForwardReadFrame]
  ) throws -> (readers: [Float?], reads: [Float?]) {
    let session = try NativeSwiftDocumentSession.open(data: document)
    var readers: [Float?] = []
    var reads: [Float?] = []
    for (frameIndex, frame) in frames.enumerated() {
      if let hostWrite = frame.hostWrite { session.setFloat(hostWrite, forID: hostValueID) }
      _ = try session.snapshot(
        timeSeconds: TimeInterval(frameIndex + 1), measuredComponents: frame.measured)
      let floats = session.currentValues().floats
      readers.append(floats[forwardReaderID])
      reads.append(floats[readValueID])
    }
    return (readers, reads)
  }

  /// A forward read outside canvases lags one frame in every frame, as AndroidX's single in-order
  /// pass per paint does (CoreDocument.java:2466-2488@eea249910d72).
  @Test func aForwardReadOutsideCanvasesLagsOneFrameInEveryFrame() throws {
    let perFrame = try Self.readerAndReadPerFrame(
      Self.forwardReadDocument(), frames: Self.forwardReadFrames)

    #expect(perFrame.readers == [Self.readerBeforeAnyWalk] + perFrame.reads.dropLast())
  }

  /// A canvas that reads nothing of the forward read leaves it lagging one frame, as without it.
  @Test func anUnrelatedCanvasDoesNotSettleAForwardReadOutsideCanvases() throws {
    let withoutCanvas = try Self.readerAndReadPerFrame(
      Self.forwardReadDocument(), frames: Self.resizingFrames)

    let withCanvas = try Self.readerAndReadPerFrame(
      Self.forwardReadDocument(besideAnUnrelatedCanvas: true), frames: Self.resizingFrames)

    #expect(withCanvas.readers == withoutCanvas.readers)
    #expect(withCanvas.readers == [Self.readerBeforeAnyWalk] + withCanvas.reads.dropLast())
  }

  // MARK: A tween of a later target outside canvases

  /// The tween, declared before its target.
  static let laterTweenID = 778
  /// The tween's target, written after it.
  static let laterTargetID = 779
  /// The constant the target holds, where the tween lands.
  static let laterTarget: Float = 50
  /// The tween's duration.
  static let laterTweenSeconds: Float = 1
  /// A linear tween over `laterTweenSeconds`.
  static let laterTweenLinear = [
    Writer.literal(laterTweenSeconds), Int(NativeSwiftFloatEasingType.cubicLinear.rawValue),
  ]
  /// The opening frame, where the tween reads the target unwritten, the frame it starts easing
  /// on, and a frame past its landing.
  static let laterTweenFrames: [TimeInterval] = [0, 1, 2.5]

  /// `T = tween(target)` declared before `target = 50`, beside the box: no canvas reads it.
  static let laterTweenDocument = ResolutionTestDocument.data { document in
    document.animatedFloat(laterTweenID, .variable(laterTargetID), animation: laterTweenLinear)
    document.floatExpression(laterTargetID, [.literal(laterTarget)])
    document.root { root in
      root.box(componentID: boxID) { $0.width(.literal(boxDeclaredWidth)) }
    }
  }

  /// The tween reads its target a frame late, as any forward read outside canvases, then eases to
  /// it: the frame after its landing shows the target, not the opening frame reused.
  @Test func aTweenOfALaterTargetOutsideCanvasesLandsOnItsTarget() throws {
    let session = try NativeSwiftDocumentSession.open(data: Self.laterTweenDocument)

    for time in Self.laterTweenFrames { _ = try session.snapshot(timeSeconds: time) }

    #expect(session.currentValues().floats[Self.laterTweenID] == Self.laterTarget)
  }

  // MARK: A still document with a forward read

  static let stillReaderID = 776
  static let stillWrittenID = 777
  static let stillWrittenValue: Float = 5
  static let stillFrameTimesSeconds = [1.0, 2.0, 3.0, 4.0]

  /// `reader = written + 1` declared before `written = 5` beside a canvas drawing the box's
  /// width: nothing moves, and the reader reads forward outside canvases.
  static func stillForwardReadFrames() throws -> Spec.HostFrames {
    try Spec.laidOutSession(
      values: { document in
        document.floatExpression(stillReaderID, [.variable(stillWrittenID), .literal(1), .add])
        document.floatExpression(stillWrittenID, [.literal(stillWrittenValue)])
      },
      canvas: { $0.drawRect(widthFrom: Spec.widthID) })
  }

  /// A still document's forward read settles by the second frame, so later frames reuse its
  /// snapshot instead of rebuilding it.
  @Test func aStillDocumentWithAForwardReadReusesItsSettledSnapshot() throws {
    let host = try Self.stillForwardReadFrames()

    let versions = try Self.stillFrameTimesSeconds.map { time in
      try host.layOut(timeSeconds: time)
      return host.frame.componentPaintSnapshotVersion
    }

    let settledVersion = try #require(versions.first)
    #expect(versions == versions.map { _ in settledVersion })
  }

  // MARK: A forward read in a draw at the document's root

  static let rootDrawnValueID = 774

  /// No root layout: a rect drawn at the document's root reads `boxWidth + 1`, declared after it,
  /// beside the box.
  static let rootDrawingDocument = ResolutionTestDocument.data(
    side: ResolutionTestDocument.largeSide
  ) { document in
    document.componentWidth(of: boxID, into: boxWidthID)
    document.drawRect(widthFrom: rootDrawnValueID)
    document.floatExpression(rootDrawnValueID, [.variable(boxWidthID), .literal(1), .add])
    document.box(componentID: boxID)
  }

  /// A paint at the accepted frame's own size draws what that frame drew: the last frame, at a new
  /// width, draws a lagging read, and the paint settles nothing the frame's walk left lagging.
  @Test func aPaintAtTheFramesSizeDrawsTheRootDrawingFramesValue() throws {
    let session = try NativeSwiftDocumentSession.open(data: Self.rootDrawingDocument)
    var frame = try session.snapshot()
    for (frameIndex, resizing) in Self.resizingFrames.enumerated() {
      frame = try session.snapshot(
        timeSeconds: TimeInterval(frameIndex + 1), measuredComponents: resizing.measured)
    }
    let acceptedSize = try #require(Self.resizingFrames.last).measured

    let painted = try session.paintCommands(shownComponents: acceptedSize)

    let paintedRoot = painted[frame.root.componentID] ?? frame.root.commands
    #expect(Spec.rectRightEdges(paintedRoot) == Spec.rectRightEdges(frame.root.commands))
  }

  /// A paint at another size redoes the accepted frame from its start with the frame's rules: the
  /// forward read still reads the frame's starting value, not the one settled at the shown size.
  @Test func aPaintMidMotionKeepsTheRootDrawingFramesLag() throws {
    let session = try NativeSwiftDocumentSession.open(data: Self.rootDrawingDocument)
    let frames = Self.resizingFrames.dropLast()
    var frame = try session.snapshot()
    for (frameIndex, resizing) in frames.enumerated() {
      frame = try session.snapshot(
        timeSeconds: TimeInterval(frameIndex + 1), measuredComponents: resizing.measured)
    }

    let shownBox = try #require(Self.resizingFrames.last).measured
    let painted = try session.paintCommands(shownComponents: shownBox)

    let paintedRoot = try #require(painted[frame.root.componentID])
    let valueAtTheFramesStart = Spec.laidOutWidth + 1
    #expect(Spec.rectRightEdges(paintedRoot) == [valueAtTheFramesStart])
  }

  static let rootParticleSystemID = 797
  static let rootParticlePositionID = 798

  /// `rootDrawingDocument` beside a particle whose loop moves it every frame, so each frame walks
  /// its steps a second time.
  static let rootDrawingDocumentBesideAMovingParticle = ResolutionTestDocument.data(
    side: ResolutionTestDocument.largeSide
  ) { document in
    document.componentWidth(of: boxID, into: boxWidthID)
    document.particles(
      rootParticleSystemID, variableID: rootParticlePositionID, initially: [.literal(0)])
    document.particleLoop(
      rootParticleSystemID, restart: [.literal(0)],
      update: [.variable(rootParticlePositionID), .literal(1), .add])
    document.drawRect(widthFrom: rootDrawnValueID)
    document.floatExpression(rootDrawnValueID, [.variable(boxWidthID), .literal(1), .add])
    document.box(componentID: boxID)
  }

  /// Each frame at a new width draws the root's forward read as the frame before left it, also
  /// when a moving particle makes the frame walk again: a root draw settles nothing.
  @Test func aRootDrawingFrameThatWalksAgainKeepsTheForwardReadsLag() throws {
    let session = try NativeSwiftDocumentSession.open(
      data: Self.rootDrawingDocumentBesideAMovingParticle)
    _ = try session.snapshot()
    var drawn: [Float] = []
    var reads: [Float?] = []

    for (frameIndex, resizing) in Self.resizingFrames.enumerated() {
      let frame = try session.snapshot(
        timeSeconds: TimeInterval(frameIndex + 1), measuredComponents: resizing.measured)
      drawn += Spec.rectRightEdges(frame.root.commands)
      reads.append(session.currentValues().floats[Self.rootDrawnValueID])
    }

    #expect(drawn.dropFirst().map(Optional.some) == Array(reads.dropLast()))
  }

  // MARK: A forward read of a time value outside canvases

  static let timeReaderID = 795
  static let tenTimesTimeID = 796
  static let integerTimeReaderID = 797
  static let integerTimeID = 798
  static let stallingBoxWidthID = 799
  static let timedBoxID = 6
  static let timedBoxWidthID = 91
  static let timedBoxHeight: Float = 10
  static let animationTime = NativeSwiftSystemVariables.animationTime
  /// `tenTimesTime` is `10 * time`, so a frame at whole seconds reads it as a multiple of ten.
  static let timeScale: Float = 10
  /// The time below which the stalling box keeps its width, so frames up to it move no size.
  static let stallUntilSeconds: Float = 2
  static let wholeSecondFrames = [1.0, 2.0, 3.0, 4.0]

  /// `reader = tenTimesTime + 1` declared before `tenTimesTime = 10 * time`, at document level,
  /// beside a box `10 * max(time, 2)` wide whose width is bound to a component value.
  static let stallingBoxForwardReadDocument = ResolutionTestDocument.data(
    side: ResolutionTestDocument.largeSide
  ) { document in
    document.componentWidth(of: timedBoxID, into: timedBoxWidthID)
    document.floatExpression(timeReaderID, [.variable(tenTimesTimeID), .literal(1), .add])
    document.floatExpression(
      tenTimesTimeID, [.variable(animationTime), .literal(timeScale), .multiply])
    document.floatExpression(
      stallingBoxWidthID,
      [
        .variable(animationTime), .literal(stallUntilSeconds), .maximum, .literal(timeScale),
        .multiply,
      ])
    document.root { root in
      root.box(componentID: timedBoxID) { box in
        box.width(.variable(stallingBoxWidthID))
        box.height(.literal(timedBoxHeight))
      }
    }
  }

  /// A forward read of a time value lags one frame in every frame, as Kotlin's single pass does,
  /// whether or not the frame moved a component value: the first frame reads the value's initial
  /// 0, each later frame the previous frame's `10 * time`.
  @Test func aForwardReadOfTimeLagsOneFrameWhetherOrNotASizeMoved() throws {
    let session = try NativeSwiftDocumentSession.open(data: Self.stallingBoxForwardReadDocument)

    let readerPerFrame = try Self.wholeSecondFrames.map { seconds in
      _ = try session.snapshot(timeSeconds: seconds)
      return session.currentValues().floats[Self.timeReaderID]
    }

    let firstFrameReader: Float = 1
    let previousFrameReaders = Self.wholeSecondFrames.dropLast().map {
      Self.timeScale * Float($0) + 1
    }
    #expect(readerPerFrame == [firstFrameReader] + previousFrameReaders)
  }

  /// `reader = tenTimesTime + 1` and `integerReader = integerTime + 1`, each declared before the
  /// time value it reads, beside a box `10 * time` wide whose width is bound to a component value
  /// when `bindsWidth`.
  static func timeForwardReadDocument(bindsWidth: Bool) -> Data {
    ResolutionTestDocument.data(side: ResolutionTestDocument.largeSide) { document in
      if bindsWidth { document.componentWidth(of: timedBoxID, into: timedBoxWidthID) }
      document.floatExpression(timeReaderID, [.variable(tenTimesTimeID), .literal(1), .add])
      document.floatExpression(
        tenTimesTimeID, [.variable(animationTime), .literal(timeScale), .multiply])
      document.integerExpression(
        integerTimeReaderID, [.variable(integerTimeID), .literal(1), .add])
      document.integerExpression(integerTimeID, [.variable(animationTime), .literal(0), .add])
      document.root { root in
        root.box(componentID: timedBoxID) { box in
          box.width(.variable(tenTimesTimeID))
          box.height(.literal(timedBoxHeight))
        }
      }
    }
  }

  /// The float and integer forward readers after each of the first three whole-second frames.
  static func timeReadersPerFrame(bindsWidth: Bool) throws -> [[Float?]] {
    let session = try NativeSwiftDocumentSession.open(
      data: timeForwardReadDocument(bindsWidth: bindsWidth))
    return try wholeSecondFrames.dropLast().map { seconds in
      _ = try session.snapshot(timeSeconds: seconds)
      let values = session.currentValues()
      return [values.floats[timeReaderID], values.integers[integerTimeReaderID].map(Float.init)]
    }
  }

  /// Binding a box's width to a component value, which moves every frame, leaves a forward read
  /// of time outside canvases lagging as it lags with nothing bound.
  @Test func aBoundComponentValueDoesNotChangeAForwardReadsLag() throws {
    let unbound = try Self.timeReadersPerFrame(bindsWidth: false)

    let bound = try Self.timeReadersPerFrame(bindsWidth: true)

    #expect(bound == unbound)
  }

  // MARK: A probe of a forward read in a canvas

  static let probedCanvasID = 17
  static let canvasForwardReaderID = 800
  static let canvasForwardWrittenID = 801
  static let canvasForwardWrittenValue: Float = 5

  /// A canvas drawing `reader = written + 1`, declared before `written = 5`, then a rect `written`
  /// wide: the read is forward, in a canvas.
  static let canvasForwardReadDocument = ResolutionTestDocument.data { document in
    document.root { root in
      root.canvas(componentID: probedCanvasID) { canvas in
        canvas.floatExpression(
          canvasForwardReaderID, [.variable(canvasForwardWrittenID), .literal(1), .add])
        canvas.drawRect(widthFrom: canvasForwardReaderID)
        canvas.floatExpression(canvasForwardWrittenID, [.literal(canvasForwardWrittenValue)])
        canvas.drawRect(widthFrom: canvasForwardWrittenID)
      }
    }
  }

  /// A probe is a frame's walk without its effects, so it gives the value the first frame shows.
  @Test func aProbeGivesTheCanvasForwardReadTheFirstFrameShows() throws {
    let probedSession = try NativeSwiftDocumentSession.open(data: Self.canvasForwardReadDocument)
    let shownSession = try NativeSwiftDocumentSession.open(data: Self.canvasForwardReadDocument)

    let probed = try probedSession.probeValues(timeSeconds: Self.firstFrameSeconds)
    _ = try shownSession.snapshot(timeSeconds: Self.firstFrameSeconds)
    let shown = shownSession.currentValues()

    let probedReader = probed.floats[Self.canvasForwardReaderID]
    let shownReader = shown.floats[Self.canvasForwardReaderID]
    #expect(probedReader == shownReader)
  }
}

extension Writer {
  /// A `SoundExpression` sine tone at `frequency` hertz, full volume and normal rate (AndroidX
  /// SoundExpression.java:66-81@eea249910d72: params `[TYPE_TONE_NAN, frequency, duration, waveform]`).
  func tone(_ soundID: Int, frequency: FloatWord, seconds: Float) {
    let (fullVolume, normalRate) = (Float(1), Float(1))
    let toneType = 10
    let sineWaveform: Float = 0
    let params = [
      Writer.nanReference(toneType), frequency.wireWord,
      Writer.literal(seconds), Writer.literal(sineWaveform),
    ]
    u8(NativeSwiftWireOpcode.soundExpression).int(soundID).float(fullVolume).float(fullVolume)
      .float(normalRate).int(params.count)
    for param in params { int(param) }
  }
}

extension NativeSwiftToneSynthesizer {
  /// The WAV payload of the tone `parameters` describe as `values` resolve them, as a frame
  /// synthesises it.
  static func synthesize(parameters: [UInt32], values: [Int: Float]) -> Data? {
    tone(parameters: parameters, values: values).flatMap(synthesize)
  }
}
