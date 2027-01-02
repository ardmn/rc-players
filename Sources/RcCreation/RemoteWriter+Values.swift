import RcWireOperations

extension RemoteWriter {
  /// The id of the text constant `value`, declared on first use.
  func textID(_ value: ByteExactText) -> Int32 {
    if let id = textIDs[value] { return id }
    let id = newDataID()
    declare(.textData(TextData(textId: id, text: value.text)))
    textIDs[value] = id
    return id
  }

  /// The id of `name`, declared by `declaration` the first time.
  func variableID(
    _ name: String, _ declaration: VariableDeclaration, type: Int32,
    declare declareValue: (Int32) throws(RemoteEncodingError) -> Void
  ) throws(RemoteEncodingError) -> Int32 {
    try checkVariable(name, declaration)
    if let declaredID = variableIDs[name] { return declaredID }
    let id = newDataID()
    try declareValue(id)
    declare(.namedVariable(NamedVariable(varId: id, varType: type, name: name)))
    variableIDs[name] = id
    return id
  }

  /// `node` with each float it truncates resolved against the canvas being drawn.
  func resolvingCanvasSize(_ node: RemoteInt.Node) throws(RemoteEncodingError)
    -> RemoteInt.Node
  {
    switch node {
    case .constant, .variable, .state: return node
    case .floatView(let float): return .floatView(try resolvingCanvasSize(float))
    case .unary(let operation, let operand):
      return .unary(operation, try resolvingCanvasSize(operand))
    case .binary(let operation, let lhs, let rhs):
      return .binary(operation, try resolvingCanvasSize(lhs), try resolvingCanvasSize(rhs))
    }
  }

  /// The id of the text `value` reads.
  func stringID(_ value: RemoteString) throws(RemoteEncodingError) -> Int32 {
    if case .constant(let literal) = value.node { return textID(literal) }
    if let id = stringIDs[value.node] { return id }
    let id: Int32
    switch value.node {
    case .constant(let literal):
      return textID(literal)
    case .state(let slot):
      return try stateID(slot)
    case .variable(let name, let defaultValue):
      // A variable's text needs a definition of its own: a constant shared with another view
      // would change both when the host writes the name.
      let firstDefault = try textDefault(name, defaultValue)
      id = try variableID(name, .string(firstDefault), type: NamedVariable.string) { id in
        declare(.textData(TextData(textId: id, text: firstDefault)))
      }
    case .number(let number, let integerDigits, let decimals, let zeroPadded):
      let format = try RemoteNumberFormat(
        integerDigits: integerDigits, decimals: decimals, zeroPadded: zeroPadded)
      let word = try floatWord(RemoteFloat(node: number))
      id = newDataID()
      declare(
        .textFromFloat(
          TextFromFloat(
            textId: id, value: word, digitsBefore: format.digitsBefore,
            digitsAfter: format.digitsAfter, flags: format.flags)))
    case .concatenation(let lhs, let rhs):
      let first = try stringID(RemoteString(node: lhs))
      let second = try stringID(RemoteString(node: rhs))
      id = newDataID()
      declare(.textMerge(TextMerge(textId: id, srcId1: first, srcId2: second)))
    case .select(let condition, let ifTrue, let ifFalse):
      id = try selectTextID(condition: condition, ifTrue: ifTrue, ifFalse: ifFalse)
    }
    stringIDs[value.node] = id
    return id
  }

  /// The id of an integer constant holding `value`.
  func intID(_ value: Int32) -> Int32 {
    if let id = intIDs[value] { return id }
    let id = newDataID()
    declare(.integerConstant(IntegerConstant(id: id, value: value)))
    intIDs[value] = id
    return id
  }

  /// The id of an integer holding `node`: a constant, a variable, or an `IntegerExpression`.
  func intID(_ node: RemoteInt.Node) throws(RemoteEncodingError) -> Int32 {
    if case .constant(let value) = node { return intID(try Self.int32(value)) }
    // A canvas size is this canvas's: resolved before the cache, as `floatID` resolves it.
    let node = node.readsCanvasSize ? try resolvingCanvasSize(node) : node
    if let id = intNodeIDs[node] { return id }
    let id: Int32
    switch node {
    case .constant(let value):
      return intID(try Self.int32(value))
    case .variable(let name, let declaration):
      let defaultWord = try declaration.wireValue()
      id = try variableID(name, declaration.variableDeclaration, type: NamedVariable.int) { id in
        declare(.integerConstant(IntegerConstant(id: id, value: defaultWord)))
      }
    case .state(let slot):
      return try stateID(slot)
    case .floatView(let float):
      // An integer reader reads a float's id through its integer view.
      id = try floatID(float)
    case .unary(let operation, let operand):
      id = try declareIntegerExpression(node) { () throws(RemoteEncodingError) in
        [(try intID(operand), true), (operation.code, true)]
      }
    case .binary(let operation, let lhs, let rhs):
      id = try declareIntegerExpression(node) { () throws(RemoteEncodingError) in
        [
          (try intID(lhs), true), (try intID(rhs), true),
          (operation.code, true),
        ]
      }
    }
    intNodeIDs[node] = id
    return id
  }

  /// The words an `IntegerExpression`'s mask can mark: one bit per word.
  private static let integerExpressionMaxWords = Int32.bitWidth

  /// An `IntegerExpression` for `node`, in reverse-Polish order. A word is a literal, or, where
  /// its mask bit is set, an id or an operator; the mask has 32 bits, so a longer expression is
  /// written as `split`: its operands declared as expressions of their own, referenced by id.
  private func declareIntegerExpression(
    _ node: RemoteInt.Node,
    split: () throws(RemoteEncodingError) -> [(value: Int32, isReference: Bool)]
  ) throws(RemoteEncodingError) -> Int32 {
    var words: [(value: Int32, isReference: Bool)] = []
    try appendIntegerRPN(node, to: &words)
    if words.count > Self.integerExpressionMaxWords { words = try split() }
    return declareIntegerWords(words)
  }

  /// Declares an `IntegerExpression` of `words`, marking the references in its mask.
  private func declareIntegerWords(_ words: [(value: Int32, isReference: Bool)]) -> Int32 {
    let mask = words.enumerated().reduce(Int32(0)) { mask, entry in
      entry.element.isReference ? mask | Int32(1) << Int32(entry.offset) : mask
    }
    let id = newDataID()
    declare(.integerExpression(IntegerExpression(id: id, mask: mask, values: words.map(\.value))))
    return id
  }

  private func appendIntegerRPN(
    _ node: RemoteInt.Node, to words: inout [(value: Int32, isReference: Bool)]
  ) throws(RemoteEncodingError) {
    switch node {
    case .constant(let value): words.append((try Self.int32(value), false))
    case .variable, .floatView, .state: words.append((try intID(node), true))
    case .unary(let operation, let operand):
      try appendIntegerRPN(operand, to: &words)
      words.append((operation.code, true))
    case .binary(let operation, let lhs, let rhs):
      try appendIntegerRPN(lhs, to: &words)
      try appendIntegerRPN(rhs, to: &words)
      words.append((operation.code, true))
    }
  }

  func intID(_ variable: RemoteVariable<Int>) throws(RemoteEncodingError) -> Int32 {
    try intID(RemoteInt(variable).node)
  }

  func intID(_ variable: RemoteVariable<RemoteVisibility>) throws(RemoteEncodingError) -> Int32 {
    try intID(RemoteComponentVisibility.value(of: variable).node)
  }

  /// An integer id's long form, as the integer actions take it (`IdEncoding.longIdOffset` + id).
  static func longID(_ id: Int32) -> Int64 { IdEncoding.longIdOffset + Int64(id) }

  /// The non-zero levels of an 8-bit alpha: this factor makes any visible alpha opaque.
  private static let eightBitAlphaLevels: Double = 255

  enum ResolvedColor {
    case literal(Int32)
    case id(Int32)
  }

  /// `value` as a literal ARGB word, or the id of the colour the player resolves.
  func color(_ value: RemoteColor) throws(RemoteEncodingError) -> ResolvedColor {
    switch value.storage {
    case .hierarchical:
      // A hierarchical style used other than as the foreground (a background, a stroke) is the
      // foreground the view is drawn under.
      return try color(value.resolved(against: environment.foregroundStyle))
    case .variableWithOpacity(let variable, let factor):
      if let id = colorIDs[value.storage] { return .id(id) }
      guard case .id(let source) = try color(RemoteColor(variable)) else {
        preconditionFailure("a variable colour is an id")
      }
      // The variable's channels, and its alpha times `factor`, rebuilt as an ARGB colour whose
      // alpha is a float id (`ColorExpression`'s ID-ARGB mode), as the value changes.
      func channel(_ type: Int32) -> Int32 {
        let id = newDataID()
        declare(.colorAttribute(ColorAttribute(id: id, colorId: source, type: Int16(type))))
        return id
      }
      let red = channel(ColorAttribute.colorRed)
      let green = channel(ColorAttribute.colorGreen)
      let blue = channel(ColorAttribute.colorBlue)
      // A larger factor draws nothing more, and could overflow a wire float.
      let wireFactor = min(max(factor, 0), Self.eightBitAlphaLevels)
      let faded =
        RemoteFloat(node: .declared(channel(ColorAttribute.colorAlpha))) * RemoteFloat(wireFactor)
      // AndroidX packs the alpha byte unclamped, so a factor that can leave 0...1 is clamped here.
      let clampedOpacity = (0...1).contains(wireFactor) ? faded : faded.clamped(to: 0...1)
      let alpha = try floatID(clampedOpacity.node)
      // The alpha's id is written in the mode word's upper 16 bits.
      guard alpha <= Int32(UInt16.max) else {
        throw RemoteEncodingError.integerOutOfRange(Int(alpha))
      }
      func word(_ id: Int32) -> Int32 { Int32(bitPattern: Self.reference(id).bitPattern) }
      let id = newDataID()
      declare(
        .colorExpression(
          ColorExpression(
            id: id, flagsAndMode: ColorExpression.idargbMode | alpha << 16, arg1: word(red),
            arg2: word(green), arg3: word(blue))))
      colorIDs[value.storage] = id
      return .id(id)
    case .fixed(let literal): return .literal(literal.argb)
    case .adaptive(let light, let dark):
      if let id = colorIDs[value.storage] { return .id(id) }
      let id = newDataID()
      // No colour group and no index into one: the player takes the fallback for its
      // appearance, as `GenerateBaselineFixture` writes a themed colour.
      declare(
        .colorTheme(
          ColorTheme(
            id: id, groupId: 0, lightModeIndex: 0, darkModeIndex: 0,
            lightModeFallback: light.argb, darkModeFallback: dark.argb)))
      colorIDs[value.storage] = id
      return .id(id)
    case .variable(let variable):
      let id = try variableID(
        variable.name, .color(variable.defaultValue), type: NamedVariable.color
      ) {
        id in
        declare(.colorConstant(ColorConstant(colorId: id, color: variable.defaultValue.argb)))
      }
      return .id(id)
    }
  }

  /// The id of an `IntegerExpression` for `node`, as an action's source must be: a variable is
  /// wrapped in a one-word expression that reads it.
  func intExpressionID(_ node: RemoteInt.Node) throws(RemoteEncodingError) -> Int32 {
    switch node {
    case .unary, .binary:
      let id = try intID(node)
      if hasParts { try Self.refuseParts(of: node) }
      return id
    default:
      if let id = intReferenceExpressionIDs[node] { return id }
      var words: [(value: Int32, isReference: Bool)] = []
      try appendIntegerRPN(node, to: &words)
      if hasParts { try Self.refuseParts(of: node) }
      let id = declareIntegerWords(words)
      intReferenceExpressionIDs[node] = id
      return id
    }
  }
}
