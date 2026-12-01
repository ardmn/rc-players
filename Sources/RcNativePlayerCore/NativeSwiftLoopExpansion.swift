import Foundation

/// A loop unrolled one pass at a time, once the previous pass and its nested loops ran, so the
/// passes are charged to the document's loop budget in AndroidX's order.
///
/// AndroidX counterpart: `LoopOperation.paint`, remote-core
/// androidx/compose/remote/core/operations/layout/LoopOperation.java:122.
final class NativeSwiftLoopExpansion {
  /// The variable each pass sets to its index, or 0 for a loop that names none.
  let indexID: Int
  let body: Data
  let step: Float
  let until: Float
  /// What one pass costs: itself and each operation directly in its body.
  let passCost: Int
  /// The index's value for the next pass.
  var nextIndexValue: Float
  /// The index's value the last unrolled pass ran with; NaN before the first.
  var lastIndexValue: Float = .nan
  /// The passes started so far, each charged to the budget.
  var passesRun = 0
  /// Whether `finish()` has ended the loop, so it unrolls no more passes.
  var isFinished = false
  var hasIndex: Bool { indexID != 0 }

  init(indexID: Int, body: Data, from: Float, step: Float, until: Float, passCost: Int) {
    self.indexID = indexID
    self.body = body
    self.nextIndexValue = from
    self.step = step
    self.until = until
    self.passCost = passCost
  }

  /// Starts the next pass, charging `budget`, unless the loop is done or the budget can't cover it.
  func startPass(budget: inout Int) -> Bool {
    // AndroidX's `for (i = from; i < until; i += step)` (LoopOperation.java:125); a loop that
    // never ends (an infinite bound, a step that does not move the index up) stops at the budget.
    guard nextIndexValue < until, passCost <= budget else { return false }
    budget -= passCost
    passesRun += 1
    return true
  }

  /// Moves the index on once a started pass is unrolled.
  func endPass() {
    lastIndexValue = nextIndexValue
    nextIndexValue += step
  }

  /// Ends the loop.
  /// - Returns: The constant leaving the index at the last value a pass gave it, or nil when no
  ///   pass ran or the loop has no index.
  func finish() -> Data? {
    isFinished = true
    guard hasIndex, passesRun > 0 else { return nil }
    return Self.floatConstantOperation(id: indexID, value: lastIndexValue)
  }

  /// A `DataFloat` operation setting `id` to `value`, in the wire's big-endian words.
  static func floatConstantOperation(id: Int, value: Float) -> Data {
    var operation = Data([UInt8(NativeSwiftWireOpcode.dataFloat)])
    for field in [UInt32(bitPattern: Int32(id)), value.bitPattern] {
      withUnsafeBytes(of: field.bigEndian) { operation.append(contentsOf: $0) }
    }
    return operation
  }
}
