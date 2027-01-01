import RcWireOperations

/// The state of one document being encoded. Views write themselves through it; it is public only
/// only within this package.
///
/// Values a view reads (text, variables, expressions, colours) are declared in their own list,
/// written between the header and the root, so every id is defined before it is read and each
/// distinct value is declared once however many views read it. A canvas's size is the exception:
/// it is bound in the body, after any expression over it (`size.center`) is declared.
package final class RemoteWriter {
  /// Pixels per point.
  let displayScale: Float

  private(set) var declarations: [WireOperation] = []
  private(set) var body: [WireOperation] = []
  /// The stacks that a box centres, by the id of the box's `LayoutContent`, which they follow in the
  /// document. Put into `body` at once, each would move all that it holds.
  private var centredStacks: [Int32: [WireOperation]] = [:]

  /// Hands over the whole document, in order. Read once: the writer gives its body away where the
  /// declarations fit into it, rather than copy both.
  func takeOperations() -> [WireOperation] {
    guard !centredStacks.isEmpty else {
      // A full list would first grow to twice its size.
      guard body.capacity - body.count >= declarations.count else { return declarations + body }

      var operations = body
      body = []
      operations.insert(contentsOf: declarations, at: 0)
      return operations
    }

    var operations = declarations
    operations.reserveCapacity(declarations.count + body.count + 2 * centredStacks.count)
    for operation in body {
      operations.append(operation)
      if case .layoutContent(let content) = operation,
        let stack = centredStacks[content.componentId]
      {
        operations += stack
      }
    }
    return operations
  }

  private(set) var nextDataID = IdEncoding.startId
  private var nextComponentID: Int32 = 0

  private var textIDs: [ByteExactText: Int32] = [:]
  private var floatIDs: [RemoteFloat.Node: Int32] = [:]
  private var stringIDs: [RemoteString.Node: Int32] = [:]
  private var intIDs: [Int32: Int32] = [:]
  private var colorIDs: [RemoteColor.Storage: Int32] = [:]
  /// Each scroll position's ids, and the positions a scroll view has been written with.
  private var scrollPositions: [RemoteScrollPosition: ScrollIDs] = [:]
  private var scrolledPositions: Set<RemoteScrollPosition> = []
  /// Each variable's declared id, by name.
  private var variableIDs: [String: Int32] = [:]
  /// The type and value each variable name is used with, declared or only folded into a state's
  /// initial value.
  var variableDeclarations: [String: VariableDeclaration] = [:]
  /// This writer's identity in the ``RemoteState`` storage it declares, which other writers refuse.
  let stateOwner = RemoteStateOwner()
  #if RemoteState
    /// Where each type written so far keeps its ``RemoteState`` properties.
    let stateFieldCache = RemoteStateFieldCache()
  #endif

  /// What a variable was declared as: its kind and its default. Two uses of one name must agree on
  /// both, so an `Int` 1 and a `Double` 1 are different declarations.
  enum VariableDeclaration: Hashable {
    case float(FloatDefault)
    case string(String)
    case int(Int)
    case visibility(RemoteVisibility)
    case bool(Bool)
    case state(type: String, ordinal: Int)
    case color(RemoteColorValue)
  }

  /// The environment the view being written reads.
  private(set) var environment = RemoteEnvironmentValues()

  /// Runs `body` with `transform` applied to the environment.
  func withEnvironment(
    _ transform: (inout RemoteEnvironmentValues) -> Void,
    _ body: () throws(RemoteEncodingError) -> Void
  ) throws(RemoteEncodingError) {
    let saved = environment
    transform(&environment)
    defer { environment = saved }
    try body()
  }

  /// The styles set around a view whose bodies are being written, outermost first.
  var stylesBeingDrawn: [ObjectIdentifier] = []
  /// The modifiers the next built-in view applies, outermost first.
  var pendingModifiers: [RemoteModifierElement] = []
  /// The layouts enclosing the view being written, innermost last. Not checked for overlapping use,
  /// which no function here has: a component reads it several times.
  @exclusivity(unchecked) private var parents: [OpenComponent] = []
  /// The size of the canvas being drawn, as the ids of its `ComponentValue`s.
  private var canvasSize: (width: Int32, height: Int32)?

  /// A component whose children are being written.
  private struct OpenComponent {
    let kind: ParentKind
    /// Whether it or a component around it has such a gap, so that its children's edges matter.
    var isInAutomaticRow = false
    /// Whether it is the box of an aligned frame. The view in it then reports its own sides, and the
    /// outermost box applies every modifier to them, as on a view without boxes.
    var isAlignedFrame = false
    /// The gap, in pixels, that a row writes as padding.
    var rowGap: Float = 0
    /// The gap that a row puts between its children by itself, in points: of the theme around the
    /// row, not around a child. `nil` where there is none.
    var automaticGap: RemoteFloat?
    /// How many children it has written, without the gap boxes of an automatic row.
    var children = 0
    /// The edges of the children written so far.
    var childEdges: [RemoteSpacingEdges] = []
    /// How many of the outermost waiting modifiers belong to the button whose label is written.
    var buttonModifiers = 0
  }

  enum ParentKind {
    case root, horizontalStack, verticalStack, zStack, leaf, spacer
    /// A box the writer adds around one view (a switch's states, an outer modifier box) where
    /// SwiftUI has no view, so a spacer inside still belongs to the enclosing stack.
    case wrapper
  }

  init(displayScale: Float) { self.displayScale = displayScale }

  func newComponentID() -> Int32 {
    nextComponentID -= 1
    return nextComponentID
  }

  func newDataID() -> Int32 {
    defer { nextDataID += 1 }
    return nextDataID
  }

  func declare(_ operation: WireOperation) { declarations.append(operation) }

  private func emit(_ operation: WireOperation) { body.append(operation) }

  // MARK: - Units

  /// `points` in pixels, refused if it is not finite: a NaN on the wire reads as a variable id.
  func pixels(_ points: Double) throws(RemoteEncodingError) -> Float {
    try Self.finite(Float(points) * displayScale)
  }

  /// `value`, refused if it is a NaN or an infinity. A NaN word on the wire is a reference to a
  /// variable, so a NaN constant would silently read some other value.
  /// `value` as a wire integer, refused if it does not fit in 32 bits.
  static func int32(_ value: Int) throws(RemoteEncodingError) -> Int32 {
    guard let narrowed = Int32(exactly: value) else {
      throw RemoteEncodingError.integerOutOfRange(value)
    }
    return narrowed
  }

  static func finite(_ value: Float) throws(RemoteEncodingError) -> Float {
    guard value.isFinite else { throw RemoteEncodingError.nonFiniteValue }
    return value
  }

  /// `points` in pixels: a constant is scaled here, anything computed by the document.
  func pixels(_ points: RemoteFloat) -> RemoteFloat {
    // A canvas's size is pixels to begin with.
    if case .canvasSize(let axis) = points.node { return RemoteFloat(node: .canvasPixels(axis)) }
    if displayScale == 1 { return points }
    return points * scaleFactor
  }

  /// `displayScale` as a factor of live numbers, made once.
  private lazy var scaleFactor = RemoteFloat(displayScale)

  // MARK: - Declarations

  /// The NaN word that refers to the value with `id`.
  static func reference(_ id: Int32) -> Float {
    Float(
      bitPattern: UInt32(bitPattern: IdEncoding.nanPrefix)
        | (UInt32(bitPattern: id) & UInt32(bitPattern: IdEncoding.payloadMask)))
  }

  /// The id of the text constant `value`, declared on first use.
  func textID(_ value: ByteExactText) -> Int32 {
    if let id = textIDs[value] { return id }
    let id = newDataID()
    declare(.textData(TextData(textId: id, text: value.text)))
    textIDs[value] = id
    return id
  }

  /// The id of `name`, declared by `declaration` the first time.
  private func variableID(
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

  /// `points + length` in pixels, as a wire word.
  private func pixelWord(_ points: RemoteFloat, plus length: RemoteFloat)
    throws(RemoteEncodingError) -> Float
  {
    if let start = points.constant, let length = length.constant {
      return try Self.finite((start + length) * displayScale)
    }
    return try pixelWord(points + length)
  }

  /// `points - length` in pixels, as a wire word.
  private func pixelWord(_ points: RemoteFloat, minus length: RemoteFloat)
    throws(RemoteEncodingError) -> Float
  {
    if let start = points.constant, let length = length.constant {
      return try Self.finite((start - length) * displayScale)
    }
    return try pixelWord(points - length)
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

  /// The declared expressions by the bits of their words. Nil until one is written in parts: only
  /// then can two have the same words.
  private var partIDs: [[UInt32]: Int32]?
  private var hasParts: Bool { partIDs != nil }

  /// `node` with the canvas being drawn's size in place of each read of it: its
  /// `ComponentValue`s, which are pixels, over the scale where the reader wanted points.
  private func resolvingCanvasSize(_ node: RemoteFloat.Node) throws(RemoteEncodingError)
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
  /// `node` with each float it truncates resolved against the canvas being drawn.
  private func resolvingCanvasSize(_ node: RemoteInt.Node) throws(RemoteEncodingError)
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

  private static func operatorWord(_ operation: RemoteFloat.Operator) -> Float {
    reference(FloatExpressionOperator.offset + operation.code)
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

  private var intNodeIDs: [RemoteInt.Node: Int32] = [:]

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
  private static func longID(_ id: Int32) -> Int64 { IdEncoding.longIdOffset + Int64(id) }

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

  // MARK: - Layouts

  /// Writes `content`: a built-in view's own operations, or anything else's `body`.
  package func write<Content: RemoteStackContent>(
    _ content: Content
  ) throws(RemoteEncodingError) {
    // The cast to a protocol would copy a hidden view to the heap. The types are compared first, as
    // a cast that fails costs more.
    if Content.self == AnyRemoteView.self, let hidden = content as? AnyRemoteView {
      try hidden.write(to: self)
    } else if let primitive = content as? any RemotePrimitive {
      try primitive.write(to: self)
    } else if let view = content as? any RemoteView {
      try writeBody(of: view)
    } else {
      throw RemoteEncodingError.unsupportedContent(String(describing: type(of: content)))
    }
  }

  /// Runs `body` with `modifier` applied to the next built-in view it writes.
  func withModifier(
    _ modifier: RemoteModifierElement, _ body: () throws(RemoteEncodingError) -> Void
  ) throws(RemoteEncodingError) {
    appendPending(modifier)
    defer { pendingModifiers.removeLast() }
    try body()
  }

  /// A padding of the theme gets its length here, where the modifier is written: the views inside
  /// may have another theme. Not inlined, as every modifier around a view would keep its variables
  /// on the stack.
  @inline(never)
  private func appendPending(_ modifier: RemoteModifierElement) {
    guard case .themePadding(let edges) = modifier else { return pendingModifiers.append(modifier) }
    pendingModifiers.append(
      .padding(RemoteEdgeInsets(edges, environment.nearestMetricsOwner.metrics.defaultPadding)))
  }

  /// The root: every view of the document, under `RootLayout`.
  func writeRoot(_ content: any RemoteView) throws(RemoteEncodingError) {
    emit(.rootLayout(RootLayout(componentId: newComponentID())))
    parents.append(OpenComponent(kind: .root))
    try write(content)
    parents.removeLast()
    emit(.containerEnd(ContainerEnd()))
  }

  /// A built-in view: `layout`, the modifiers waiting for it, `LayoutContent`, its children,
  /// then two `ContainerEnd`s, as AndroidX's writer shapes a component. For `layoutInBox` see
  /// `writeComponent`.
  func writeLayout<Content: RemoteStackContent>(
    _ layout: WireOperation, kind: ParentKind, content: Content,
    layoutInBox: WireOperation? = nil, rowGap: Double = 0,
    flexibleMembers members: FlexibleMembers? = nil, drawBehind: DrawBehind? = nil,
    spacesAutomatically: Bool = false
  ) throws(RemoteEncodingError) {
    let isImage = if case .imageLayout = layout { true } else { false }
    try inAlignedFrames(isImage: isImage) { () throws(RemoteEncodingError) in
      let sharing = Self.stackAxisIsWidth(kind).map { isWidth in
        (members ?? flexibleMembers(content, alongWidth: isWidth)).sharing
      }
      try writeComponent(
        layout, kind: kind, layoutInBox: layoutInBox, rowGap: rowGap, sharing: sharing,
        drawBehind: drawBehind,
        spacesAutomatically: spacesAutomatically
      ) { () throws(RemoteEncodingError) in try write(content) }
    }
  }

  /// Writes `layout` with the waiting modifiers, and `body` as its children. A row or column
  /// passes `sharing`, how many of them share its leftover space. The box of an aligned frame passes
  /// `framedModifiers`, all that waited for its view, which decide how a row spaces it.
  ///
  /// A stack that centres one child itself, but not several, passes `layoutInBox`, its layout when
  /// a box centres them. Only the written children tell how many there are.
  func writeComponent(
    _ layout: WireOperation, kind: ParentKind, layoutInBox: WireOperation? = nil,
    rowGap: Double = 0, sharing: Int? = nil,
    drawBehind: DrawBehind? = nil, spacesAutomatically: Bool = false,
    framedModifiers: [RemoteModifierElement]? = nil,
    body writeChildren: () throws(RemoteEncodingError) -> Void
  ) throws(RemoteEncodingError) {
    let saved = pendingModifiers
    let modifiers = takeModifiers()
    defer { pendingModifiers = saved }

    let bodyIndex = body.count
    emit(layout)
    try writeModifiers(modifiers)
    // The draw-behind marker is the component's innermost modifier: its drawing covers the
    // component exactly, with no padding inside it to move or shrink it.
    if drawBehind != nil { emit(.drawContentOperation(DrawContentOperation())) }
    let contentID = newComponentID()
    emit(.layoutContent(LayoutContent(componentId: contentID)))
    try writeDrawBehind(drawBehind.map { [$0] } ?? [], contentID: contentID)
    try open(
      kind, spacesAutomatically: spacesAutomatically, rowGap: rowGap,
      isAlignedFrame: framedModifiers != nil)
    if let sharing { stackFlexibleMembers.append(sharing) }
    try writeChildren()
    if sharing != nil { stackFlexibleMembers.removeLast() }
    let closed = parents.removeLast()
    emit(.containerEnd(ContainerEnd()))
    emit(.containerEnd(ContainerEnd()))
    if let layoutInBox, closed.children > 1 {
      body[bodyIndex] = .boxLayout(box(at: Self.framePlacing(of: saved)))
      putInCentringBox(layoutInBox, contentID: contentID)
    }
    try addChild(
      // `saved` leaves out the row's gap padding, which is not the author's.
      edges: .spacingEdges(
        of: kind, childEdges: closed.childEdges,
        modifiedBy: childModifiers(framedModifiers ?? saved)),
      startingAt: bodyIndex)
  }

  /// Not inlined, for the reason of `addChild`.
  @inline(never)
  private func open(
    _ kind: ParentKind, spacesAutomatically: Bool, rowGap: Double, isAlignedFrame: Bool
  ) throws(RemoteEncodingError) {
    var automaticGap = spacesAutomatically ? try stackSpacing() : nil
    if automaticGap?.constant == 0 { automaticGap = nil }
    let isInAutomaticRow = automaticGap != nil || parents.last?.isInAutomaticRow == true
    parents.append(
      OpenComponent(
        kind: kind, isInAutomaticRow: isInAutomaticRow, isAlignedFrame: isAlignedFrame,
        rowGap: try pixels(rowGap), automaticGap: automaticGap))
  }

  /// Puts a box around the stack written last, which centres it in its frame as one block. The box
  /// takes all modifiers of the view in their order; the stack in it has none. A stack that
  /// writes `spacedBy` cannot find its middle: the players count a gap after a child that fills it.
  private func putInCentringBox(_ stack: WireOperation, contentID: Int32) {
    centredStacks[contentID] = [
      stack, .layoutContent(LayoutContent(componentId: newComponentID())),
    ]
    emit(.containerEnd(ContainerEnd()))
    emit(.containerEnd(ContainerEnd()))
  }

  /// Records `edges` as the open component's next child. An automatic row also inserts a gap box at
  /// `bodyIndex`, where that child starts, when SwiftUI would space it from the one before.
  /// Not inlined, as every stack around a view would keep its variables on the stack.
  @inline(never)
  private func addChild(edges: @autoclosure () -> RemoteSpacingEdges, startingAt bodyIndex: Int)
    throws(RemoteEncodingError)
  {
    guard let row = parents.indices.last, parents[row].isInAutomaticRow else { return }
    let edges = edges()
    // A stack looks past a child that is no view; the writer's box counts it, as one of its states.
    if parents[row].kind != .wrapper, edges.leading == [.absent] { return }
    let previous = parents[row].childEdges.last
    parents[row].childEdges.append(edges)
    // A side that may be anything else takes no gap: a box could not follow it while playing.
    guard let gap = parents[row].automaticGap, previous?.trailing.isAlwaysSpaced == true,
      edges.leading.isAlwaysSpaced
    else { return }

    // What `RemoteSpacer(length:)` writes in a row.
    let box = BoxLayout(
      componentId: newComponentID(), animationId: IdEncoding.noId,
      horizontalPositioning: BoxLayout.start, verticalPositioning: BoxLayout.top)
    let width = WidthModifierOperation(
      type: WidthModifierOperation.exact, value: try pixelWord(gap))
    body.insert(
      contentsOf: [
        .boxLayout(box), .widthModifierOperation(width),
        .layoutContent(LayoutContent(componentId: newComponentID())),
        .containerEnd(ContainerEnd()), .containerEnd(ContainerEnd()),
      ], at: bodyIndex)
  }

  /// Writes a plain button's `label`. In an automatic row the button has the edges of an `HStack`
  /// around its label, as in SwiftUI, although no component is written for it.
  func writePlainButton(_ label: any RemoteView) throws(RemoteEncodingError) {
    guard let stack = parents.indices.last, parents[stack].isInAutomaticRow else {
      return try write(label)
    }
    let bodyIndex = body.count
    let (automaticGap, buttonModifiers) = (
      parents[stack].automaticGap, parents[stack].buttonModifiers
    )
    let button = RemoteSpacingEdges.spacingEdges(
      of: .leaf, childEdges: [], modifiedBy: childModifiers(pendingModifiers))
    // A gap box between the label's own views would stay when the button is gone.
    if button.leading.contains(.absent) { parents[stack].automaticGap = nil }
    var labelEdges: [RemoteSpacingEdges] = []
    swap(&parents[stack].childEdges, &labelEdges)
    parents[stack].buttonModifiers = pendingModifiers.count
    try write(label)
    swap(&parents[stack].childEdges, &labelEdges)
    parents[stack].automaticGap = automaticGap
    parents[stack].buttonModifiers = buttonModifiers

    try addChild(
      edges: .spacingEdges(
        of: .horizontalStack, childEdges: labelEdges, modifiedBy: childModifiers(pendingModifiers)),
      startingAt: bodyIndex)
  }

  /// `modifiers` without those of the button whose label is being written. In the box of an aligned
  /// frame, which applies them itself, only the scroll: a scroll view adds it inside its frames.
  private func childModifiers(_ modifiers: [RemoteModifierElement]) -> [RemoteModifierElement] {
    if parents.last?.isAlignedFrame == true {
      return modifiers.filter { if case .scroll = $0 { true } else { false } }
    }
    return Array(modifiers.dropFirst(parents.last?.buttonModifiers ?? 0))
  }

  /// How many children share each open row's or column's leftover space, as SwiftUI counts them.
  private var stackFlexibleMembers: [Int] = []

  /// The gap, in pixels, a row writes as leading padding on the child written next; `nil` for none.
  private var pendingRowGap: Float? {
    guard let row = parents.indices.last, parents[row].children > 0, parents[row].rowGap > 0
    else { return nil }

    return parents[row].rowGap
  }

  /// The modifiers the built-in view being written applies, leaving none for its children.
  ///
  /// A child of a row after the first also takes the row's gap, as leading padding outside its
  /// own modifiers. A row writes its spacing this way rather than as `spacedBy`, because a
  /// weighted row measures its children without the gaps and adds them as it places them (as
  /// AndroidX's reference player does), so flexible children would push the last one out by the
  /// total gap.
  private func takeModifiers() -> [RemoteModifierElement] {
    var modifiers = pendingModifiers
    pendingModifiers = []
    if let gap = pendingRowGap {
      modifiers.insert(.padding(RemoteEdgeInsets(leading: RemoteFloat(gap / displayScale))), at: 0)
    }
    if let parent = parents.indices.last { parents[parent].children += 1 }
    return modifiers
  }

  /// `content` on a rounded background that does not clip it, as SwiftUI's `background(_:in:)`:
  /// a box whose only modifier is the draw-behind marker, with `content` as its child. The
  /// modifiers outside the background (padding, frame, weight) go on a box around that, so the
  /// background always draws over a component with no padding of its own.
  func writeRoundedBackground(
    _ color: RemoteColor, cornerRadius: Double, content: some RemoteView
  ) throws(RemoteEncodingError) {
    let background = RoundedBackgroundBox(
      drawBehind: DrawBehind(color: color, cornerRadius: try pixels(cornerRadius)), content: content
    )
    try writeInOuterBox(alignment: waitingFramePlacing, content: background)
  }

  /// `content`, with the modifiers waiting for it (and a row's gap) on a box around it rather than
  /// on it: for a component whose own modifiers would change what it draws, or that a player lays
  /// out without them (a `StateLayout`). Without modifiers, `content` alone.
  func writeInOuterBox(
    alignment: RemoteAlignment = .center, content: some RemoteStackContent
  ) throws(RemoteEncodingError) {
    // A row's gap is padding too, so a later child of a row gets the outer box for it.
    if pendingModifiers.isEmpty, pendingRowGap == nil { return try write(content) }
    try writeAlignedBox(alignment: alignment, kind: .wrapper, content: content)
  }

  /// `content` in a box that places it at `alignment`.
  func writeAlignedBox(
    alignment: RemoteAlignment, kind: ParentKind, content: some RemoteStackContent
  ) throws(RemoteEncodingError) {
    try writeLayout(.boxLayout(box(at: alignment)), kind: kind, content: content)
  }

  func box(at alignment: RemoteAlignment) -> BoxLayout {
    BoxLayout(
      componentId: newComponentID(), animationId: IdEncoding.noId,
      horizontalPositioning: alignment.horizontal.wire,
      verticalPositioning: alignment.vertical.wire)
  }

  /// A box that fills the space it is offered on every axis its frame does not fix, painted
  /// `background`: a ``RemoteColor`` used as a view.
  func writeFillingBox(background: RemoteColor) throws(RemoteEncodingError) {
    try withModifier(.background(background, .rectangle)) { () throws(RemoteEncodingError) in
      try withFillOnFreeAxes { () throws(RemoteEncodingError) in
        try writeBox(kind: .leaf)
      }
    }
  }

  private func writeBox(kind: ParentKind) throws(RemoteEncodingError) {
    let layout = BoxLayout(
      componentId: newComponentID(), animationId: IdEncoding.noId,
      horizontalPositioning: BoxLayout.start, verticalPositioning: BoxLayout.top)
    try writeLayout(.boxLayout(layout), kind: kind, content: EmptyRemoteView())
  }

  /// Runs `body`, in the boxes of its aligned frames, with a fill on each axis the waiting frames
  /// leave free. A fill is innermost, so a frame or weight from outside still decides the size.
  private func withFillOnFreeAxes(_ body: () throws(RemoteEncodingError) -> Void)
    throws(RemoteEncodingError)
  {
    try inAlignedFrames(isImage: false) { () throws(RemoteEncodingError) in
      var fixed = pendingFrameAxes { _ in true }
      let isWeighted = pendingModifiers.contains { modifier in
        if case .flexWeight = modifier { true } else { false }
      }
      if isWeighted, let weightAxisIsWidth = Self.stackAxisIsWidth(parents.last?.kind) {
        // A flex weight sizes its stack's axis.
        if weightAxisIsWidth { fixed.width = true } else { fixed.height = true }
      }
      if fixed.width && fixed.height { return try body() }
      try withModifier(
        .frame(width: fixed.width ? nil : .fill(1), height: fixed.height ? nil : .fill(1)), body)
    }
  }

  /// The axes a waiting `.frame` modifier sets with a length `counts` accepts.
  private func pendingFrameAxes(counting counts: (RemoteModifierElement.Length) -> Bool)
    -> (width: Bool, height: Bool)
  {
    var axes = (width: false, height: false)
    for case .frame(let width, let height, _, _) in pendingModifiers {
      axes.width = axes.width || width.map(counts) == true
      axes.height = axes.height || height.map(counts) == true
    }
    return axes
  }

  /// A scroll view: a column or row that fills the space it is offered, clipped and scrolled by
  /// the scroll modifier, as AndroidX's `verticalScroll` and `horizontalScroll` write it.
  func writeScrollView(
    _ scroll: RemoteScrollConfiguration, content: some RemoteStackContent
  ) throws(RemoteEncodingError) {
    try withFillOnFreeAxes { () throws(RemoteEncodingError) in
      try withModifier(.scroll(scroll)) { () throws(RemoteEncodingError) in
        switch scroll.axis {
        case .vertical:
          let layout = ColumnLayout(
            componentId: newComponentID(), animationId: IdEncoding.noId,
            horizontalPositioning: scroll.alignment.wire, verticalPositioning: ColumnLayout.top,
            spacedBy: try pixels(scroll.spacing))
          try writeLayout(.columnLayout(layout), kind: .verticalStack, content: content)
        case .horizontal:
          let layout = RowLayout(
            componentId: newComponentID(), animationId: IdEncoding.noId,
            horizontalPositioning: RowLayout.start, verticalPositioning: RowLayout.center,
            spacedBy: 0)
          try writeLayout(.rowLayout(layout), kind: .horizontalStack, content: content)
        }
      }
    }
  }

  /// The float ids of a scroll: its position, how far it can travel, and the extent its notches
  /// divide (the content's length), all in pixels and written by the player.
  struct ScrollIDs {
    let position: Int32
    let maximum: Int32
    let notchMaximum: Int32

    func id(_ value: RemoteScrollPosition.Value) -> Int32 {
      switch value {
      case .offset: position
      case .maximumOffset: maximum
      case .contentLength: notchMaximum
      }
    }
  }

  /// The ids of `position`'s scroll, made on first use: by the scroll view, or by a view that
  /// reads the position, whichever is written first.
  func scrollIDs(_ position: RemoteScrollPosition) -> ScrollIDs {
    if let ids = scrollPositions[position] { return ids }
    let ids = ScrollIDs(position: newDataID(), maximum: newDataID(), notchMaximum: newDataID())
    scrollPositions[position] = ids
    return ids
  }

  /// A scroll modifier, as AndroidX's writer shapes it: a clip, `ScrollModifierOperation` with
  /// the ids of the position and of the extents the player measures, and the position as a touch
  /// expression, the only child of the scroll's container.
  private func writeScroll(_ scroll: RemoteScrollConfiguration) throws(RemoteEncodingError) {
    let ids: ScrollIDs
    if let position = scroll.position {
      guard scrolledPositions.insert(position).inserted else {
        throw RemoteEncodingError.scrollPositionReused
      }
      ids = scrollIDs(position)
    } else {
      ids = ScrollIDs(position: newDataID(), maximum: newDataID(), notchMaximum: newDataID())
    }
    guard scroll.initialOffset >= 0, scroll.initialOffset.isFinite else {
      throw RemoteEncodingError.invalidScrollOffset(scroll.initialOffset)
    }
    if let pageCount = scroll.pageCount, !(1...WireLimits.maxTouchStops).contains(pageCount) {
      throw RemoteEncodingError.invalidPageCount(pageCount)
    }
    let start = try pixels(scroll.initialOffset)
    if start > 0 {
      declare(.floatConstant(FloatConstant(id: ids.position, value: start)))
    }
    emit(.clipRectModifierOperation(ClipRectModifierOperation()))
    emit(
      .scrollModifierOperation(
        ScrollModifierOperation(
          direction: scroll.axis == .vertical ? Scroll.vertical : Scroll.horizontal,
          position: Self.reference(ids.position), max: Self.reference(ids.maximum),
          notchMax: Self.reference(ids.notchMaximum))))
    // The touch expression starts at the offset too: a player that applies it before the first
    // touch writes its value over the declared one.
    // The position follows the drag along the axis, the opposite way: dragging up scrolls down.
    let touch =
      scroll.axis == .vertical ? RemoteContextIds.idTouchPosY : RemoteContextIds.idTouchPosX
    // Paging snaps to evenly spaced notches over the content's length, one per page.
    let (stopMode, stopSpec): (Int32, [Float]) =
      if let pageCount = scroll.pageCount {
        (TouchStopMode.notchesEven, [Float(pageCount), Self.reference(ids.notchMaximum)])
      } else {
        (TouchStopMode.gently, [])
      }
    emit(
      .touchExpression(
        TouchExpression(
          id: ids.position, value: start, min: 0, max: Self.reference(ids.maximum),
          velocityId: 0, touchEffects: Scroll.touchEffects,
          expression: [Self.reference(touch), -1, Self.operatorWord(.multiply)],
          stopMode: stopMode, stopSpec: stopSpec)))
    emit(.containerEnd(ContainerEnd()))
  }

  /// The scroll modifier's wire values, as AndroidX's writer has them.
  private enum Scroll {
    /// `ScrollModifierOperation`'s directions.
    static let vertical: Int32 = 0
    static let horizontal: Int32 = 1
    /// The touch effects AndroidX's scroll writes.
    static let touchEffects: Int32 = 3
  }

  /// `TouchExpression`'s stop modes, every value AndroidX's `TouchExpression` defines: how the
  /// value settles when the touch ends.
  enum TouchStopMode {
    /// Decelerates after a fling (`STOP_GENTLY`): a scroll's.
    static let gently: Int32 = 0
    /// `STOP_INSTANTLY`.
    static let instantly: Int32 = 1
    /// `STOP_ENDS`.
    static let ends: Int32 = 2
    /// `STOP_NOTCHES_EVEN`: evenly spaced notches.
    static let notchesEven: Int32 = 3
    /// `STOP_NOTCHES_PERCENTS`.
    static let notchesPercents: Int32 = 4
    /// `STOP_NOTCHES_ABSOLUTE`.
    static let notchesAbsolute: Int32 = 5
    /// `STOP_ABSOLUTE_POS`.
    static let absolutePosition: Int32 = 6
    /// `STOP_NOTCHES_SINGLE_EVEN`.
    static let notchesSingleEven: Int32 = 7
  }

  /// The theme's `stackSpacing`, refused where it is a number that no gap can have.
  func stackSpacing() throws(RemoteEncodingError) -> RemoteFloat {
    let spacing = environment.nearestMetricsOwner.metrics.stackSpacing
    if let points = spacing.constant, points < 0 || !points.isFinite {
      throw .invalidStackSpacing(Double(points))
    }
    return spacing
  }

  /// A spacer: flexible space along the enclosing stack, at least `minLength` points, or a fixed
  /// gap.
  func writeSpacer(length: RemoteFloat?, minLength: SpacerMinLength) throws(RemoteEncodingError) {
    // A box around a spacer would not carry its share of the stack.
    let saved = pendingModifiers
    defer { pendingModifiers = saved }
    pendingModifiers = saved.map { modifier in
      guard case .frame(let width, let height, _, _) = modifier else { return modifier }
      return .frame(width: width, height: height)
    }
    let axisIsWidth = Self.stackAxisIsWidth(parents.last?.kind)
    let ownSize: RemoteModifierElement =
      switch (axisIsWidth, length) {
      case (true?, let length?): .frame(width: .exact(length), height: nil)
      case (false?, let length?): .frame(width: nil, height: .exact(length))
      case (nil, let length?): .frame(width: .exact(length), height: .exact(length))
      // A weight, not a frame, which would space it as the author's own frame does.
      case (_, nil): .flexWeight(1)
      }
    pendingModifiers.append(ownSize)
    if length == nil {
      // The minimum follows the nearest stack, as SwiftUI's `if` and modifiers add no view.
      let nearestStackAxisIsWidth = Self.stackAxisIsWidth(
        parents.last { $0.kind != .wrapper }?.kind)
      // In a box inside a stack the spacer shares nothing with the stack's other children.
      let flexibleMembersInStack =
        if nearestStackAxisIsWidth == nil { 1 } else { stackFlexibleMembers.last ?? 1 }
      let exactFrame = pendingFrameAxes { length in
        if case .exact = length { true } else { false }
      }
      let minimum = Self.spacerMinimum(
        nearestStackAxisIsWidth: nearestStackAxisIsWidth,
        flexibleMembersInStack: flexibleMembersInStack, exactFrame: exactFrame,
        length: spacerBoxMinimum(minLength, axisIsWidth: axisIsWidth))
      if minimum.width != nil || minimum.height != nil {
        pendingModifiers.append(.minimumSize(width: minimum.width, height: minimum.height))
      }
    }
    try writeBox(kind: .spacer)
  }

  /// How long a flexible spacer is at least.
  enum SpacerMinLength {
    case points(Double)
    /// A length of the theme that the host may change while the document plays.
    case variable(RemoteFloat)

    init(_ length: RemoteFloat) {
      self = length.constant.map { .points(Double($0)) } ?? .variable(length)
    }

    var withoutPadding: RemoteFloat? {
      switch self {
      case .points(let length): length == 0 ? nil : RemoteFloat(length)
      case .variable(let length): .max(0, length)
      }
    }
  }

  /// A flexible spacer's minimum per axis, in points (`nil`: none). Only a stack's sole flexible
  /// member gets one, padding included: AndroidX View raises a weighted child to it without
  /// shrinking the others, measuring its whole box (`RowLayout.java:404-417` at eea249910d72).
  ///
  /// - Parameters:
  ///   - nearestStackAxisIsWidth: Whether the nearest enclosing stack is a row; `nil` outside one.
  ///   - flexibleMembersInStack: How many children share that stack's leftover space.
  ///   - exactFrame: The axes an exact frame on the spacer fixes.
  ///   - length: The least length of the spacer's box, worked out only for a spacer that has one.
  static func spacerMinimum(
    nearestStackAxisIsWidth: Bool?, flexibleMembersInStack: Int,
    exactFrame: (width: Bool, height: Bool), length boxMinimum: @autoclosure () -> RemoteFloat?
  ) -> (width: RemoteFloat?, height: RemoteFloat?) {
    let holdsOnWidth = nearestStackAxisIsWidth != false && !exactFrame.width
    let holdsOnHeight = nearestStackAxisIsWidth != true && !exactFrame.height
    guard flexibleMembersInStack <= 1, holdsOnWidth || holdsOnHeight, let length = boxMinimum()
    else { return (nil, nil) }

    return (width: holdsOnWidth ? length : nil, height: holdsOnHeight ? length : nil)
  }

  /// The least length of a flexible spacer's box, in points, or nil for none. Along a row
  /// (`axisIsWidth`) or a column the caller's paddings and the row's gap are inside the box.
  ///
  /// As in SwiftUI a negative padding takes no more than what it is around, so the box is at least
  /// the sum of its outer paddings down to any of them.
  private func spacerBoxMinimum(_ minLength: SpacerMinLength, axisIsWidth: Bool?) -> RemoteFloat? {
    guard let axisIsWidth else { return minLength.withoutPadding }

    var fromOutside = pendingRowGap.map { Double($0 / displayScale) } ?? 0
    var least = fromOutside
    var inside = pendingModifiers[...]
    while let modifier = inside.first {
      if case .padding(let insets) = modifier {
        let sides = insets.sides(alongWidth: axisIsWidth)
        guard let start = sides.start.constant, let end = sides.end.constant else { break }
        fromOutside = fromOutside + Double(start) + Double(end)
        least = max(least, fromOutside)
      }
      inside = inside.dropFirst()
    }
    if inside.isEmpty, case .points(let spacer) = minLength {
      let length = max(least, fromOutside + spacer)
      return spacer == 0 && length == 0 ? nil : RemoteFloat(length)
    }

    let length = changingMinimum(minLength, in: inside, axisIsWidth: axisIsWidth)
      .adding(points: fromOutside)
    return .max(RemoteFloat(least), length)
  }

  /// The least length of a spacer with the paddings in `modifiers` where the host may change one of
  /// them: from the inside out, which writes each once. The outermost may take it below 0. Numbers
  /// are added in `Double`.
  private func changingMinimum(
    _ minLength: SpacerMinLength, in modifiers: ArraySlice<RemoteModifierElement>, axisIsWidth: Bool
  ) -> RemoteFloat {
    var changing: RemoteFloat?
    // The numbers since `changing`, and what they leave at least: no padding leaves less than 0.
    var points = 0.0
    var least = 0.0
    switch minLength {
    case .points(let length): (points, least) = (length, length)
    case .variable(let length): changing = length
    }
    for case .padding(let insets) in modifiers.reversed() {
      let sides = insets.sides(alongWidth: axisIsWidth)
      let (start, end) = (sides.start.constant, sides.end.constant)
      let numbers = Double(start ?? 0) + Double(end ?? 0)
      if start != nil, end != nil {
        points += numbers
        least = max(0, least + numbers)
        continue
      }
      var sum = changing.map { RemoteFloat.max(RemoteFloat(least), $0.adding(points: points)) }
      points = (sum == nil ? least : 0) + numbers
      least = 0
      if start == nil { sum = sum.map { $0 + sides.start } ?? sides.start }
      if end == nil { sum = sum.map { $0 + sides.end } ?? sides.end }
      changing = sum
    }
    return (changing ?? 0).adding(points: points)
  }

  /// Whether a stack of `kind` runs along the width: `nil` for anything but a row or column.
  private static func stackAxisIsWidth(_ kind: ParentKind?) -> Bool? {
    switch kind {
    case .horizontalStack?: true
    case .verticalStack?: false
    default: nil
    }
  }

  /// A canvas: `CanvasLayout`, its modifiers, `LayoutContent`, then `CanvasContent` with the
  /// drawing, in the form every player profile reads.
  func writeCanvas(_ commands: [RemoteGraphicsContext.Command]) throws(RemoteEncodingError) {
    try withFillOnFreeAxes { () throws(RemoteEncodingError) in
      let canvasID = newComponentID()
      let saved = pendingModifiers
      let modifiers = takeModifiers()
      defer { pendingModifiers = saved }

      let bodyIndex = body.count
      emit(.canvasLayout(CanvasLayout(componentId: canvasID, animationId: IdEncoding.noId)))
      try writeModifiers(modifiers)
      emit(.layoutContent(LayoutContent(componentId: newComponentID())))
      let drawingID = newComponentID()
      emit(.canvasContent(CanvasContent(componentId: drawingID)))

      if commands.contains(where: \.readsCanvasSize) {
        canvasSize = (
          drawingSize(ComponentValue.width, of: drawingID),
          drawingSize(ComponentValue.height, of: drawingID)
        )
      }
      try writeDrawing(of: commands)
      emit(.containerEnd(ContainerEnd()))
      emit(.containerEnd(ContainerEnd()))
      emit(.containerEnd(ContainerEnd()))
      try addChild(
        edges: .spacingEdges(of: .leaf, childEdges: [], modifiedBy: childModifiers(saved)),
        startingAt: bodyIndex)
    }
  }

  /// Writes the commands of one canvas, the only ones that may read its size.
  private func writeDrawing(of commands: [RemoteGraphicsContext.Command])
    throws(RemoteEncodingError)
  {
    defer { canvasSize = nil }
    var paint: [Int32]? = nil
    for command in commands {
      let words = try paintWords(command)
      if words != paint {
        emit(.paintData(PaintData(words: words)))
        paint = words
      }
      emit(try drawOperation(command))
    }
  }

  private var bitmapIDs: [[UInt8]: Int32] = [:]

  /// The id of an inline PNG, declared once (`BitmapData`).
  func bitmapID(png: [UInt8], width: Int, height: Int) -> Int32 {
    if let id = bitmapIDs[png] { return id }
    let id = newDataID()
    typealias Layout = BitmapData.BitLayout
    let widthAndType =
      UInt32(width) << Layout.widthAndTypeWidthShift
      | UInt32(bitPattern: BitmapData.typePng8888) << Layout.widthAndTypeImageTypeShift
    let heightAndEncoding =
      UInt32(height) << Layout.heightAndEncodingHeightShift
      | UInt32(bitPattern: BitmapData.encodingInline) << Layout.heightAndEncodingBitmapEncodingShift
    declare(
      .bitmapData(
        BitmapData(
          imageId: id, widthAndType: Int32(bitPattern: widthAndType),
          heightAndEncoding: Int32(bitPattern: heightAndEncoding), bitmap: png)))
    bitmapIDs[png] = id
    return id
  }

  private var pathIDs: [RemotePath: Int32] = [:]

  /// The id of `path`, declared once (`PathData`) in pixels, with the non-zero winding rule.
  private func pathID(_ path: RemotePath) throws(RemoteEncodingError) -> Int32 {
    if let id = pathIDs[path] { return id }
    let words = try path.pathWords(scale: displayScale)
    let id = newDataID()
    let idAndWinding =
      UInt32(bitPattern: id) & PathData.BitLayout.idAndWindingPathIdMask
      | UInt32(bitPattern: PathData.winding) << PathData.BitLayout.idAndWindingWindingShift
    declare(
      .pathData(
        PathData(
          idAndWinding: Int32(bitPattern: idAndWinding),
          pathData: words)))
    pathIDs[path] = id
    return id
  }

  /// The id of one dimension of the open `CanvasContent`: a canvas's size without its padding.
  private func drawingSize(_ type: Int32, of drawingID: Int32) -> Int32 {
    let sizeID = newDataID()
    // Not a declaration: AndroidX finds only a component it has read (CoreDocument.java:1564-1572).
    emit(.componentValue(ComponentValue(type: type, componentId: drawingID, valueId: sizeID)))
    return sizeID
  }

  private func componentValue(_ type: Int32, _ componentID: Int32) -> Int32 {
    let id = newDataID()
    declare(.componentValue(ComponentValue(type: type, componentId: componentID, valueId: id)))
    return id
  }

  private func drawOperation(_ command: RemoteGraphicsContext.Command)
    throws(RemoteEncodingError) -> WireOperation
  {
    func box(_ rect: RemoteRect) throws(RemoteEncodingError) -> (Float, Float, Float, Float) {
      (
        try pixelWord(rect.origin.x), try pixelWord(rect.origin.y),
        try pixelWord(rect.origin.x, plus: rect.size.width),
        try pixelWord(rect.origin.y, plus: rect.size.height)
      )
    }
    switch command.shape.kind {
    case .rect(let rect):
      let (left, top, right, bottom) = try box(rect)
      return .drawRect(DrawRect(left: left, top: top, right: right, bottom: bottom))
    case .roundedRect(let rect, let cornerRadius):
      let (left, top, right, bottom) = try box(rect)
      let radius = try pixels(cornerRadius)
      return .drawRoundRect(
        DrawRoundRect(
          left: left, top: top, right: right, bottom: bottom, radiusX: radius, radiusY: radius))
    case .ellipse(let rect):
      let (left, top, right, bottom) = try box(rect)
      return .drawOval(DrawOval(left: left, top: top, right: right, bottom: bottom))
    case .circle(let center, let radius):
      return .drawCircle(
        DrawCircle(
          centerX: try pixelWord(center.x), centerY: try pixelWord(center.y),
          radius: try pixelWord(radius)))
    case .line(let start, let end):
      return .drawLine(
        DrawLine(
          x1: try pixelWord(start.x), y1: try pixelWord(start.y), x2: try pixelWord(end.x),
          y2: try pixelWord(end.y)))
    case .path(let path):
      return .drawPath(DrawPath(id: try pathID(path)))
    case .arc(let center, let radius, let startAngle, let sweep):
      return .drawArc(
        DrawArc(
          left: try pixelWord(center.x, minus: radius),
          top: try pixelWord(center.y, minus: radius),
          right: try pixelWord(center.x, plus: radius),
          bottom: try pixelWord(center.y, plus: radius),
          startAngle: try floatWord(startAngle), sweepAngle: try floatWord(sweep)))
    }
  }

  /// The `PaintData` words for `command`: its colour, style and stroke width, anti-aliased.
  private func paintWords(_ command: RemoteGraphicsContext.Command)
    throws(RemoteEncodingError) -> [Int32]
  {
    func inline(_ tag: Int32, _ value: Int32) -> Int32 {
      tag | value << PaintCommandTags.inlineValueShift
    }
    var words: [Int32] = []
    switch try color(command.color) {
    case .literal(let argb): words += [PaintCommandTags.color, argb]
    case .id(let id): words += [PaintCommandTags.colorId, id]
    }
    switch command.style {
    case .fill:
      words.append(inline(PaintCommandTags.style, PaintConstants.styleFill))
    case .stroke(let lineWidth, let cap, let join):
      words.append(inline(PaintCommandTags.style, PaintConstants.styleStroke))
      words += [
        PaintCommandTags.strokeWidth, Int32(bitPattern: try pixels(lineWidth).bitPattern),
      ]
      // Always written: a paint's state carries over from the previous draw, so a default stroke
      // after a round one would otherwise keep its round caps.
      words.append(inline(PaintCommandTags.strokeCap, cap.wire))
      words.append(inline(PaintCommandTags.strokeJoin, join.wire))
    }
    words.append(inline(PaintCommandTags.antiAlias, 1))
    return words
  }

  // MARK: - Modifiers

  private func writeModifiers(_ modifiers: [RemoteModifierElement]) throws(RemoteEncodingError) {
    // One operation for all of them: AndroidX applies each ComponentVisibility's value when its
    // variable changes (ComponentVisibilityOperation.java:131-145 at AndroidX eea249910d72), so
    // the latest would win.
    let visibilities = modifiers.map(RemoteComponentVisibility.visibility(of:))
    var unwrittenVisibility = RemoteComponentVisibility.combining(visibilities.compactMap { $0 })
    var semantics = Semantics()
    for (modifier, modifierVisibility) in zip(modifiers, visibilities) {
      if semantics.absorb(modifier) { continue }
      if case .tap = modifier { semantics.isClickable = true }
      guard modifierVisibility != nil else {
        try write(modifier)
        continue
      }
      if let combined = unwrittenVisibility {
        emit(
          .componentVisibilityOperation(
            ComponentVisibilityOperation(visibilityId: try intID(combined.node))))
      }
      unwrittenVisibility = nil
    }
    if let operation = try semantics.operation(self) { emit(operation) }
  }

  /// A rounded background's colour and corner radius, in pixels.
  struct DrawBehind {
    let color: RemoteColor
    let cornerRadius: Float
  }

  /// A component's drawing behind its children, in AndroidX's `drawWithContent` shape:
  /// `CanvasOperations`, the component's size bound to its `LayoutContent`, each background as a
  /// `DrawRoundRect` over that size, then `DrawContent` where the children are drawn.
  private func writeDrawBehind(_ drawBehinds: [DrawBehind], contentID: Int32)
    throws(RemoteEncodingError)
  {
    guard !drawBehinds.isEmpty else { return }
    emit(.canvasOperations(CanvasOperations()))
    let width = RemoteFloat(node: .declared(componentValue(ComponentValue.width, contentID)))
    let height = RemoteFloat(node: .declared(componentValue(ComponentValue.height, contentID)))
    var paint: [Int32]? = nil
    for drawBehind in drawBehinds {
      let words = try paintWords(
        RemoteGraphicsContext.Command(
          shape: .rect(RemoteRect(x: 0, y: 0, width: 0, height: 0)), color: drawBehind.color,
          style: .fill))
      if words != paint {
        emit(.paintData(PaintData(words: words)))
        paint = words
      }
      emit(
        .drawRoundRect(
          DrawRoundRect(
            left: 0, top: 0, right: try floatWord(width), bottom: try floatWord(height),
            radiusX: drawBehind.cornerRadius, radiusY: drawBehind.cornerRadius)))
    }
    emit(.drawContent(DrawContent()))
    emit(.containerEnd(ContainerEnd()))
  }

  /// A width's or a height's type and value; `exact` and `fill` are that operation's own types.
  private func dimension(
    _ length: RemoteModifierElement.Length, exact: Int32, fill: Int32
  ) throws(RemoteEncodingError) -> (type: Int32, value: Float) {
    switch length {
    case .exact(let points): (exact, try pixelWord(points))
    case .fill(let fraction): (fill, try Self.finite(Float(fraction)))
    }
  }

  private func write(_ modifier: RemoteModifierElement) throws(RemoteEncodingError) {
    switch modifier {
    case .frame(let width, let height, _, _):
      if let width {
        let (type, value) = try dimension(
          width, exact: WidthModifierOperation.exact, fill: WidthModifierOperation.fill)
        emit(.widthModifierOperation(WidthModifierOperation(type: type, value: value)))
      }
      if let height {
        let (type, value) = try dimension(
          height, exact: HeightModifierOperation.exact, fill: HeightModifierOperation.fill)
        emit(.heightModifierOperation(HeightModifierOperation(type: type, value: value)))
      }
    case .flexWeight(let weight):
      guard weight > 0, weight.isFinite else {
        throw RemoteEncodingError.invalidFlexWeight(weight)
      }
      // Only a stack's builder accepts a flex-weighted view; elsewhere it is a plain spacer's,
      // which takes what it is offered.
      switch Self.stackAxisIsWidth(parents.last?.kind) {
      case true?:
        emit(
          .widthModifierOperation(
            WidthModifierOperation(type: WidthModifierOperation.weight, value: Float(weight))))
      case false?:
        emit(
          .heightModifierOperation(
            HeightModifierOperation(type: HeightModifierOperation.weight, value: Float(weight))))
      case nil:
        try write(.frame(width: .fill(1), height: .fill(1)))
      }
    case .minimumSize(let width, let height):
      // AndroidX's `widthIn` writes an open maximum as the largest float (`WidthInModifier.kt:34`
      // at eea249910d72), never the schema's -1.
      let openMaximum = Float.greatestFiniteMagnitude
      if let width {
        emit(
          .widthInModifierOperation(
            WidthInModifierOperation(min: try pixelWord(width), max: openMaximum)))
      }
      if let height {
        emit(
          .heightInModifierOperation(
            HeightInModifierOperation(min: try pixelWord(height), max: openMaximum)))
      }
    case .themePadding: preconditionFailure("a theme's padding is resolved where it is written")
    case .padding(let insets):
      emit(
        .paddingModifierOperation(
          PaddingModifierOperation(
            left: try pixelWord(insets.leading), top: try pixelWord(insets.top),
            right: try pixelWord(insets.trailing), bottom: try pixelWord(insets.bottom))))
    case .background(let color, let shape):
      if shape != .rectangle { try write(.clip(shape)) }
      let (flags, colorID, channels) = try colorFields(
        color,
        colorRefFlag: BackgroundModifierOperation.colorRef)
      emit(
        .backgroundModifierOperation(
          BackgroundModifierOperation(
            flags: flags, colorId: colorID, r: channels.red, g: channels.green, b: channels.blue,
            a: channels.alpha, shapeType: BackgroundModifierOperation.rectangle)))
    case .border(let color, let width, let cornerRadius):
      let (flags, colorID, channels) = try colorFields(
        color,
        colorRefFlag: BorderModifierOperation.colorRef)
      emit(
        .borderModifierOperation(
          BorderModifierOperation(
            flags: flags, colorId: colorID, reserve1: BorderModifierOperation.version1,
            borderWidth: try pixels(width), roundedCorner: try pixels(cornerRadius),
            r: channels.red,
            g: channels.green, b: channels.blue, a: channels.alpha,
            // The radius is read only for a rounded rectangle: written as a rectangle, it is
            // ignored.
            shapeType: cornerRadius > 0
              ? BorderModifierOperation.roundedRectangle : BorderModifierOperation.rectangle)))
    case .clip(let shape):
      switch shape {
      case .rectangle:
        emit(.clipRectModifierOperation(ClipRectModifierOperation()))
      case .roundedCorners(let topLeading, let topTrailing, let bottomLeading, let bottomTrailing):
        emit(
          .roundedClipRectModifierOperation(
            RoundedClipRectModifierOperation(
              topStart: try pixels(topLeading), topEnd: try pixels(topTrailing),
              bottomStart: try pixels(bottomLeading), bottomEnd: try pixels(bottomTrailing))))
      }
    case .offset(let x, let y):
      emit(
        .offsetModifierOperation(
          OffsetModifierOperation(x: try pixelWord(x), y: try pixelWord(y))))
    case .zIndex(let value):
      emit(.zIndexModifierOperation(ZIndexModifierOperation(value: try Self.finite(Float(value)))))
    case .visibility, .visibilityVariable, .visibleIf:
      preconditionFailure("visibility modifiers merge into one ComponentVisibility")
    case .tap(let actions, _):
      // Resolve every id first: a declaration never lands inside the click container, but the
      // ids it needs must exist before the actions are emitted.
      let resolved = try actions.map { (action) throws(RemoteEncodingError) -> WireOperation? in
        try self.operation(action)
      }
      emit(.clickModifier(ClickModifier()))
      for case let operation? in resolved { emit(operation) }
      emit(.containerEnd(ContainerEnd()))
    case .scroll(let scroll):
      try writeScroll(scroll)
    case .accessibilityLabel, .accessibilityValue, .accessibilityRole, .accessibilityChildren:
      preconditionFailure("accessibility modifiers merge into one CoreSemantics")
    }
  }

  /// A colour's fields in a background or border modifier: literal channels, or the colour-id
  /// flag (`colorRefFlag`, the operation's own) and the id.
  private func colorFields(_ color: RemoteColor, colorRefFlag: Int32) throws(RemoteEncodingError)
    -> (
      flags: Int32, colorID: Int32,
      channels: (red: Float, green: Float, blue: Float, alpha: Float)
    )
  {
    // A hierarchical style is the foreground it is drawn under: resolved first, so a literal
    // keeps its exact components.
    let color = color.resolved(against: environment.foregroundStyle)
    switch try self.color(color) {
    case .literal:
      guard case .fixed(let value) = color.storage else { preconditionFailure() }
      return (
        0, 0, (Float(value.red), Float(value.green), Float(value.blue), Float(value.clampedOpacity))
      )
    case .id(let id):
      return (colorRefFlag, id, (0, 0, 0, 0))
    }
  }

  /// The operation `action` writes, or `nil` for a write SwiftUI drops.
  private func operation(_ action: RemoteAction) throws(RemoteEncodingError) -> WireOperation? {
    switch action.kind {
    case .host(let id):
      return .hostAction(HostAction(actionId: try Self.int32(id)))
    case .hostNamed(let name, let value):
      let nameID = textID(ByteExactText(name))
      let type: Int32
      let valueID: Int32
      switch value {
      case .none: (type, valueID) = (HostNamedAction.noneType, IdEncoding.noId)
      case .float(let float):
        (type, valueID) = (HostNamedAction.floatType, try floatID(float))
        if hasParts { try Self.refuseParts(of: float.node) }
      case .int(let int): (type, valueID) = (HostNamedAction.intType, try intID(int))
      case .string(let string):
        (type, valueID) = (HostNamedAction.stringType, try stringID(string))
        if hasParts { try Self.refuseParts(of: string.node) }
      }
      return .hostNamedAction(HostNamedAction(textId: nameID, type: type, valueId: valueID))
    case .setDouble(let variable, let value):
      return .valueFloatChangeActionOperation(
        ValueFloatChangeActionOperation(
          targetValueId: try floatID(RemoteFloat(variable).node),
          value: try Self.finite(Float(value))))
    case .setInt(let variable, let value):
      return .valueIntegerChangeActionOperation(
        ValueIntegerChangeActionOperation(
          targetValueId: try intID(variable), value: try Self.int32(value)))
    case .setVisibility(let variable, let value):
      return .valueIntegerChangeActionOperation(
        ValueIntegerChangeActionOperation(targetValueId: try intID(variable), value: value.wire))
    case .setBool(let variable, let value):
      return .valueIntegerChangeActionOperation(
        ValueIntegerChangeActionOperation(
          targetValueId: try intID(RemoteBool(variable).int.node), value: value ? 1 : 0))
    case .toggle(let variable):
      let current = RemoteBool(variable)
      return .valueIntegerExpressionChangeActionOperation(
        ValueIntegerExpressionChangeActionOperation(
          targetValueId: Self.longID(try intID(current.int.node)),
          valueExpressionId: Self.longID(try intID((!current).int.node))))
    case .setDoubleTo(let variable, let value):
      return try floatChange(of: RemoteFloat(variable).node, to: value)
    case .setFloatState(let target, let newValue):
      return try floatChange(of: target, to: newValue)
    case .setIntTo(let variable, let value):
      let target = try intID(variable)
      if case .constant(let constant) = value.node {
        return .valueIntegerChangeActionOperation(
          ValueIntegerChangeActionOperation(targetValueId: target, value: try Self.int32(constant)))
      }
      return .valueIntegerExpressionChangeActionOperation(
        ValueIntegerExpressionChangeActionOperation(
          targetValueId: Self.longID(target),
          valueExpressionId: Self.longID(try intExpressionID(value.node)))
      )
    case .setString(let variable, let value):
      return try stringChange(of: RemoteString(variable).node, to: value)
    case .setStringState(let target, let newText):
      return try stringChange(of: target, to: newText)
    case .droppedStateWrite:
      return nil
    }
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
  private static func refuseParts(of node: RemoteFloat.Node) throws(RemoteEncodingError) {
    let terms = try wordCount(of: node)
    guard terms <= WireLimits.maxExpressionSize else {
      throw RemoteEncodingError.expressionTooLong(terms: terms, limit: WireLimits.maxExpressionSize)
    }
  }

  private static func refuseParts(of node: RemoteInt.Node) throws(RemoteEncodingError) {
    switch node {
    case .constant, .variable, .state: break
    case .floatView(let float): try refuseParts(of: float)
    case .unary(_, let operand): try refuseParts(of: operand)
    case .binary(_, let lhs, let rhs):
      try refuseParts(of: lhs)
      try refuseParts(of: rhs)
    }
  }

  private static func refuseParts(of node: RemoteString.Node) throws(RemoteEncodingError) {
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

  private var floatReferenceExpressionIDs: [RemoteFloat.Node: Int32] = [:]

  /// The id of an `IntegerExpression` for `node`, as an action's source must be: a variable is
  /// wrapped in a one-word expression that reads it.
  private func intExpressionID(_ node: RemoteInt.Node) throws(RemoteEncodingError) -> Int32 {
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

  private var intReferenceExpressionIDs: [RemoteInt.Node: Int32] = [:]

  private func floatID(_ value: RemoteFloat) throws(RemoteEncodingError) -> Int32 {
    try floatID(value.node)
  }

  /// The accessibility modifiers on one view, merged into the one `CoreSemantics` it carries.
  private struct Semantics {
    var label: RemoteString?
    var value: RemoteString?
    var role: RemoteAccessibilityRole?
    var children: RemoteAccessibilityChildBehavior?
    /// Whether the view also has a tap: semantics written for it say it is clickable.
    var isClickable = false

    /// Takes `modifier` if it is an accessibility one. The outermost of each kind wins, as the
    /// last one applied does in SwiftUI.
    mutating func absorb(_ modifier: RemoteModifierElement) -> Bool {
      switch modifier {
      case .accessibilityLabel(let text): label = label ?? text
      case .accessibilityValue(let text): value = value ?? text
      case .accessibilityRole(let kind): role = role ?? kind
      case .accessibilityChildren(let behavior): children = children ?? behavior
      default: return false
      }
      return true
    }

    func operation(_ writer: RemoteWriter) throws(RemoteEncodingError) -> WireOperation? {
      guard label != nil || value != nil || role != nil || children != nil else { return nil }
      // AndroidX writes 0 for a text it does not set, and "no role" as `ROLE_NONE`.
      let labelID = try label.map { text throws(RemoteEncodingError) in try writer.stringID(text) }
      let valueID = try value.map { text throws(RemoteEncodingError) in try writer.stringID(text) }
      return .coreSemantics(
        CoreSemantics(
          contentDescriptionId: labelID ?? 0,
          role: UInt8(truncatingIfNeeded: role?.wire ?? CoreSemantics.roleNone),
          textId: 0, stateDescriptionId: valueID ?? 0,
          mode: UInt8(truncatingIfNeeded: (children ?? .contain).wire),
          enabled: true, clickable: isClickable))
    }
  }
}

extension RemoteEdgeInsets {
  fileprivate func sides(alongWidth: Bool) -> (start: RemoteFloat, end: RemoteFloat) {
    alongWidth ? (leading, trailing) : (top, bottom)
  }
}

extension RemoteFloat {
  fileprivate func adding(points: Double) -> RemoteFloat {
    points == 0 ? self : self + RemoteFloat(points)
  }
}
