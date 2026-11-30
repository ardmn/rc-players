@_spi(Conformance) @_spi(RemoteComposeController) @testable import RcNativePlayerCore

/// One divergent step, as a rule judges it.
struct DifferentialStepContext {
  let step: DifferentialStep
  /// The native controller's answer; nil for a step that is not a host write.
  let swiftAccepted: Bool?
  /// The index of the variable the step writes; nil when it writes none.
  let targetVariableIndex: Int?
  /// The variables that differ after the step and did not before it, and the step's target when
  /// the step set it outright and the players still differ on it.
  let differingByThisStep: [Int]
  /// Both players' values before and after the step.
  let before: DifferentialValues
  let after: DifferentialValues
  /// Whether the target's last host write was stored by the Kotlin controller and refused natively.
  let targetLastWriteNativeRefusedKotlinStored: Bool
  /// The last write to the target the native controller accepted, as `writtenValueKey` spells it.
  let targetNativeLastAcceptedWrite: String?
  let fixture: DifferentialFixture

  /// The seed, the steps up to this one, both answers and the variables that newly differ.
  func report(seed: Int, stepsSoFar: ArraySlice<DifferentialStep>) -> String {
    let steps = stepsSoFar.enumerated().map { "  \($0.offset): \($0.element.op)" }
    return """
      seed \(seed), step \(stepsSoFar.count - 1): \(step.op)
      steps up to it:
      \(steps.joined(separator: "\n"))
      answer: Kotlin \(spelled(step.accepted)), Swift \(spelled(swiftAccepted))
      \(after.describe(fixture, variableIndices: differingByThisStep))
      """
  }

  private func spelled(_ answer: Bool?) -> String {
    answer.map(String.init) ?? DifferentialSpelling.none
  }
}

/// A deliberate difference between the players, each with why it is not a bug. Every rule must
/// explain at least one divergence, so a rule the players stop needing fails the suite. A rule
/// explains a step only when the step's kind, its one target and both values fit.
enum DifferentialRule: String, CaseIterable, CustomStringConvertible {
  /// The native controller and session refuse a NaN or infinite float
  /// (`NativeSwiftNamedVariableDeclarations.accepts`); the Kotlin controller checks only the type.
  case nativeRefusesNonFiniteFloat
  /// The native side refuses a host string longer than a document string may be
  /// (`NativeSwiftDocumentDecoder.maximumStringBytes`); the Kotlin controller has no limit.
  case nativeRefusesOverLongString
  /// Follows from the two refusals: after one, writing the native controller's last accepted value
  /// again is no change there (`NativeControllerBackend.set`) but a change on Kotlin.
  case nativeSkipsAnEqualWriteAfterARefusal

  var description: String { rawValue }

  func explains(_ context: DifferentialStepContext) -> Bool {
    guard let target = context.targetVariableIndex,
      context.differingByThisStep.allSatisfy({ $0 == target })
    else { return false }

    let kotlinSpelling = context.after.kotlinValues[target]
    switch (self, context.step.op) {
    case (.nativeRefusesNonFiniteFloat, .setFloat(_, let float)):
      return !float.isFinite
        && refusalExplains(context, target, kotlinShows: DifferentialSpelling.float(float))
    case (.nativeRefusesOverLongString, .setString(_, let index)):
      let overLong =
        context.fixture.strings[index].utf8.count > NativeSwiftDocumentDecoder.maximumStringBytes
      return overLong
        && refusalExplains(context, target, kotlinShows: DifferentialSpelling.string(index: index))
    case (.nativeSkipsAnEqualWriteAfterARefusal, .setFloat(_, let float)):
      return equalWriteSkipped(context, target)
        && kotlinSpelling == DifferentialSpelling.float(float)
    case (.nativeSkipsAnEqualWriteAfterARefusal, .setString(_, let index)):
      return equalWriteSkipped(context, target)
        && kotlinSpelling == DifferentialSpelling.string(index: index)
    default:
      return false
    }
  }

  /// Kotlin stored a write the native side refused, the native value did not move, and either
  /// nothing newly differs or Kotlin shows the written value.
  private func refusalExplains(
    _ context: DifferentialStepContext, _ target: Int, kotlinShows written: String
  ) -> Bool {
    let nativeRefusedKotlinStored = context.step.accepted == true && context.swiftAccepted == false
    let kotlinShowsWrittenValue = context.after.kotlinValues[target] == written
    return nativeRefusedKotlinStored && swiftUnchanged(context, target)
      && (context.differingByThisStep.isEmpty || kotlinShowsWrittenValue)
  }

  /// Both controllers accepted a write equal to the native controller's last accepted one, to a
  /// target whose last write only Kotlin stored, and the native value did not move.
  private func equalWriteSkipped(_ context: DifferentialStepContext, _ target: Int) -> Bool {
    let bothAccepted = context.step.accepted == true && context.swiftAccepted == true
    let equalsNativeLastWrite =
      context.step.op.writtenValueKey == context.targetNativeLastAcceptedWrite
    return context.targetLastWriteNativeRefusedKotlinStored && bothAccepted && equalsNativeLastWrite
      && !context.differingByThisStep.isEmpty && swiftUnchanged(context, target)
  }

  private func swiftUnchanged(_ context: DifferentialStepContext, _ target: Int) -> Bool {
    context.after.swiftValues[target] == context.before.swiftValues[target]
  }
}
