import Foundation

/// A loop unrolled one pass at a time, once the previous pass and its nested loops ran, so the
/// passes are charged to the document's loop budget in AndroidX's order.
final class NativeSwiftLoopExpansion {
  /// The variable each pass sets to its index, or 0 for a loop that names none.
  let indexID: Int
  let body: Data
  let step: Float
  let until: Float
  /// What one pass costs: itself and each operation directly in its body.
  let passCost: Int
  /// The index's value for the next pass, and the one the last pass ran with.
  var nextIndexValue: Float
  var lastIndexValue: Float = .nan
  var passesRun = 0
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

  /// A `DataFloat` operation setting `id` to `value`, in the wire's big-endian words.
  static func floatConstantOperation(id: Int, value: Float) -> Data {
    var operation = Data([UInt8(NativeSwiftWireOpcode.dataFloat)])
    for field in [UInt32(bitPattern: Int32(id)), value.bitPattern] {
      withUnsafeBytes(of: field.bigEndian) { operation.append(contentsOf: $0) }
    }
    return operation
  }
}
