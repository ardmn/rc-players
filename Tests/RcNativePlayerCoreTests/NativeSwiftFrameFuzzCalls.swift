import Foundation

@testable @_spi(Conformance) @_spi(LayoutAnimation) import RcNativePlayerCore

/// One host call of a fuzz sequence. A call names no absolute state, so any subsequence of a
/// sequence is a sequence too: the shrinker drops calls freely.
enum FrameFuzzCall: Hashable, Sendable, CustomStringConvertible {
  /// A frame `millis` after the host's clock, which moves there, with the box `boxWidth` wide.
  case frame(millis: Int, boxWidth: Float)
  /// A request at the host's clock, the wall clock moved by `wallJumpMillis`.
  case sameInstant(wallJumpMillis: Int, boxWidth: Float)
  /// A request the label refuses (`FrameFuzzRecipe.refusingFontSizeWords`); the clock stays.
  case refused
  case paint(boxWidth: Float)
  case setFloat(Float)
  case setInteger(Int)
  case setText(String)
  /// The host writes each register the value it holds now.
  case rewriteFloat, rewriteInteger, rewriteText
  case setShown(Int)
  case tap
  case releaseScroll(velocityY: Float)
  case visibilityAnimations(Bool)
  case probe
  case theme(Int)
  /// The host density, with font scale 1; a density that is not positive goes with font scale 0,
  /// and the session ignores both.
  case density(Float)
  case firstPaint(millis: Int)
  /// The host clears its float, which takes the document's value again.
  case clearFloat
  /// An event of the type `FrameFuzzRecipe.event`'s handler takes, with `payload` as its data.
  case event(payload: Float)
  case particleQuery

  var description: String {
    switch self {
    case .frame(let millis, let width): "frame(+\(millis)ms, box \(width))"
    case .sameInstant(let jump, let width): "sameInstant(wall +\(jump)ms, box \(width))"
    case .refused: "refused"
    case .paint(let width): "paint(box \(width))"
    case .setFloat(let writtenFloat): "setFloat(\(writtenFloat))"
    case .setInteger(let writtenInteger): "setInteger(\(writtenInteger))"
    case .setText(let writtenText): "setText(\"\(writtenText)\")"
    case .rewriteFloat: "rewriteFloat"
    case .rewriteInteger: "rewriteInteger"
    case .rewriteText: "rewriteText"
    case .setShown(let shown): "setShown(\(shown))"
    case .tap: "tap"
    case .releaseScroll(let velocity): "releaseScroll(vy \(velocity))"
    case .visibilityAnimations(let enabled): "visibilityAnimations(\(enabled))"
    case .probe: "probe"
    case .theme(let theme): "theme(\(theme))"
    case .density(let density): "density(\(density))"
    case .firstPaint(let millis): "firstPaint(\(millis)ms)"
    case .clearFloat: "clearFloat"
    case .event(let payload): "event(\(payload))"
    case .particleQuery: "particleQuery"
    }
  }

  var isPaint: Bool { if case .paint = self { true } else { false } }
  var isRefused: Bool { self == .refused }

  /// The host register the call writes a value of its own to; nil for a call that writes none or
  /// writes back the register's value.
  var registerWrittenWithAValue: String? {
    switch self {
    case .setFloat: "float"
    case .setInteger: "integer"
    case .setText: "text"
    case .setShown: "shown"
    case .theme: "theme"
    case .density(let density): density > 0 ? "density" : nil
    case .firstPaint: "firstPaint"
    default: nil
    }
  }

  /// The host register the call writes; nil for a call that writes none.
  var writtenRegister: String? {
    switch self {
    case .clearFloat: "float"
    case .theme: "theme"
    case .density: "density"
    case .firstPaint: "firstPaint"
    case .setFloat, .rewriteFloat: "float"
    case .setInteger, .rewriteInteger: "integer"
    case .setText, .rewriteText: "text"
    case .setShown: "shown"
    default: nil
    }
  }

  // MARK: Generation

  static let frameMillis = [16, 100, 500]
  static let frameBoxWidths: [Float] = [40, 60]
  static let paintBoxWidths: [Float] = [40, 50, 60, 80]
  /// Wall-clock jumps at one instant: none, a fresh clock a few ms on (UIKit), one second (a new
  /// `second` field) and one minute (the same `second` field).
  static let wallJumps = [0, 7, 1_000, 60_000]
  static let hostFloats: [Float] = [3, 7, 11]
  static let hostIntegers = [3, 7]
  static let hostTexts = ["ab", "abc", "e\u{301}"]
  static let flingVelocities: [Float] = [2000, -2000]
  static let themes = [NativeSwiftTheme.unspecified, NativeSwiftTheme.dark, NativeSwiftTheme.light]
  /// Densities: the one a session opens with, another, and one the session refuses.
  static let densities: [Float] = [1, 2, 0]
  /// First-paint times: the first frame's instant, and a later one.
  static let firstPaintMillis = [0, 500]
  /// Event payloads: two, so a repeated event writes an equal or a new value.
  static let eventPayloads: [Float] = [0, 5]
  static let longestSequence = 30

  /// A sequence for `recipe` drawn from `random`: it opens with a frame, as every host does.
  static func randomSequence(
    for recipe: FrameFuzzRecipe, using random: inout SplitMix64
  ) -> [FrameFuzzCall] {
    let count = Int.random(in: 4...longestSequence, using: &random)
    var calls: [FrameFuzzCall] = [.frame(millis: 0, boxWidth: frameBoxWidths[0])]
    while calls.count < count {
      calls.append(randomCall(for: recipe, using: &random))
    }
    return calls
  }

  private static func pick<T>(_ values: [T], _ random: inout SplitMix64) -> T {
    values[Int.random(in: 0..<values.count, using: &random)]
  }

  private static func randomCall(
    for recipe: FrameFuzzRecipe, using random: inout SplitMix64
  ) -> FrameFuzzCall {
    var choices: [FrameFuzzCall] = [
      .frame(millis: pick(frameMillis, &random), boxWidth: pick(frameBoxWidths, &random)),
      .frame(millis: pick(frameMillis, &random), boxWidth: pick(frameBoxWidths, &random)),
      .sameInstant(
        wallJumpMillis: pick(wallJumps, &random), boxWidth: pick(frameBoxWidths, &random)),
      .sameInstant(
        wallJumpMillis: pick(wallJumps, &random), boxWidth: pick(frameBoxWidths, &random)),
      .refused,
      .paint(boxWidth: pick(paintBoxWidths, &random)),
      .paint(boxWidth: pick(paintBoxWidths, &random)),
      .setFloat(pick(hostFloats, &random)), .setInteger(pick(hostIntegers, &random)),
      .setText(pick(hostTexts, &random)),
      pick([FrameFuzzCall.rewriteFloat, .rewriteInteger, .rewriteText], &random),
      .probe, .visibilityAnimations(Bool.random(using: &random)),
      .theme(pick(themes, &random)), .density(pick(densities, &random)),
      .firstPaint(millis: pick(firstPaintMillis, &random)), .clearFloat,
      .event(payload: pick(eventPayloads, &random)), .particleQuery,
    ]
    if recipe.click { choices.append(.tap) }
    if recipe.visibility {
      choices.append(
        .setShown(pick([NativeSwiftVisibility.visible, NativeSwiftVisibility.gone], &random)))
    }
    if recipe.scroll { choices.append(.releaseScroll(velocityY: pick(flingVelocities, &random))) }
    return pick(choices, &random)
  }
}

/// What a call showed the host, compared between a sequence and its twins.
struct FrameFuzzOutput: Equatable, CustomStringConvertible {
  /// The call's own result: a snapshot's tree, a paint's commands, a write's acceptance.
  let result: String
  /// The effects drained right after the call.
  let effects: [NativeSwiftEvent]
  /// Every value the session holds after the call.
  let values: String

  var description: String { "result \(result) effects \(effects) values \(values)" }
}

/// The host side of a sequence: its clocks and the host-written values, as a host keeps them.
struct FrameFuzzHost {
  typealias IDs = FrameFuzzIDs

  /// The wall clock at instant 0, on a whole minute, so `second` is the seconds since it.
  static let wallClockAtZeroMillis: Int64 = 1_700_000_040_000
  static let millisPerSecond = 1000.0

  var clockMillis = 0
  var hostFloat = IDs.hostFloatAtLoad
  var hostInteger = IDs.hostIntegerAtLoad
  var hostText = IDs.hostTextAtLoad
  var shown = NativeSwiftVisibility.visible
  var visibilityAnimationsEnabled = true
  var theme = NativeSwiftTheme.unspecified
  var density: Float = 1
  /// The first-paint time; the first frame, at instant 0, latches it.
  var firstPaintMillis = 0
  /// The registers a write has taken from the document: written once, they are the host's.
  var hostOwnedRegisters: Set<String> = []

  /// What the host's writes left in the registers, with which of them it owns: two hosts with
  /// equal registers show the same, whatever they wrote to get there.
  var registers: String {
    let text = hostText.utf16.map(String.init).joined(separator: ",")
    // No fuzz document has a marquee, the only reader of the first-paint time.
    let settings = "\(theme) \(density)"
    return
      "\(hostFloat.bitPattern) \(hostInteger) \(text) \(shown) \(hostOwnedRegisters.sorted()) \(settings)"
  }

  var seconds: TimeInterval { Double(clockMillis) / Self.millisPerSecond }

  func wallClock(jumpMillis: Int = 0) -> NativeSwiftWallClock {
    NativeSwiftWallClock(
      epochMillis: Self.wallClockAtZeroMillis + Int64(clockMillis) + Int64(jumpMillis))
  }

  /// The wall clock's `second` field, the only one a fuzz document reads.
  static func secondField(_ wallClock: NativeSwiftWallClock) -> Int64 {
    let secondsPerMinute: Int64 = 60
    return (wallClock.epochMillis / Int64(millisPerSecond)) % secondsPerMinute
  }
}

/// A stable spelling of values, NaN and float bits included, for comparing two sessions.
enum FrameFuzzDigest {
  static func of(_ values: NativeSwiftProbeValues) -> String {
    let floats = values.floats.sorted { $0.key < $1.key }.map { "\($0.key):\($0.value.bitPattern)" }
    let integers = values.integers.sorted { $0.key < $1.key }.map { "\($0.key):\($0.value)" }
    let texts = values.texts.sorted { $0.key < $1.key }.map { "\($0.key):\($0.value)" }
    let colors = values.colors.sorted { $0.key < $1.key }.map { "\($0.key):\($0.value)" }
    return [floats, integers, texts, colors].map { $0.joined(separator: ",") }
      .joined(separator: "|")
  }

  /// The rect right edges the canvas and its content draw in `snapshot`, in draw order.
  static func canvasRects(_ snapshot: NativeSwiftDocumentSnapshot) -> [Float] {
    SizeAnimationPaintSpec.rectRightEdges(canvasCommands(snapshot))
  }

  /// What the canvas and its content draw in `snapshot`.
  static func canvasCommands(
    _ snapshot: NativeSwiftDocumentSnapshot
  ) -> [NativeSwiftDrawCommandSnapshot] {
    SizeAnimationPaintSpec.node(SizeAnimationPaintSpec.canvasID, in: snapshot.root).map(
      NativeSwiftCanvasAndroidXDifferentialTests.subtreeCommands) ?? []
  }
}
