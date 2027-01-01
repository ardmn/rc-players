import Foundation
import Testing

@testable import RcNativePlayerCore

/// One thing that a write of a named float changes, and the times around that write.
struct FloatWriteUndoScenario: Sendable, CustomTestStringConvertible {
  /// Where a text stands that refuses the snapshot of the refused value.
  enum Limit: CaseIterable, Sendable {
    case none, beforeTheReaders, afterTheReaders
  }

  /// The wall clock that the player has when it resolves the refused write.
  enum ClockOfWrite: Sendable {
    case right, ahead, missing
  }

  private static let frameSeconds = 1.0 / 60
  /// From the instant of the write to long after every animation here has ended.
  private static let laterOffsets =
    [0, frameSeconds, 2 * frameSeconds] + stride(from: 0.1, through: 1.5, by: 0.1) + [5]
  private static let secondsToTheAcceptedWrite = 6.0

  let testDescription: String
  let reader: FloatWriteUndoDocument.Reader
  var history: [FloatWriteUndoStep] = [.frame(0), .frame(1)]
  var writeSeconds = 1.25
  var refused: Float = 40
  /// Not the value of the document, nor the refused one.
  var accepted: Float = 70
  /// The measured width when the refused value is laid out, and in the frames after it.
  var measuredWidthOfWrite: Float?
  var measuredWidthLater: Float?
  /// Whether the document moves after the write also for a twin that never saw it.
  var isMoving = false
  /// Whether a frame may come at the instant of the write.
  var hasAFrameAtTheWrite = true
  var clockOfWrite = ClockOfWrite.right
  /// What the host does once the frames after the write are over.
  var afterwards: [FloatWriteUndoStep] = []

  /// The frames after the write.
  var later: [FloatWriteUndoStep] {
    let offsets = hasAFrameAtTheWrite ? Self.laterOffsets : Array(Self.laterOffsets.dropFirst(3))
    return offsets.map { offset in
      let seconds = writeSeconds + offset
      return measuredWidthLater.map { .measuredFrame(width: $0, at: seconds) } ?? .frame(seconds)
    } + afterwards
  }

  /// A write the player accepts after those frames, and the frames after it.
  var acceptedWriteAndItsFrames: [FloatWriteUndoStep] {
    let seconds = writeSeconds + Self.secondsToTheAcceptedWrite
    return [.write(accepted, at: seconds)]
      + Self.laterOffsets.map { .frame(seconds + $0) }
  }

  func document(limit: Limit) -> Data {
    FloatWriteUndoDocument(reader: reader, refused: refused, limit: limit).encoded
  }
}

extension FloatWriteUndoScenario {
  /// A quarter of the way through a tween of a second at the write, and while the spring moves.
  private static let inFlight: [FloatWriteUndoStep] = [
    .frame(0), .write(100, at: 1), .frame(1.1), .frame(1.2),
  ]
  /// Its integer view is visible, though it is not the value the document opens with.
  private static let visibleAgain = Float(NativeSwiftVisibility.visible) + 0.5
  private static let invisible = Float(NativeSwiftVisibility.invisible)
  private static let gone = Float(NativeSwiftVisibility.gone)

  static let values: [FloatWriteUndoScenario] = [
    .init(testDescription: "the float itself", reader: .float),
    .init(testDescription: "its integer view", reader: .integerView, refused: 1, accepted: 2),
    .init(testDescription: "a float expression", reader: .floatExpression),
    .init(testDescription: "an integer expression", reader: .integerExpression),
    .init(testDescription: "a text", reader: .text),
    .init(
      testDescription: "a text the host overrides", reader: .text,
      history: [.frame(0), .overrideText("host"), .frame(1)],
      afterwards: [.clearText, .frame(6.5)]),
    .init(testDescription: "a colour expression", reader: .color, refused: 0.5, accepted: 0.75),
    .init(
      testDescription: "a system id", reader: .systemClock, refused: 40, accepted: 70,
      isMoving: true),
    .init(testDescription: "a float written twice", reader: .writtenTwice(.float)),
    .init(testDescription: "an integer written twice", reader: .writtenTwice(.integer)),
    .init(testDescription: "a text written twice", reader: .writtenTwice(.text)),
    .init(
      testDescription: "a colour written twice", reader: .writtenTwice(.color), refused: 0.5,
      accepted: 0.75),
    .init(testDescription: "a text found only for the refused value", reader: .foundText),
    .init(testDescription: "a time attribute", reader: .timeAttribute, isMoving: true),
  ]

  static let animations: [FloatWriteUndoScenario] = [
    .init(testDescription: "a tween that starts", reader: .tween),
    .init(testDescription: "a spring that starts", reader: .spring),
    .init(testDescription: "a tween in flight", reader: .tween, history: inFlight, isMoving: true),
    .init(
      testDescription: "a spring in flight", reader: .spring, history: inFlight, isMoving: true),
    .init(testDescription: "a tween that never ran", reader: .tween, history: []),
    .init(testDescription: "a spring that never ran", reader: .spring, history: []),
  ]

  static let visibilities: [FloatWriteUndoScenario] = [
    .init(
      testDescription: "a visibility without a spec", reader: .visibility(.none),
      refused: invisible, accepted: gone),
    .init(
      testDescription: "a visibility with a fade", reader: .visibility(.fade),
      refused: invisible, accepted: gone),
    .init(
      testDescription: "a visibility with a custom animation", reader: .visibility(.custom),
      refused: gone, accepted: invisible),
    .init(
      testDescription: "a visibility with a fade of no time", reader: .visibility(.instantFade),
      refused: invisible, accepted: gone),
    .init(
      testDescription: "a visibility with a custom animation of no time",
      reader: .visibility(.instantCustom), refused: gone, accepted: invisible),
    .init(
      testDescription: "a visibility transition in flight", reader: .visibility(.custom),
      history: [.frame(0), .write(gone, at: 1), .frame(1.1)], writeSeconds: 1.15,
      refused: visibleAgain, accepted: invisible, isMoving: true),
    .init(
      testDescription: "a reported fade in flight", reader: .visibility(.fade),
      history: [.frame(0), .write(invisible, at: 1), .frame(1.1)], writeSeconds: 1.15,
      refused: visibleAgain, accepted: gone, isMoving: true),
  ]

  static let layouts: [FloatWriteUndoScenario] = [
    .init(testDescription: "a scroll position", reader: .scroll),
    .init(
      testDescription: "a scroll that settles", reader: .scroll,
      history: [.frame(0), .frame(1), .releaseScroll(from: 140, at: 1.1), .frame(1.15)],
      isMoving: true),
    .init(
      testDescription: "a measured width", reader: .measuredWidth,
      history: [.measuredFrame(width: 30, at: 0), .measuredFrame(width: 30, at: 1)],
      measuredWidthOfWrite: 60, measuredWidthLater: 30),
    .init(
      testDescription: "a measured scroll", reader: .scrollMaximum,
      history: [.measuredFrame(width: 300, at: 0), .measuredFrame(width: 300, at: 1)],
      measuredWidthOfWrite: 600),
    .init(
      testDescription: "the first instant shown", reader: .marquee, history: [],
      isMoving: true, hasAFrameAtTheWrite: false),
    .init(
      testDescription: "the instant of the load", reader: .secondsFromLoad, history: [],
      isMoving: true, hasAFrameAtTheWrite: false),
  ]

  /// The document itself writes a clock, which something before it reads.
  static let claimedClocks: [FloatWriteUndoScenario] =
    [
      ("seconds", NativeSwiftSystemVariables.continuousSeconds),
      ("animation time", NativeSwiftSystemVariables.animationTime),
      ("wall seconds", NativeSwiftSystemVariables.timeInSeconds),
    ].map { name, clockID in
      .init(
        testDescription: "the document's own \(name)", reader: .claimedClock(clockID), history: [])
    }

  static let all = values + animations + visibilities + layouts + claimedClocks
}
