@_spi(Conformance) @_spi(RemoteComposeController) @testable import RcNativePlayerCore

/// One divergent step, for its report.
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
