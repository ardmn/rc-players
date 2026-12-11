import Foundation
import Testing

@testable @_spi(Conformance) @_spi(LayoutAnimation) @_spi(RemoteComposeController) import RcNativePlayerCore

/// What a frame delivers and computes: a paint or a repeat synthesises no sound, a new wall clock
/// at the same instant delivers effects with recomputed values, and a forward read outside canvases
/// equals what it reads. An open decision's departure from its rule is a known issue.
@Suite struct NativeSwiftFrameEffectsAndForwardReadTests {
  typealias Spec = SizeAnimationPaintSpec

  // MARK: A paint does not synthesise the sound its frame played

  static let toneID = 784
  static let toneFrequencyHertz: Float = 440
  /// A long tone, so a needless synthesis costs a large WAV payload.
  static let toneDurationSeconds: Float = 5
  static let firstFrameSeconds = 0.0
  static let nextFrameSeconds = 1.0

  /// A canvas whose `RUN_ACTION` plays a 5 s tone, then draws the box's width.
  static func toneFrames() throws -> Spec.HostFrames {
    try Spec.laidOutSession(
      values: { $0.tone(toneID, frequencyHertz: toneFrequencyHertz, seconds: toneDurationSeconds) },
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

  /// A frame synthesises its tone once; a paint at a shown width, and a repeat of the frame's
  /// instant, synthesise and deliver nothing; the next frame synthesises it again.
  @Test func aPaintAndARepeatDoNotSynthesiseTheFramesTone() throws {
    let frames = try Self.toneFrames()
    let frameSynthesisCount = frames.session.synthesizedSoundCount
    let frameSounds = Self.soundIDs(frames.session.takeFrameEffects())

    _ = try frames.paint(boxWidth: Spec.shownWidth)
    let paintEffects = frames.session.takeFrameEffects()
    try frames.layOut(timeSeconds: Self.firstFrameSeconds)
    _ = try frames.paint(boxWidth: Spec.shownWidth)
    let repeatEffects = frames.session.takeFrameEffects()
    let synthesisCountAfterPaints = frames.session.synthesizedSoundCount
    try frames.layOut(timeSeconds: Self.nextFrameSeconds)

    #expect(frameSynthesisCount == 1)
    #expect(frameSounds == [Self.toneID])
    #expect(paintEffects.isEmpty)
    #expect(repeatEffects.isEmpty)
    #expect(synthesisCountAfterPaints == 1)
    #expect(frames.session.synthesizedSoundCount == 2)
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

  /// A frame's `RUN_ACTION` effects are delivered once per accepted frame: a snapshot of the same
  /// time with a new wall clock delivers them exactly when its actions' values are recomputed.
  @Test func aNewWallClockAtTheSameTimeDeliversEffectsWithItsValues() throws {
    let session = try NativeSwiftDocumentSession.open(data: Self.wallClockActionDocument)
    _ = try session.snapshot(timeSeconds: Self.frameSeconds, wallClock: Self.firstWallClock)
    let firstEffects = session.takeFrameEffects()

    _ = try session.snapshot(timeSeconds: Self.frameSeconds, wallClock: Self.secondWallClock)
    let copiedSeconds = session.currentValues().floats[Self.wallSecondsCopyID]
    let secondEffects = session.takeFrameEffects()
    _ = try session.snapshot(timeSeconds: Self.laterFrameSeconds, wallClock: Self.thirdWallClock)
    let laterEffects = session.takeFrameEffects()

    #expect(firstEffects == Self.oneSound)
    withKnownIssue("New wall clock at the same time: open decision, tracked separately") {
      let valuesRecomputed = copiedSeconds == Self.secondWallClockSeconds
      let effectsDelivered = secondEffects == Self.oneSound
      #expect(valuesRecomputed == effectsDelivered)
    }
    #expect(laterEffects == Self.oneSound)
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

  /// `A = B + 0` declared before `B = boxWidth + host`, at document level; the root holds the box.
  static let forwardReadDocument = ResolutionTestDocument.data { document in
    document.componentWidth(of: boxID, into: boxWidthID)
    document.floatConstant(hostValueID, hostInitialValue)
    document.floatExpression(forwardReaderID, [.variable(readValueID), .literal(0), .add])
    document.floatExpression(readValueID, [.variable(boxWidthID), .variable(hostValueID), .add])
    document.root { root in
      root.box(componentID: boxID) { $0.width(.literal(boxDeclaredWidth)) }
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

  /// A forward read outside canvases follows one rule in every frame: the reader equals the value
  /// it reads, whether a host write or a new size changed that value.
  @Test func aForwardReadOutsideCanvasesFollowsOneRuleEveryFrame() throws {
    let session = try NativeSwiftDocumentSession.open(data: Self.forwardReadDocument)
    var readerAndRead: [(reader: Float?, read: Float?)] = []

    for (frameIndex, frame) in Self.forwardReadFrames.enumerated() {
      if let hostWrite = frame.hostWrite { session.setFloat(hostWrite, forID: Self.hostValueID) }
      _ = try session.snapshot(
        timeSeconds: TimeInterval(frameIndex + 1), measuredComponents: frame.measured)
      let floats = session.currentValues().floats
      readerAndRead.append((floats[Self.forwardReaderID], floats[Self.readValueID]))
    }

    withKnownIssue("Forward reads outside canvases: open decision, tracked separately") {
      for frameValues in readerAndRead { #expect(frameValues.reader == frameValues.read) }
    }
  }
}

extension Writer {
  /// A `SoundExpression` sine tone at full volume and normal rate (AndroidX
  /// SoundExpression.java:66-81@eea249910d72: params `[TYPE_TONE_NAN, frequency, duration, waveform]`).
  func tone(_ soundID: Int, frequencyHertz: Float, seconds: Float) {
    let (fullVolume, normalRate) = (Float(1), Float(1))
    let toneType = 10
    let sineWaveform: Float = 0
    let params = [
      Writer.nanReference(toneType), Writer.literal(frequencyHertz),
      Writer.literal(seconds), Writer.literal(sineWaveform),
    ]
    u8(NativeSwiftWireOpcode.soundExpression).int(soundID).float(fullVolume).float(fullVolume)
      .float(normalRate).int(params.count)
    for param in params { int(param) }
  }
}
