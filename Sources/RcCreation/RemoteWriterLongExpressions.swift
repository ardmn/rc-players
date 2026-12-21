extension RemoteWriter {
  /// `node` with each compound operand read by the id of its own expression, so a long expression
  /// is split above `maxInlineExpressionWords` as AndroidX's `combineToFloatArray` does
  /// (FloatRpnLowering.kt:897-930 at be1fd5a015b8).
  func readingOperandsByID(_ node: RemoteFloat.Node) throws(RemoteEncodingError)
    -> RemoteFloat.Node
  {
    func byID(_ operand: RemoteFloat.Node) throws(RemoteEncodingError) -> RemoteFloat.Node {
      switch operand {
      case .unary, .binary: .declared(try floatID(operand))
      default: operand
      }
    }
    switch node {
    case .unary(let operation, let operand): return .unary(operation, try byID(operand))
    case .binary(let operation, let lhs, let rhs):
      return .binary(operation, try byID(lhs), try byID(rhs))
    default: return node
    }
  }
}
