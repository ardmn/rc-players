import Foundation
import Testing

@testable import RcNativePlayerCore

/// `modifier_marquee_ticker`: a 240-wide text carrying MODIFIER_MARQUEE at 60 dp/s with a 500 ms
/// delay, whose Ahem line and 32 spacing overrun the box by 240.
enum MarqueeTickerDocument {
  /// The velocity the document writes, the modifier's last word.
  static let velocity: Float = 60
  /// How far the content and its spacing overrun the component.
  static let overflow: Float = 240

  /// The corpus's `scroll_x` for the ticker at 60 dp/s, by frame at 60 frames per second from one
  /// second after the first paint.
  static let capturedOffsets: [(frame: Double, offset: Float)] = [
    (0, 0), (30, -120), (60, -204.85), (90, -240), (150, -120), (210, 0), (240, -35.15),
  ]
  static let framesPerSecond = 60.0
  static let firstCaptureSinceFirstPaint = 1.0

  static var encodedBytes: Data {
    get throws {
      try #require(Data(base64Encoded: base64))
    }
  }

  /// The ticker's marquee with its velocity word replaced by `replacement`.
  static func marquee(velocity replacement: Float) throws -> NativeSwiftMarqueeSnapshot {
    var bytes = [UInt8](try encodedBytes)
    let velocityWord = withUnsafeBytes(of: velocity.bitPattern.bigEndian, Array.init)
    let velocityAt = try #require(
      (0...(bytes.count - velocityWord.count)).last {
        Array(bytes[$0..<$0 + velocityWord.count]) == velocityWord
      })
    bytes.replaceSubrange(
      velocityAt..<velocityAt + velocityWord.count,
      with: withUnsafeBytes(of: replacement.bitPattern.bigEndian, Array.init))
    let root = try NativeSwiftDocumentSession.open(data: Data(bytes)).snapshot().root
    return try #require(firstMarquee(in: root))
  }

  private static func firstMarquee(in node: NativeSwiftNodeSnapshot) -> NativeSwiftMarqueeSnapshot?
  {
    node.marquee ?? node.children.lazy.compactMap(firstMarquee(in:)).first
  }

  /// The `.rc` bytes of the conformance corpus document `modifier_marquee_ticker`, base64-encoded:
  /// the same document `NativeSwiftCoreTests.marqueeModifierFollowsTheFirstPaintClock` plays.
  private static let base64 =
    "AASMAAEAAAABAAAAAAAAAAQABQAEAAABLAAGAAQAAABkDAkAGwAAABdtb2RpZmllcl9tYXJxdWVlX3RpY2tlcgAOAA"
    + "QAAAIByP////7L/////f////8AAAABAAAABAAAAAAQAAAAAT+AAABDAAAAAT+AAAA3AAAAAAAAAAAAAAAAAAAAAD3w"
    + "8PE+JKSlPmzs7T+AAAAAAAAAyf////xmAAAAKgAAABxSZW1vdGVDb21wb3NlIE1hcnF1ZWUgVGlja2Vy7wAAACoABQ"
    + "H////7BUGAAAAJAAAABQoAAAACCwAAAAEQAAAAAENwAABDAAAAAEIgAAA3AAAAAAAAAAAAAAAAAAAAAD8Tk5Q/RcXG"
    + "P339/j+AAAAAAAAA5P////8AAAAAAAAAAEP6AABCAAAAQnAAAMn////61tbW1tY="
}

/// AndroidX's View player divides by the signed velocity, but its phase only feeds an even cosine,
/// so -v sweeps as v (`MarqueeModifierOperation.java:180-184`). Here NaN, an infinity or 0 hold
/// the content still; AndroidX draws a NaN offset for the first two.
@Suite struct NativeSwiftMarqueeVelocityTests {
  /// Half a point: the corpus records two decimals of a float timeline.
  static let tolerance: Float = 0.5

  @Test func aNegativeVelocitySweepsAsItsMagnitude() throws {
    let reversed = try MarqueeTickerDocument.marquee(velocity: -MarqueeTickerDocument.velocity)

    for (frame, offset) in MarqueeTickerDocument.capturedOffsets {
      let actual = reversed.offset(
        overflowDistance: MarqueeTickerDocument.overflow, density: 1,
        elapsedSeconds: MarqueeTickerDocument.firstCaptureSinceFirstPaint + frame
          / MarqueeTickerDocument.framesPerSecond)
      #expect(abs(actual - offset) < Self.tolerance, "frame \(frame): \(actual), not \(offset)")
    }
    #expect(reversed.moves(overflowDistance: MarqueeTickerDocument.overflow, density: 1))
  }

  @Test(arguments: [Float(0), .nan, .infinity, -.infinity])
  func aVelocityThatCannotSweepHoldsStill(velocity: Float) throws {
    let held = try MarqueeTickerDocument.marquee(velocity: velocity)

    for (frame, _) in MarqueeTickerDocument.capturedOffsets {
      let offset = held.offset(
        overflowDistance: MarqueeTickerDocument.overflow, density: 1,
        elapsedSeconds: MarqueeTickerDocument.firstCaptureSinceFirstPaint + frame
          / MarqueeTickerDocument.framesPerSecond)
      #expect(offset == 0, "frame \(frame)")
    }
    #expect(!held.moves(overflowDistance: MarqueeTickerDocument.overflow, density: 1))
  }

  @Test func contentThatFitsDoesNotMove() throws {
    let ticker = try MarqueeTickerDocument.marquee(velocity: MarqueeTickerDocument.velocity)

    #expect(!ticker.moves(overflowDistance: 0, density: 1))
  }

  @Test func aVelocityTooSmallForAFiniteSweepDoesNotMove() throws {
    let crawl = try MarqueeTickerDocument.marquee(velocity: .leastNonzeroMagnitude)

    #expect(!crawl.moves(overflowDistance: MarqueeTickerDocument.overflow, density: 1))
  }
}
