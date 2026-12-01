@_spi(Conformance) @_spi(RemoteComposeController) @testable import RcNativePlayerCore

/// One divergent step, as a rule judges it.
struct DifferentialStepContext {
  let step: DifferentialStep
  /// The native controller's answer; nil for a step that is not a host write.
  let swiftAccepted: Bool?
  /// The index of the variable the step writes; nil when it writes none.
  let targetVariableIndex: Int?
  /// The variables the step made or left different (`DifferentialReplay.variablesDiffering`).
  let differingByThisStep: [Int]
  /// Both players' values before and after the step.
  let before: DifferentialValues
  let after: DifferentialValues
  let targetWrites: DifferentialWriteHistory
  let fixture: DifferentialFixture

  /// The sequence number, the steps up to this one, both answers and the variables the step made or
  /// left different.
  func report(sequenceNumber: Int, stepsSoFar: ArraySlice<DifferentialStep>) -> String {
    let steps = stepsSoFar.enumerated().map { "  \($0.offset): \($0.element.op)" }
    return """
      sequence \(sequenceNumber), step \(stepsSoFar.count - 1): \(step.op)
      steps up to it:
      \(steps.joined(separator: "\n"))
      answer: Kotlin \(spelled(step.kotlinAccepted)), Swift \(spelled(swiftAccepted))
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
  /// The native controller refuses a float array holding NaN or an infinity
  /// (`NativeSwiftNamedVariableDeclarations.isWritableFloatArray`); the Kotlin player takes it, as
  /// AndroidX's `UpdateDynamicFloatList` writes any float into a list.
  case nativeRefusesNonFiniteFloatArrayElement
  /// The native side refuses a host string longer than a document string may be
  /// (`NativeSwiftDocumentDecoder.maximumStringBytes`); the Kotlin controller has no limit.
  case nativeRefusesOverLongString
  /// Follows from the two refusals: after one, writing the native controller's last accepted value
  /// again is no change there (`NativeControllerBackend.set`) but a change on Kotlin.
  case nativeSkipsAnEqualWriteAfterARefusal
  /// Follows from the two refusals too: after one, the Kotlin controller holds the refused value,
  /// so a clear removes it and the document's value returns; the native controller holds none for
  /// the name, so the clear is no change there (`NativeControllerBackend.clear`).
  case nativeClearAfterARefusalChangesNothing

  var description: String { rawValue }

  func explains(_ context: DifferentialStepContext) -> Bool {
    guard let target = context.targetVariableIndex,
      context.differingByThisStep.allSatisfy({ $0 == target })
    else { return false }

    let kotlinSpelling = context.after.kotlinValues[target]
    switch (self, context.step.op) {
    case (.nativeRefusesNonFiniteFloat, .setFloat(_, let float)):
      return !float.isFinite
        && refusalExplains(context, target: target, kotlinShows: DifferentialSpelling.float(float))
    case (.nativeRefusesNonFiniteFloatArrayElement, .setFloatArray(_, let floats)):
      return !floats.allSatisfy(\.isFinite)
        && refusalExplains(
          context, target: target, kotlinShows: DifferentialSpelling.floatArray(floats))
    case (.nativeRefusesOverLongString, .setString(_, let index)):
      let overLong =
        context.fixture.strings[index].utf8.count > NativeSwiftDocumentDecoder.maximumStringBytes
      let written = DifferentialSpelling.string(index: index)
      return overLong && refusalExplains(context, target: target, kotlinShows: written)
    case (.nativeSkipsAnEqualWriteAfterARefusal, .setFloat(_, let float)):
      return equalWriteSkipped(context, target: target)
        && DifferentialSpelling.same(kotlinSpelling, DifferentialSpelling.float(float))
    case (.nativeSkipsAnEqualWriteAfterARefusal, .setString(_, let index)):
      return equalWriteSkipped(context, target: target)
        && DifferentialSpelling.same(kotlinSpelling, DifferentialSpelling.string(index: index))
    case (.nativeClearAfterARefusalChangesNothing, .clear):
      let bothAccepted = context.step.kotlinAccepted == true && context.swiftAccepted == true
      let kotlinShowsDocumentValue = DifferentialSpelling.same(
        kotlinSpelling, context.fixture.initialValues[target])
      let nativeHoldsNoValue = context.targetWrites.nativeLastAcceptedWrite == nil
      return context.targetWrites.nativeRefusedAKotlinStoredWrite && nativeHoldsNoValue
        && bothAccepted && kotlinShowsDocumentValue && swiftUnchanged(context, target: target)
    default:
      return false
    }
  }

  /// Kotlin stored a write the native side refused, the native value did not move, and either
  /// nothing newly differs or Kotlin shows the written value.
  private func refusalExplains(
    _ context: DifferentialStepContext, target: Int, kotlinShows written: String
  ) -> Bool {
    let nativeRefusedKotlinStored =
      context.step.kotlinAccepted == true && context.swiftAccepted == false
    let kotlinShowsWrittenValue = DifferentialSpelling.same(
      context.after.kotlinValues[target], written)
    return nativeRefusedKotlinStored && swiftUnchanged(context, target: target)
      && (context.differingByThisStep.isEmpty || kotlinShowsWrittenValue)
  }

  /// Both controllers accepted a write equal to the native controller's last accepted one, to a
  /// target Kotlin has since stored a natively refused write for, and the native value stood.
  private func equalWriteSkipped(_ context: DifferentialStepContext, target: Int) -> Bool {
    let bothAccepted = context.step.kotlinAccepted == true && context.swiftAccepted == true
    let equalsNativeLastWrite =
      context.step.op.comparableWrittenValue == context.targetWrites.nativeLastAcceptedWrite
    return context.targetWrites.nativeRefusedAKotlinStoredWrite && bothAccepted
      && equalsNativeLastWrite
      && !context.differingByThisStep.isEmpty && swiftUnchanged(context, target: target)
  }

  private func swiftUnchanged(_ context: DifferentialStepContext, target: Int) -> Bool {
    DifferentialSpelling.same(context.after.swiftValues[target], context.before.swiftValues[target])
  }
}
