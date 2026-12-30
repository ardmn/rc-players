import RcNativePlayerTestDocuments
import Testing

@testable @_spi(RemoteComposeController) import RcNativePlayerCore

/// The effects of a frame go with that frame: one that can't be shown leaves none behind.
@Suite struct FailedFrameEffectsTests {
  private static let sizeID = 40
  private static let sizeName = "size"
  private static let textID = 41
  private static let hapticType = 1
  private static let soundID = 42
  /// The tag of a tone (`SoundExpression.java`), its frequency and its waveform, a sine.
  private static let toneTag: UInt32 = 0xff80_000a
  private static let toneHertz: Float = 440
  private static let sineWave: Float = 0
  /// A text of this size is refused.
  private static let refusedSize: Float = 0
  /// As the length of a tone, in seconds, it stays below the longest one that is played.
  private static let shownSize: Float = 1

  /// What every frame of the document plays.
  enum FrameEffect: Sendable {
    case haptic
    /// As many seconds long as the text is high.
    case tone
    /// The tone, played by a `RUN_ACTION`, which runs once for each time of a frame.
    case toneOfARunAction
  }

  /// A text whose size a host writes, and an effect on every frame.
  private static func session(playing effect: FrameEffect = .haptic) throws
    -> NativeSwiftDocumentSession
  {
    typealias Op = NativeSwiftWireOpcode
    let wire = NativeTestWire()
    wire.header(width: 100, height: 100)
    wire.u8(Op.dataFloat).int(sizeID).float(shownSize)
    wire.named(sizeID, NativeTestWire.NamedType.float, sizeName)
    wire.u8(Op.dataText).int(textID).utf8("A")
    if effect != .haptic {
      let volume: Float = 1
      let rate: Float = 1
      let tone = [
        Int(Int32(bitPattern: toneTag)), Int(toneHertz.bitPattern),
        NativeTestWire.reference(sizeID),
        Int(sineWave.bitPattern),
      ]
      wire.u8(Op.soundExpression).int(soundID).float(volume).float(volume).float(rate)
      wire.int(tone.count)
      for toneWord in tone { wire.int(toneWord) }
    }
    wire.beginRoot()
    wire.textLayout(
      id: 10, reading: textID, color: NativeTestDocuments.opaqueBlack, sizeID: sizeID)
    wire.end()
    switch effect {
    case .haptic: wire.u8(Op.hapticFeedback).int(hapticType)
    case .tone: wire.u8(Op.playSound).int(soundID)
    case .toneOfARunAction:
      wire.u8(Op.runAction).u8(Op.playSound).int(soundID)
      wire.end()
    }
    wire.end()
    return try NativeSwiftDocumentSession.open(data: wire.data)
  }

  @Test(arguments: [FrameEffect.haptic, .toneOfARunAction])
  func anInputAfterAFailedFramePlaysNoEffectOfIt(effect: FrameEffect) throws {
    let session = try Self.session(playing: effect)
    _ = try session.snapshot(timeSeconds: 0, wallClock: nil, isFrame: true)
    try #require(session.takeFrameEffects().count == 1)
    try #require(session.setFloat(Self.refusedSize, for: Self.sizeName))
    #expect(throws: NativeSwiftCoreError.self) {
      try session.snapshot(timeSeconds: 1, wallClock: nil, isFrame: true)
    }

    try #require(session.setFloat(Self.shownSize, for: Self.sizeName))
    _ = try session.snapshot(timeSeconds: 1, wallClock: nil, isFrame: false)

    #expect(session.takeFrameEffects().isEmpty)
  }

  @Test(arguments: [FrameEffect.haptic, .toneOfARunAction])
  func theSameFrameBuiltAfterARepairPlaysItsEffectOnce(effect: FrameEffect) throws {
    let session = try Self.session(playing: effect)
    try #require(session.setFloat(Self.refusedSize, for: Self.sizeName))
    #expect(throws: NativeSwiftCoreError.self) {
      try session.snapshot(timeSeconds: 1, wallClock: nil, isFrame: true)
    }
    #expect(session.takeFrameEffects().isEmpty)
    try #require(session.setFloat(Self.shownSize, for: Self.sizeName))

    _ = try session.snapshot(timeSeconds: 1, wallClock: nil, isFrame: true)
    #expect(session.takeFrameEffects().count == 1)

    _ = try session.snapshot(timeSeconds: 1, wallClock: nil, isFrame: true)
    #expect(session.takeFrameEffects().isEmpty)
  }

  /// The host repairs the size, which is the length of the tone too.
  @Test func aRepairedFramePlaysTheToneOfItsOwnValues() throws {
    let neverFailed = try Self.session(playing: .tone)
    try #require(neverFailed.setFloat(Self.shownSize, for: Self.sizeName))
    _ = try neverFailed.snapshot(timeSeconds: 1, wallClock: nil, isFrame: true)
    let expected = neverFailed.takeFrameEffects()
    try #require(expected.count == 1)

    let session = try Self.session(playing: .tone)
    try #require(session.setFloat(Self.refusedSize, for: Self.sizeName))
    #expect(throws: NativeSwiftCoreError.self) {
      try session.snapshot(timeSeconds: 1, wallClock: nil, isFrame: true)
    }
    try #require(session.setFloat(Self.shownSize, for: Self.sizeName))
    _ = try session.snapshot(timeSeconds: 1, wallClock: nil, isFrame: true)

    #expect(session.takeFrameEffects() == expected)
  }

  @Test func theFrameAfterAFailedOnePlaysItsOwnHaptic() throws {
    let session = try Self.session()
    try #require(session.setFloat(Self.refusedSize, for: Self.sizeName))
    #expect(throws: NativeSwiftCoreError.self) {
      try session.snapshot(timeSeconds: 0, wallClock: nil, isFrame: true)
    }
    try #require(session.setFloat(Self.shownSize, for: Self.sizeName))

    _ = try session.snapshot(timeSeconds: 1, wallClock: nil, isFrame: true)

    #expect(session.takeFrameEffects().count == 1)
  }
}
