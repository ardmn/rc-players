import Foundation

@testable @_spi(Conformance) @_spi(LayoutAnimation) import RcNativePlayerCore

/// One host call of a call script: a frame request or a write between requests.
enum FrameFuzzHostCall: Hashable, Sendable, CustomStringConvertible {
  /// A frame at `timeMs` of animation time, the view `boxWidth` wide, the wall clock at
  /// `epochMillis` (UTC).
  case request(timeMs: Int, boxWidth: Int, epochMillis: Int64)
  /// `setFloat` of the host float, `FrameFuzzIDs.hostFloatName`.
  case hostFloat(Float)
  /// `setString` of the caption, `FrameFuzzIDs.captionName`.
  case hostText(String)
  /// `setFirstPaintTime`, which AndroidX has no counterpart of.
  case firstPaint(seconds: Int)

  /// The line the AndroidX probe (scripts/frame-fuzz-androidx-goldens/CallScriptProbe.java) reads.
  var description: String {
    switch self {
    case .request(let timeMs, let boxWidth, let epochMillis):
      "request \(timeMs) \(boxWidth) \(epochMillis)"
    case .hostFloat(let hostFloat): "float \(FrameFuzzIDs.hostFloatName) \(hostFloat)"
    case .hostText(let text): "text \(FrameFuzzIDs.captionName) \(text)"
    case .firstPaint(let seconds): "firstPaint \(seconds)"
    }
  }

  var isRequest: Bool {
    if case .request = self { return true }
    return false
  }
}

/// A corpus document and the calls a host makes on it, both drawn from one seed.
struct FrameFuzzCallScript: Sendable {
  typealias IDs = FrameFuzzIDs

  let recipe: FrameFuzzRecipe
  let calls: [FrameFuzzHostCall]

  /// The kinds of call the generator draws; each applies to the recipes `isPossible` allows.
  enum CallKind: CaseIterable {
    case newInstant, newWidthAtTheInstant, newWallClockAtTheInstant, repeatedRequest
    case hostFloat, captionTheDocumentWrote, otherCaption, firstPaint

    func isPossible(for recipe: FrameFuzzRecipe) -> Bool {
      switch self {
      case .captionTheDocumentWrote, .otherCaption: recipe.caption
      // Approved deviation: an impulse advances once per new frame, AndroidX once per paint
      // (ImpulseOperation.java:157-181 at eea249910d72), so a refinement would differ by design.
      case .newWidthAtTheInstant: !recipe.wallClockImpulse
      default: true
      }
    }
  }

  static let callCount = 14
  static let timeStepsMs = [16, 250, 500]
  static let boxWidths = [100, 150, 200]
  /// Wall clocks whose `TIME_IN_SEC` (UTC) is 0, 1 and 30.
  static let epochsMillis: [Int64] = [0, 1_000, 30_000]
  static let hostFloats: [Float] = [0, 3, 7]
  /// Captions of other lengths than the document's `"12"` and its `"seed"`.
  static let otherCaptions = ["A", "xyz"]
  static let firstPaintSeconds = [-5, 0]
  /// The caption `TextFromFloat` writes: `captionNumber` with `PlainTextDigits`.
  static let captionTheDocumentWrites = "12"

  /// The script of `seed`, nil when its document has a step cycle, a forward read into a canvas
  /// (approved deviations the corpus leaves out, as `NativeSwiftFrameFuzzAndroidXTests`) or a
  /// forward read of the width (`hasForwardReadOfTheWidth`).
  static func generate(seed: Int, salt: UInt64) -> Self? {
    var random = SplitMix64(seed: UInt64(seed) ^ salt)
    var recipe = FrameFuzzRecipe.random(using: &random, differentialOnly: true)
    guard !recipe.hasStepCycle, !recipe.hasForwardReadIntoACanvas, !recipe.hasForwardReadOfTheWidth
    else { return nil }
    recipe.componentTween = Bool.random(using: &random)
    recipe.caption = Bool.random(using: &random)
    recipe.wallClockImpulse = Bool.random(using: &random)
    recipe.counter = Bool.random(using: &random)
    // A counter steps once per new frame; reading the time makes every new instant one.
    if recipe.counter { recipe.timeAnimated = true }
    return Self(recipe: recipe, calls: randomCalls(for: recipe, using: &random))
  }

  private static func randomCalls(
    for recipe: FrameFuzzRecipe, using random: inout SplitMix64
  ) -> [FrameFuzzHostCall] {
    let kinds = CallKind.allCases.filter { $0.isPossible(for: recipe) }
    var (timeMs, boxWidth, epochMillis) = (0, boxWidths[0], epochsMillis[0])
    var calls: [FrameFuzzHostCall] = []
    func pick<T>(_ values: [T]) -> T { values[Int.random(in: values.indices, using: &random)] }
    func other<T: Equatable>(than current: T, in values: [T]) -> T {
      pick(values.filter { $0 != current })
    }
    for _ in 0..<callCount {
      let hasRequested = calls.contains(where: \.isRequest)
      switch pick(kinds) {
      case .newInstant where hasRequested:
        timeMs += pick(timeStepsMs)
        if Bool.random(using: &random) { boxWidth = pick(boxWidths) }
      case .newWidthAtTheInstant: boxWidth = other(than: boxWidth, in: boxWidths)
      case .newWallClockAtTheInstant: epochMillis = other(than: epochMillis, in: epochsMillis)
      case .newInstant, .repeatedRequest: break
      case .hostFloat:
        calls.append(.hostFloat(pick(hostFloats)))
        continue
      case .captionTheDocumentWrote:
        calls.append(.hostText(captionTheDocumentWrites))
        continue
      case .otherCaption:
        calls.append(.hostText(pick(otherCaptions)))
        continue
      case .firstPaint:
        calls.append(.firstPaint(seconds: pick(firstPaintSeconds)))
        continue
      }
      calls.append(.request(timeMs: timeMs, boxWidth: boxWidth, epochMillis: epochMillis))
    }
    if calls.last?.isRequest != true {
      calls.append(.request(timeMs: timeMs, boxWidth: boxWidth, epochMillis: epochMillis))
    }
    return calls
  }

  /// The script file the AndroidX probe plays: whether the document reads the wall clock (a
  /// new clock at the same instant is then a new frame), then one call a line.
  var scriptText: String {
    let header = "readsWallClock \(recipe.wallClockImpulse ? 1 : 0)"
    return ([header] + calls.map(\.description)).joined(separator: "\n") + "\n"
  }
}
