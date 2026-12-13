// Copyright (C) 2023 The Android Open Source Project. Licensed under the Apache License, Version 2.0.
// Ported from AndroidX TouchExpression (androidx-main 66ea9cc404a4) so a paged scroll comes to rest
// where and when the reference player's does: <https://android.googlesource.com/platform/frameworks/support/+/66ea9cc404a424fed77dbc050d7e6d3143ec8a6f/compose/remote/remote-core/src/main/java/androidx/compose/remote/core/operations/TouchExpression.java>.

import Foundation

/// AndroidX `TouchExpression`'s stop modes (`STOP_*`): how a value settles when the touch ends.
public enum NativeSwiftTouchStopMode {
  public static let gently = 0
  public static let instantly = 1
  public static let ends = 2
  public static let notchesEven = 3
  public static let notchesPercents = 4
  public static let notchesAbsolute = 5
  public static let absolutePosition = 6
  public static let notchesSingleEven = 7
}

/// The length header of a `TouchExpression` array (`TouchExpression.read`).
enum NativeSwiftTouchExpressionHeader {
  static let lengthMask = 0xffff
  /// The stops header's high half carries the stop mode.
  static let stopModeShift = 16
  /// This reader's own cap, so a malformed length cannot read the rest of the document.
  static let maximumArrayLength = 4096

  static func stopMode(ofStopsHeader header: Int) -> Int {
    Int(Int32(truncatingIfNeeded: header)) >> stopModeShift
  }
}

/// The touch expression that drags a scroll: what a release needs to settle the scroll on a stop.
/// Its float words are unresolved: each is a constant or a NaN naming the variable it reads.
struct NativeSwiftScrollTouchExpression: Sendable, Equatable {
  /// The float the expression writes: the scroll's position (`mId`).
  let positionID: Int
  /// A ``NativeSwiftTouchStopMode`` (`mStopMode`).
  let stopMode: Int
  /// Maps the touch point to the position (`mSrcExp`).
  let unresolvedExpression: [UInt32]
  /// The position's range (`mMin`, `mMax`).
  let unresolvedMinimum: UInt32
  let unresolvedMaximum: UInt32
  /// For even notches: the count and an optional notch maximum (`mStopSpec`).
  let unresolvedStopSpec: [UInt32]
  let limits: NativeSwiftSettleLimits

  /// A minimum naming this variable puts the expression in wrap mode (TouchExpression.java:160).
  private static let wrapModeMinimumID = 0
  /// Where an even-notch spec carries its notch maximum (TouchExpression.java:289).
  private static let notchMaximumIndex = 1

  /// Whether a release settles here: even notches, outside the wrap mode no scroll uses.
  var settlesOnEvenNotches: Bool {
    stopMode == NativeSwiftTouchStopMode.notchesEven
      && NativeSwiftFloatExpression.referenceID(unresolvedMinimum) != Self.wrapModeMinimumID
  }

  /// The settle a release starts (`TouchExpression.touchUp`), resolved against the frame's
  /// `values`; nil when it does not settle or its slope is not a finite number.
  func settle(
    releasedWith sample: NativeSwiftPointerSample, values: [Int: Float], at time: TimeInterval
  ) -> NativeSwiftScrollSettle? {
    guard settlesOnEvenNotches else { return nil }

    func resolve(_ unresolved: UInt32) -> Float {
      NativeSwiftFloatExpression.resolve(unresolved, values: values)
    }
    let position = values[positionID] ?? 0
    let range = NativeSwiftScrollSettle.PositionRange(
      unresolvedMinimum: unresolvedMinimum, unresolvedMaximum: unresolvedMaximum,
      minimumAtRelease: resolve(unresolvedMinimum), maximumAtRelease: resolve(unresolvedMaximum))
    let stopSpec = unresolvedStopSpec.map(resolve)
    let notchMaximum =
      stopSpec.count > Self.notchMaximumIndex
      ? stopSpec[Self.notchMaximumIndex] : range.maximumAtRelease
    // A position, slope or stop that is not a finite number is refused, where AndroidX eases to a
    // NaN; `evaluate` reports a non-finite position as an error, hence `try?`.
    guard position.isFinite,
      let slope = try? releaseSlope(for: sample, values: values), slope.isFinite,
      let notchCount = stopSpec.first,
      let destination = NativeSwiftEvenNotches.stopPosition(
        from: position, slope: slope, minimum: range.minimumAtRelease,
        maximum: range.maximumAtRelease, count: notchCount, notchMaximum: notchMaximum),
      destination.isFinite
    else { return nil }

    return NativeSwiftScrollSettle(
      easing: NativeSwiftVelocityEasing(
        from: position, to: destination, velocity: slope, limits: limits),
      touchUpTime: time, range: range)
  }

  /// How fast the position moves with the finger at release (`touchUp`'s slope): the expression
  /// at the release point and one step on. Copies `values` twice, once per gesture.
  private func releaseSlope(for sample: NativeSwiftPointerSample, values: [Int: Float]) throws
    -> Float
  {
    let slopeInterval = NativeSwiftScrollSettle.slopeIntervalSeconds
    func positionWithFinger(atX x: Float, y: Float) throws -> Float {
      var fingerValues = values
      fingerValues[NativeSwiftSystemVariables.touchX] = x
      fingerValues[NativeSwiftSystemVariables.touchY] = y
      return try NativeSwiftFloatExpression.evaluate(
        unresolvedExpression, values: fingerValues, opcode: NativeSwiftWireOpcode.touchExpression,
        offset: 0)
    }
    let atRelease = try positionWithFinger(atX: sample.x, y: sample.y)
    let moved = try positionWithFinger(
      atX: sample.x + sample.velocityX * slopeInterval,
      y: sample.y + sample.velocityY * slopeInterval)
    return (moved - atRelease) / slopeInterval
  }

  /// Reads a `TouchExpression` operation past its opcode (`TouchExpression.read`). Its words are
  /// kept only when `keepingWords`, since only a scroll's expression is used.
  static func read(from input: inout WireReader, keepingWords: Bool) throws
    -> NativeSwiftScrollTouchExpression
  {
    let positionID = try input.int("touch expression id")
    _ = try input.word("touch expression start value")
    let unresolvedMinimum = try input.word("touch expression minimum")
    let unresolvedMaximum = try input.word("touch expression maximum")
    _ = try input.word("touch expression velocity id")
    _ = try input.int("touch expression effects")
    func lengthPrefixedWords(named arrayName: String, masked: Bool) throws
      -> (header: Int, words: [UInt32])
    {
      let header = try input.int("touch expression \(arrayName) length")
      let length = masked ? header & NativeSwiftTouchExpressionHeader.lengthMask : header
      guard length >= 0 else { throw input.malformed("Touch expression \(arrayName) is negative") }
      guard length <= NativeSwiftTouchExpressionHeader.maximumArrayLength else {
        throw input.malformed("Touch expression \(arrayName) is too long")
      }

      var words: [UInt32] = []
      for _ in 0..<length {
        let arrayWord = try input.word("touch expression \(arrayName) value")
        if keepingWords { words.append(arrayWord) }
      }
      return (header, words)
    }
    // AndroidX masks the expression's and the stops' length headers, not the easing spec's.
    let expression = try lengthPrefixedWords(named: "expression", masked: true)
    let stops = try lengthPrefixedWords(named: "stops", masked: true)
    let easingSpec = try lengthPrefixedWords(named: "easing", masked: false)
    return NativeSwiftScrollTouchExpression(
      positionID: positionID,
      stopMode: NativeSwiftTouchExpressionHeader.stopMode(ofStopsHeader: stops.header),
      unresolvedExpression: expression.words, unresolvedMinimum: unresolvedMinimum,
      unresolvedMaximum: unresolvedMaximum, unresolvedStopSpec: stops.words,
      limits: NativeSwiftSettleLimits(easingSpec: easingSpec.words))
  }
}

/// The scrolls settling after a release, by position variable: each `TouchExpression` keeps its
/// own `mEasingToStop`.
struct NativeSwiftSettlingScrolls: Sendable, Equatable {
  private var settlesByPositionID: [Int: NativeSwiftScrollSettle] = [:]
  /// The last `advance`'s positions, kept so each frame refills the same storage.
  private var advancedPositions: [Int: Float] = [:]

  var isSettling: Bool { !settlesByPositionID.isEmpty }

  /// Equal when the same settles run; the positions cache is storage, not state.
  static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.settlesByPositionID == rhs.settlesByPositionID
  }

  mutating func start(settle: NativeSwiftScrollSettle, of positionID: Int) {
    settlesByPositionID[positionID] = settle
  }

  /// Ends a settle because another writer set the position (`apply` adopting an override).
  mutating func end(of positionID: Int) {
    settlesByPositionID[positionID] = nil
  }

  /// The settle of `positionID`, nil when it is not settling; setting nil ends it.
  subscript(positionID: Int) -> NativeSwiftScrollSettle? {
    get { settlesByPositionID[positionID] }
    set { settlesByPositionID[positionID] = newValue }
  }

  /// Ends the settle of `positionID` (`touchDown`) and returns its position at `time`, or nil when
  /// it was not settling.
  mutating func catchSettle(
    of positionID: Int, at time: TimeInterval, resolveRangeBound: (UInt32) -> Float?
  ) -> Float? {
    settlesByPositionID.removeValue(forKey: positionID)?.position(
      at: time, resolveRangeBound: resolveRangeBound)
  }

  /// Each settling position at `time`, ending the settles that are over. O(settles), a handful;
  /// it allocates only on the frame after the caller kept the positions or copied the session.
  mutating func advance(to time: TimeInterval, resolveRangeBound: (UInt32) -> Float?)
    -> [Int: Float]
  {
    advancedPositions.removeAll(keepingCapacity: true)
    var anySettleFinished = false
    for (positionID, settle) in settlesByPositionID {
      advancedPositions[positionID] = settle.position(
        at: time, resolveRangeBound: resolveRangeBound)
      anySettleFinished = anySettleFinished || settle.isFinished(at: time)
    }
    // Only the frame a settle ends on rebuilds the table.
    if anySettleFinished {
      settlesByPositionID = settlesByPositionID.filter { !$0.value.isFinished(at: time) }
    }
    return advancedPositions
  }
}

/// The limits `TouchExpression` hands `VelocityEasing`: a time scale and the largest acceleration
/// and velocity (`mMaxTime`, `mMaxAcceleration`, `mMaxVelocity`).
struct NativeSwiftSettleLimits: Sendable, Equatable {
  let maximumTime: Float
  let maximumAcceleration: Float
  let maximumVelocity: Float

  /// `TouchExpression`'s defaults (TouchExpression.java:80-82).
  static let touchExpressionDefaults = NativeSwiftSettleLimits(
    maximumTime: 1, maximumAcceleration: 5, maximumVelocity: 7)
  /// The longest settle `touchUp` asks for, in seconds (TouchExpression.java:571).
  static let longestSettleSeconds: Float = 2
  /// `touchUp` times a distance as if covered at this many times `mMaxVelocity` per `mMaxTime`
  /// (TouchExpression.java:571).
  private static let touchUpVelocityMultiple: Float = 2

  /// How long `touchUp` lets the settle over `distance` take, in seconds. A NaN (a NaN limit, or
  /// `∞/∞`) stays NaN, as Java's `Math.min` passes it on where Swift's `min` would drop it.
  func touchUpTimeLimit(forDistance distance: Float) -> Float {
    let timeAtTheseRates =
      maximumTime * abs(distance) / (Self.touchUpVelocityMultiple * maximumVelocity)
    return timeAtTheseRates.isNaN
      ? timeAtTheseRates : min(Self.longestSettleSeconds, timeAtTheseRates)
  }
}

extension NativeSwiftSettleLimits {
  /// Where an easing spec keeps its tag and limits (TouchExpression.java:168-172).
  private enum EasingSpecIndex {
    static let tag = 0
    static let maximumTime = 1
    static let maximumAcceleration = 2
    static let maximumVelocity = 3
  }
  /// The tag that marks an easing spec as carrying limits (TouchExpression.java:169).
  private static let limitsTag: UInt32 = 0

  /// The limits a tagged easing spec carries, taken as they are, as AndroidX takes them; else the
  /// defaults. ``NativeSwiftVelocityEasing`` handles limits that give no finite curve.
  init(easingSpec: [UInt32]) {
    self = Self.limits(inEasingSpec: easingSpec) ?? .touchExpressionDefaults
  }

  private static func limits(inEasingSpec easingSpec: [UInt32]) -> NativeSwiftSettleLimits? {
    guard easingSpec.count > EasingSpecIndex.maximumVelocity,
      easingSpec[EasingSpecIndex.tag] == limitsTag
    else { return nil }

    func limit(at index: Int) -> Float { Float(bitPattern: easingSpec[index]) }
    return NativeSwiftSettleLimits(
      maximumTime: limit(at: EasingSpecIndex.maximumTime),
      maximumAcceleration: limit(at: EasingSpecIndex.maximumAcceleration),
      maximumVelocity: limit(at: EasingSpecIndex.maximumVelocity))
  }
}

/// Where a release comes to rest on even notches: `TouchExpression.getStopPosition`
/// (<https://android.googlesource.com/platform/frameworks/support/+/66ea9cc404a424fed77dbc050d7e6d3143ec8a6f/compose/remote/remote-core/src/main/java/androidx/compose/remote/core/operations/TouchExpression.java#270>).
enum NativeSwiftEvenNotches {
  /// The share of the slope a fling carries the position on before it snaps (TouchExpression.java:271).
  private static let flingCarryShare: Float = 0.5
  /// `(int) (0.5f + offset / step)`: truncating after this bias rounds to the nearest notch
  /// (TouchExpression.java:291).
  private static let nearestNotchBias: Float = 0.5

  /// The fling's aim rounded to the nearest of `count` steps over `[minimum, notchMaximum]`, inside
  /// the range; nil for a count that truncates to zero, where AndroidX divides by zero.
  static func stopPosition(
    from position: Float, slope: Float, minimum: Float, maximum: Float, count: Float,
    notchMaximum: Float
  ) -> Float? {
    let wholeCount = Float(nativeSwiftIntegerView(count))
    guard wholeCount != 0 else { return nil }

    // Clamped to the maximum first, as `getStopPosition` clamps: a minimum above it wins.
    let aim = position + slope * flingCarryShare
    let target = max(min(aim, maximum), minimum)
    let step = (notchMaximum - minimum) / wholeCount
    let stepsToTarget = (target - minimum) / step
    let notchIndex = Float(nativeSwiftIntegerView(nearestNotchBias + stepsToTarget))
    let notch = minimum + step * notchIndex
    return max(min(notch, maximum), minimum)
  }
}

/// One scroll settling after its release: `TouchExpression`'s `mEasyTouch` while `mEasingToStop`.
struct NativeSwiftScrollSettle: Sendable, Equatable {
  /// The step `touchUp` measures the release's slope over, in seconds (TouchExpression.java:536).
  static let slopeIntervalSeconds: Float = 0.0001

  /// The range `apply` holds the position in (`mOutMin`, `mOutMax`).
  struct PositionRange: Sendable, Equatable {
    let unresolvedMinimum: UInt32
    let unresolvedMaximum: UInt32
    /// The range at the release, for a bound only a frame computes.
    let minimumAtRelease: Float
    let maximumAtRelease: Float
  }

  let easing: NativeSwiftVelocityEasing
  /// When the finger let go, on the session's frame clock (`mTouchUpTime`).
  let touchUpTime: TimeInterval
  let range: PositionRange

  /// The position at `time`, held inside `[minimum, maximum]` as `apply` holds it.
  func position(at time: TimeInterval, minimum: Float, maximum: Float) -> Float {
    min(max(easing.position(at: elapsed(at: time)), minimum), maximum)
  }

  /// The position at `time`, inside the range as `resolveRangeBound` reads it now; a bound it
  /// cannot read keeps its value at the release.
  func position(at time: TimeInterval, resolveRangeBound: (UInt32) -> Float?) -> Float {
    position(
      at: time,
      minimum: resolveRangeBound(range.unresolvedMinimum) ?? range.minimumAtRelease,
      maximum: resolveRangeBound(range.unresolvedMaximum) ?? range.maximumAtRelease)
  }

  /// Whether the frame at `time` is past the curve: `apply` ends once `getDuration() < time`.
  func isFinished(at time: TimeInterval) -> Bool {
    easing.duration < elapsed(at: time)
  }

  /// Seconds since the release; a frame stamped before it reads the release itself.
  private func elapsed(at time: TimeInterval) -> Float {
    Float(max(time - touchUpTime, 0))
  }
}
