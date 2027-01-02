import RcWireOperations

extension RemoteWriter {
  /// The NaN word that refers to the value with `id`.
  static func reference(_ id: Int32) -> Float {
    Float(
      bitPattern: UInt32(bitPattern: IdEncoding.nanPrefix)
        | (UInt32(bitPattern: id) & UInt32(bitPattern: IdEncoding.payloadMask)))
  }

  /// The wire word for `value`: the literal itself for a constant, else a reference to the
  /// variable or expression that computes it.
  func floatWord(_ value: RemoteFloat) throws(RemoteEncodingError) -> Float {
    if let literal = value.constant { return try Self.finite(literal) }
    return Self.reference(try floatID(value.node))
  }

  /// `points` in pixels, as a wire word.
  func pixelWord(_ points: RemoteFloat) throws(RemoteEncodingError) -> Float {
    if let constant = points.constant { return try Self.finite(constant * displayScale) }
    return try floatWord(pixels(points))
  }

  /// The id of a float holding `node`, for a field that takes an id rather than a word.
  func floatID(_ node: RemoteFloat.Node) throws(RemoteEncodingError) -> Int32 {
    // A canvas size is this canvas's: resolved before the cache, so another canvas's expression
    // is never reused for it.
    let node = node.readsCanvasSize ? try resolvingCanvasSize(node) : node
    if let id = floatIDs[node] { return id }
    let id: Int32
    switch node {
    case .declared(let declared), .system(let declared):
      return declared
    case .state(let slot):
      return try stateID(slot)
    case .canvasSize, .canvasPixels:
      throw RemoteEncodingError.canvasSizeOutsideCanvas
    case .scroll(let position, let value):
      let pixels = RemoteFloat.Node.declared(scrollIDs(position).id(value))
      id = try floatID(
        displayScale == 1
          ? pixels : .binary(.divide, pixels, .constant(BitExactFloat(displayScale))))
    case .integerView(let integer):
      // The integer's own id: the players publish its value as a float too. A float read as an
      // integer shares the float's id, so it is copied by an `IntegerExpression` first, whose
      // output holds the truncated value.
      if case .floatView = integer {
        id = try intID(.binary(.add, integer, .constant(0)))
      } else {
        id = try intID(integer)
      }
    case .constant(let literal):
      id = newDataID()
      declare(.floatConstant(FloatConstant(id: id, value: literal.number)))
    case .variable(let name, let defaultValue):
      let firstDefault = try floatDefault(name, defaultValue)
      // The format has no non-finite constant: a NaN reads as an id, infinity is rejected.
      id = try variableID(name, .float(FloatDefault(firstDefault)), type: NamedVariable.float) {
        (id) throws(RemoteEncodingError) in
        declare(.floatConstant(FloatConstant(id: id, value: try Self.finite(firstDefault))))
      }
    case .unary, .binary:
      var words: [Float] = []
      try appendRPN(node, to: &words)
      id = expressionID(declaring: words)
    }
    floatIDs[node] = id
    return id
  }

  /// Flattens nested arithmetic into one reverse-Polish expression, as AndroidX's writer does. An
  /// operand that no longer fits beside the rest becomes an expression of its own, so `node` never
  /// takes more words than an expression holds.
  private func appendRPN(_ node: RemoteFloat.Node, to words: inout [Float])
    throws(RemoteEncodingError)
  {
    let limit = WireLimits.maxExpressionSize
    let start = words.count
    switch node {
    case .constant(let literal): words.append(try Self.finite(literal.number))
    case .variable, .declared, .system, .canvasSize, .canvasPixels, .scroll, .integerView, .state:
      words.append(Self.reference(try floatID(node)))
    case .unary(let operation, let operand):
      try appendRPN(operand, to: &words)
      if words.count - start == limit { moveToOwnExpression(start..<words.count, of: &words) }
      words.append(Self.operatorWord(operation))
    case .binary(let operation, let lhs, let rhs):
      try appendRPN(lhs, to: &words)
      let middle = words.count
      try appendRPN(rhs, to: &words)
      if words.count - start >= limit {
        makeRoom(for: start..<middle, middle..<words.count, in: &words)
      }
      words.append(Self.operatorWord(operation))
    }
  }

  /// Moves the longer operand of an operator to an expression of its own; both when the other one
  /// alone leaves no room. Not inlined: almost no value is that long, and all of them pass by.
  @inline(never)
  private func makeRoom(for lhs: Range<Int>, _ rhs: Range<Int>, in words: inout [Float]) {
    let bothGo = min(lhs.count, rhs.count) > WireLimits.maxExpressionSize - 2
    // The right one first: the left one's place stays the same.
    if bothGo || rhs.count > lhs.count { moveToOwnExpression(rhs, of: &words) }
    if bothGo || lhs.count >= rhs.count { moveToOwnExpression(lhs, of: &words) }
  }

  /// Leaves a reference to an expression with the words of `operand` in their place.
  private func moveToOwnExpression(_ operand: Range<Int>, of words: inout [Float]) {
    if partIDs == nil {
      partIDs = [:]
      for case .floatExpression(let declared) in declarations {
        partIDs?[declared.expression.map(\.bitPattern)] = declared.id
      }
    }
    let id = expressionID(declaring: Array(words[operand]))
    words.replaceSubrange(operand, with: CollectionOfOne(Self.reference(id)))
  }

  /// The id of the expression with these words, declared here unless it is already.
  private func expressionID(declaring words: [Float]) -> Int32 {
    // References are NaNs, which are equal to nothing.
    let bits = partIDs == nil ? [] : words.map(\.bitPattern)
    if let declaredID = partIDs?[bits] { return declaredID }
    let newID = newDataID()
    declare(.floatExpression(FloatExpression(id: newID, expression: words)))
    partIDs?[bits] = newID
    return newID
  }

  var hasParts: Bool { partIDs != nil }

  /// `node` with the canvas being drawn's size in place of each read of it: its
  /// `ComponentValue`s, which are pixels, over the scale where the reader wanted points.
  func resolvingCanvasSize(_ node: RemoteFloat.Node) throws(RemoteEncodingError)
    -> RemoteFloat.Node
  {
    func axisID(_ axis: RemoteCanvasAxis) throws(RemoteEncodingError) -> Int32 {
      guard let canvasSize else { throw RemoteEncodingError.canvasSizeOutsideCanvas }
      return axis == .width ? canvasSize.width : canvasSize.height
    }
    switch node {
    case .canvasPixels(let axis): return .declared(try axisID(axis))
    case .canvasSize(let axis):
      return .binary(.divide, .declared(try axisID(axis)), .constant(BitExactFloat(displayScale)))
    case .constant, .variable, .system, .declared, .scroll, .state: return node
    case .integerView(let integer): return .integerView(try resolvingCanvasSize(integer))
    case .unary(let operation, let operand):
      return .unary(operation, try resolvingCanvasSize(operand))
    case .binary(let operation, let lhs, let rhs):
      return .binary(operation, try resolvingCanvasSize(lhs), try resolvingCanvasSize(rhs))
    }
  }

  static func operatorWord(_ operation: RemoteFloat.Operator) -> Float {
    reference(FloatExpressionOperator.offset + operation.code)
  }

  /// The id of a `FloatExpression` for `node`, as an action's source must be: a bare reference
  /// (a variable, a system value) is wrapped in a one-word expression that reads it.
  func floatExpressionID(_ node: RemoteFloat.Node) throws(RemoteEncodingError) -> Int32 {
    switch node {
    case .unary, .binary:
      let id = try floatID(node)
      if hasParts { try Self.refuseParts(of: node) }
      return id
    default:
      if let id = floatReferenceExpressionIDs[node] { return id }
      let word = Self.reference(try floatID(node))
      if hasParts { try Self.refuseParts(of: node) }
      let id = newDataID()
      declare(.floatExpression(FloatExpression(id: id, expression: [word])))
      floatReferenceExpressionIDs[node] = id
      return id
    }
  }

  /// Throws for an action's value that takes several expressions: a press evaluates at most the one
  /// that the action names, so a part would hold an old value.
  static func refuseParts(of node: RemoteFloat.Node) throws(RemoteEncodingError) {
    let terms = try wordCount(of: node)
    guard terms <= WireLimits.maxExpressionSize else {
      throw RemoteEncodingError.expressionTooLong(terms: terms, limit: WireLimits.maxExpressionSize)
    }
  }

  static func refuseParts(of node: RemoteInt.Node) throws(RemoteEncodingError) {
    switch node {
    case .constant, .variable, .state: break
    case .floatView(let float): try refuseParts(of: float)
    case .unary(_, let operand): try refuseParts(of: operand)
    case .binary(_, let lhs, let rhs):
      try refuseParts(of: lhs)
      try refuseParts(of: rhs)
    }
  }

  static func refuseParts(of node: RemoteString.Node) throws(RemoteEncodingError) {
    switch node {
    case .constant, .variable, .state: break
    case .number(let float, _, _, _): try refuseParts(of: float)
    case .concatenation(let first, let second):
      try refuseParts(of: first)
      try refuseParts(of: second)
    case .select(let condition, let ifTrue, let ifFalse):
      try refuseParts(of: condition)
      try refuseParts(of: ifTrue)
      try refuseParts(of: ifFalse)
    }
  }

  private static func wordCount(of node: RemoteFloat.Node) throws(RemoteEncodingError) -> Int {
    switch node {
    case .constant, .variable, .system, .declared, .canvasSize, .canvasPixels, .scroll, .state:
      return 1
    case .integerView(let integer):
      try refuseParts(of: integer)
      return 1
    case .unary(_, let operand): return try wordCount(of: operand) + 1
    case .binary(_, let lhs, let rhs):
      return try wordCount(of: lhs) + wordCount(of: rhs) + 1
    }
  }
}
