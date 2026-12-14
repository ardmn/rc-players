import Foundation

@testable @_spi(Conformance) @_spi(LayoutAnimation) import RcNativePlayerCore

/// Plays a sequence and its twins, and reports every rule broken: the per-call checks of
/// `FrameFuzzRun`, and the metamorphic ones, where a twin without (or with doubled) calls the
/// rules say change nothing must show the host the same at every other call.
enum FrameFuzzCheck {
  /// The longest excerpt of a differing output a report prints.
  static let excerptLength = 160

  static func violations(
    _ recipe: FrameFuzzRecipe, _ calls: [FrameFuzzCall]
  ) -> [FrameFuzzViolation] {
    let original = FrameFuzzRun(recipe: recipe, calls: calls)
    var found = original.violations
    guard original.outputs.count == calls.count else { return found }

    found += twinDifferences(
      original, calls, recipe, rule: .paintPassChangesNothingLater, removing: { $1.isPaint })
    found += twinDifferences(
      original, calls, recipe, rule: .refusedFrameLeavesNoTrace, removing: { $1.isRefused })
    found += twinDifferences(
      original, calls, recipe, rule: .unchangedRequestIsAPaintPass,
      removing: { index, _ in original.unchangedRequestSteps.contains(index) })
    found += twinDifferences(
      original, calls, recipe, rule: .outcomeDependsOnlyOnTheResultingState,
      removing: { index, call in
        call.writtenRegister != nil && index + 1 < calls.count
          && calls[index + 1].registerWrittenWithAValue == call.writtenRegister
      })
    found += doubledPaintDifferences(original, calls, recipe)
    return found
  }

  /// The first call whose output differs between `original` and a twin without the calls
  /// `removing` selects, reported under `rule`.
  private static func twinDifferences(
    _ original: FrameFuzzRun, _ calls: [FrameFuzzCall], _ recipe: FrameFuzzRecipe,
    rule: FrameFuzzRule, removing: (Int, FrameFuzzCall) -> Bool
  ) -> [FrameFuzzViolation] {
    let kept = calls.indices.filter { !removing($0, calls[$0]) }
    guard kept.count < calls.count else { return [] }

    let twin = FrameFuzzRun(recipe: recipe, calls: kept.map { calls[$0] })
    let removed = calls.indices.filter { removing($0, calls[$0]) }
    return firstDifference(
      original, twin, at: Array(zip(kept, twin.outputs.indices)), calls, culprits: removed,
      rule: rule)
  }

  /// The first difference from a twin that paints each paint twice.
  private static func doubledPaintDifferences(
    _ original: FrameFuzzRun, _ calls: [FrameFuzzCall], _ recipe: FrameFuzzRecipe
  ) -> [FrameFuzzViolation] {
    guard calls.contains(where: \.isPaint) else { return [] }

    var doubled: [FrameFuzzCall] = []
    var twinIndex: [(original: Int, twin: Int)] = []
    for (index, call) in calls.enumerated() {
      if call.isPaint { doubled.append(call) }
      twinIndex.append((index, doubled.count))
      doubled.append(call)
    }
    let twin = FrameFuzzRun(recipe: recipe, calls: doubled)
    return firstDifference(
      original, twin, at: twinIndex, calls, culprits: calls.indices.filter { calls[$0].isPaint },
      rule: .resultIndependentOfPaintPassCount)
  }

  /// The first output that differs, reported under the kind of the last of `culprits` (the calls
  /// the twin dropped or doubled) before it, which with `rule` names the class.
  private static func firstDifference(
    _ original: FrameFuzzRun, _ twin: FrameFuzzRun, at pairs: [(Int, Int)],
    _ calls: [FrameFuzzCall], culprits: [Int], rule: FrameFuzzRule
  ) -> [FrameFuzzViolation] {
    for (originalIndex, twinIndex) in pairs where twin.outputs.indices.contains(twinIndex) {
      let (seen, twinSeen) = (original.outputs[originalIndex], twin.outputs[twinIndex])
      guard seen != twinSeen else { continue }

      let field =
        seen.result != twinSeen.result
        ? "result: " + firstDifference(seen.result, twinSeen.result)
        : seen.effects != twinSeen.effects
          ? "effects \(seen.effects) vs \(twinSeen.effects)"
          : "values: " + firstDifference(seen.values, twinSeen.values)
      return [
        FrameFuzzViolation(
          rule: rule, step: originalIndex,
          callKind: FrameFuzzRun.kind(
            of: calls[culprits.last { $0 <= originalIndex } ?? originalIndex]),
          detail: "differs from the twin (\(rule.twinDescription)) at \(field)")
      ]
    }
    return []
  }

  /// Where `lhs` and `rhs` first differ, with a short excerpt of each from there.
  static func firstDifference(_ lhs: String, _ rhs: String) -> String {
    let common = zip(lhs, rhs).prefix { $0 == $1 }.count
    let start = max(common - excerptLength / 4, 0)
    func excerpt(_ text: String) -> String {
      String(text.dropFirst(start).prefix(excerptLength))
    }
    return "at char \(common): «\(excerpt(lhs))» vs «\(excerpt(rhs))»"
  }
}

extension FrameFuzzRule {
  /// The twin a metamorphic violation of this rule compares against.
  var twinDescription: String {
    switch self {
    case .paintPassChangesNothingLater: "no paint calls"
    case .refusedFrameLeavesNoTrace: "no refused requests"
    case .unchangedRequestIsAPaintPass: "no unchanged requests"
    case .resultIndependentOfPaintPassCount: "every paint twice"
    default: "none"
    }
  }
}

/// A failing case made small: delta debugging over the calls, then the recipe one feature at a
/// time, then the calls again, keeping the failure's class.
struct FrameFuzzRepro: CustomStringConvertible {
  let seed: UInt64
  let recipe: FrameFuzzRecipe
  let calls: [FrameFuzzCall]
  let violation: FrameFuzzViolation

  /// The most checks one shrink runs, so a slow class cannot stall the suite.
  static let checkBudget = 1500

  var description: String {
    """
    class: \(violation.classKey)
    rule: \(violation.rule.rawValue)
    seed: \(seed)
    recipe: \(recipe)
    calls:
    \(calls.enumerated().map { "  \($0.offset): \($0.element)" }.joined(separator: "\n"))
    violation: \(violation)
    """
  }

  static func shrink(
    seed: UInt64, recipe: FrameFuzzRecipe, calls: [FrameFuzzCall], violation: FrameFuzzViolation
  ) -> FrameFuzzRepro {
    var budget = checkBudget
    func failing(_ recipe: FrameFuzzRecipe, _ calls: [FrameFuzzCall]) -> FrameFuzzViolation? {
      guard budget > 0 else { return nil }
      budget -= 1
      return FrameFuzzCheck.violations(recipe, calls).first { $0.classKey == violation.classKey }
    }
    var smallest = (recipe: recipe, calls: calls, violation: violation)
    smallest.calls = minimalCalls(smallest.calls) { failing(smallest.recipe, $0) != nil }
    var shrank = true
    while shrank {
      shrank = false
      for simpler in smallest.recipe.simplerRecipes where failing(simpler, smallest.calls) != nil {
        smallest.recipe = simpler
        shrank = true
        break
      }
    }
    smallest.calls = minimalCalls(smallest.calls) { failing(smallest.recipe, $0) != nil }
    budget = 1
    let final = failing(smallest.recipe, smallest.calls) ?? violation
    return FrameFuzzRepro(
      seed: seed, recipe: smallest.recipe, calls: smallest.calls, violation: final)
  }

  /// Zeller's ddmin: the calls of `calls` without which `fails` no longer holds.
  static func minimalCalls(
    _ calls: [FrameFuzzCall], fails: ([FrameFuzzCall]) -> Bool
  ) -> [FrameFuzzCall] {
    var current = calls
    var granularity = 2
    while current.count >= 2 {
      let chunk = Int((Double(current.count) / Double(granularity)).rounded(.up))
      let starts = Array(stride(from: 0, to: current.count, by: chunk))
      var reduced = false
      for start in starts {
        let complement = Array(current[..<start] + current[min(start + chunk, current.count)...])
        if fails(complement) {
          current = complement
          granularity = max(granularity - 1, 2)
          reduced = true
          break
        }
      }
      if !reduced {
        guard granularity < current.count else { break }
        granularity = min(granularity * 2, current.count)
      }
    }
    if current.count == 1, fails([]) { return [] }
    return current
  }
}
