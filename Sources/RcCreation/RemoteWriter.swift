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
  /// `displayScale` as a factor of live numbers, made once.
  private lazy var scaleFactor = RemoteFloat(displayScale)
  private(set) var declarations: [WireOperation] = []
  var body: [WireOperation] = []
  /// The stacks that a box centres, by the id of the box's `LayoutContent`, which they follow in the
  /// document. Put into `body` at once, each would move all that it holds.
  var centredStacks: [Int32: [WireOperation]] = [:]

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
  var textIDs: [ByteExactText: Int32] = [:]
  var floatIDs: [RemoteFloat.Node: Int32] = [:]
  var stringIDs: [RemoteString.Node: Int32] = [:]
  var intIDs: [Int32: Int32] = [:]
  var intNodeIDs: [RemoteInt.Node: Int32] = [:]
  var colorIDs: [RemoteColor.Storage: Int32] = [:]
  var bitmapIDs: [[UInt8]: Int32] = [:]
  var pathIDs: [RemotePath: Int32] = [:]
  /// The declared expressions by the bits of their words. Nil until one is written in parts: only
  /// then can two have the same words.
  var partIDs: [[UInt32]: Int32]?
  var floatReferenceExpressionIDs: [RemoteFloat.Node: Int32] = [:]
  var intReferenceExpressionIDs: [RemoteInt.Node: Int32] = [:]
  /// Each scroll position's ids, and the positions a scroll view has been written with.
  var scrollPositions: [RemoteScrollPosition: ScrollIDs] = [:]
  var scrolledPositions: Set<RemoteScrollPosition> = []
  /// Each variable's declared id, by name.
  var variableIDs: [String: Int32] = [:]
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
  @exclusivity(unchecked) var parents: [OpenComponent] = []
  /// How many children share each open row's or column's leftover space, as SwiftUI counts them.
  var stackFlexibleMembers: [Int] = []
  /// The size of the canvas being drawn, as the ids of its `ComponentValue`s.
  var canvasSize: (width: Int32, height: Int32)?

  /// A component whose children are being written.
  struct OpenComponent {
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
  func emit(_ operation: WireOperation) { body.append(operation) }

  /// `points` in pixels, refused if it is not finite: a NaN on the wire reads as a variable id.
  func pixels(_ points: Double) throws(RemoteEncodingError) -> Float {
    try Self.finite(Float(points) * displayScale)
  }

  /// `value` as a wire integer, refused if it does not fit in 32 bits.
  static func int32(_ value: Int) throws(RemoteEncodingError) -> Int32 {
    guard let narrowed = Int32(exactly: value) else {
      throw RemoteEncodingError.integerOutOfRange(value)
    }
    return narrowed
  }

  /// `value`, refused if it is a NaN or an infinity. A NaN word on the wire is a reference to a
  /// variable, so a NaN constant would silently read some other value.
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
}
