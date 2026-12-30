import RcNativePlayerTestDocuments
import Testing

@testable @_spi(RemoteComposeController) import RcNativePlayerCore

/// The effects of a frame go with that frame: one that can't be shown leaves none behind.
@Suite struct FailedFrameEffectsTests {
  private static let sizeID = 40
  private static let sizeName = "size"
  private static let textID = 41
  private static let hapticType = 1
  /// A text of this size is refused.
  private static let refusedSize: Float = 0
  private static let shownSize: Float = 16

  /// A text whose size a host writes, and a haptic on every frame.
  private static func session() throws -> NativeSwiftDocumentSession {
    typealias Op = NativeSwiftWireOpcode
    let wire = NativeTestWire()
    wire.header(width: 100, height: 100)
    wire.u8(Op.dataFloat).int(sizeID).float(shownSize)
    wire.named(sizeID, NativeTestWire.NamedType.float, sizeName)
    wire.u8(Op.dataText).int(textID).utf8("A")
    wire.beginRoot()
    wire.textLayout(
      id: 10, reading: textID, color: NativeTestDocuments.opaqueBlack, sizeID: sizeID)
    wire.end()
    wire.u8(Op.hapticFeedback).int(hapticType)
    wire.end()
    return try NativeSwiftDocumentSession.open(data: wire.data)
  }

  @Test func anInputAfterAFailedFramePlaysNoHapticOfIt() throws {
    let session = try Self.session()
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

  @Test func theSameFrameBuiltAfterARepairPlaysItsHapticOnce() throws {
    let session = try Self.session()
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
