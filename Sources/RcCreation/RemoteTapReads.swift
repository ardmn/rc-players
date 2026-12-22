/// Refuses a tap action that reads or writes a value another tap action writes, where the players
/// differ: AndroidX copies a computed text as last drawn (AndroidRemoteContext.java:560-562) and
/// runs a view's tap modifiers in a different order than ours.
enum RemoteTapReads {
  /// What an action writes or reads: a variable (one name space for every type) or a state's
  /// storage. Equality is the storage's: a state's owner and wire id, not where it was declared.
  private struct Key: Hashable {
    private enum Storage: Hashable {
      case variable(String)
      case state(owner: RemoteStateOwner, wireID: Int32)
    }

    private let storage: Storage
    /// What an error calls the key; left out of equality.
    let name: String

    static func variable(_ name: String) -> Key { Key(storage: .variable(name), name: name) }

    static func state(_ slot: RemoteStateSlot) -> Key {
      Key(storage: .state(owner: slot.owner, wireID: slot.wireID), name: slot.declaredAt)
    }

    static func == (lhs: Key, rhs: Key) -> Bool { lhs.storage == rhs.storage }

    func hash(into hasher: inout Hasher) { hasher.combine(storage) }
  }

  /// Throws when an action reads or writes a key another tap modifier of the view writes, or,
  /// through a computed text, reads a key an earlier action of its own modifier wrote.
  static func check(_ modifiers: [RemoteModifierElement]) throws(RemoteEncodingError) {
    let actions = modifiers.enumerated().flatMap {
      tap, modifier -> [(tap: Int, action: RemoteAction)] in
      if case .tap(let actions) = modifier { actions.map { (tap: tap, action: $0) } } else { [] }
    }
    let tapsWriting = Dictionary(
      actions.flatMap { entry in writes(of: entry.action).map { ($0, Set([entry.tap])) } },
      uniquingKeysWith: { $0.union($1) })
    var writtenByTap: [Int: Set<Key>] = [:]  // lint-ok: mutated through the subscript
    for (index, entry) in actions.enumerated() {
      let written = writes(of: entry.action)
      let ofAnotherTap = (reads(of: entry.action) + written).first {  // lint-ok: few keys
        !(tapsWriting[$0] ?? []).isSubset(of: [entry.tap])
      }
      let ofAnEarlierAction = computedTextReads(of: entry.action).first {  // lint-ok: few keys
        writtenByTap[entry.tap, default: []].contains($0)
      }
      if let key = ofAnotherTap ?? ofAnEarlierAction {
        throw .tapTouchesAKeyAnotherActionWrites(name: key.name, action: index)
      }
      writtenByTap[entry.tap, default: []].formUnion(written)
    }
  }

  private static func writes(of action: RemoteAction) -> [Key] {
    switch action.kind {
    case .setDouble(let variable, _): [.variable(variable.name)]
    case .setInt(let variable, _): [.variable(variable.name)]
    case .setString(let variable, _): [.variable(variable.name)]
    case .setVisibility(let variable, _): [.variable(variable.name)]
    case .setBool(let variable, _), .toggle(let variable): [.variable(variable.name)]
    case .setDoubleTo(let variable, _): [.variable(variable.name)]
    case .setIntTo(let target, _): Keys.deep.of(target)
    case .setFloatState(let target, _): Keys.deep.of(target)
    case .setStringTo(let target, _), .setStringState(let target, _): Keys.deep.of(target)
    case .host, .hostNamed, .droppedStateWrite: []
    }
  }

  private static func reads(of action: RemoteAction) -> [Key] {
    switch action.kind {
    case .toggle(let variable): [.variable(variable.name)]
    case .hostNamed(_, .int(let variable)): [.variable(variable.name)]
    case .setDoubleTo(_, let source), .setFloatState(_, let source),
      .hostNamed(_, .float(let source)):
      Keys.deep.of(source.node)
    case .setIntTo(_, let source): Keys.deep.of(source.node)
    case .setStringTo(_, let source), .hostNamed(_, .string(let source)):
      Keys.deep.of(source.node)
    default: []
    }
  }

  /// The keys a computed text reads directly; a number or Bool expression is read by its stored
  /// id, as of the last frame, on every player.
  private static func computedTextReads(of action: RemoteAction) -> [Key] {
    switch action.kind {
    case .setStringTo(_, let source), .hostNamed(_, .string(let source)):
      switch source.node {
      case .constant, .variable, .state: []
      default: Keys.direct.of(source.node)
      }
    default: []
    }
  }

  /// The keys under an expression; `throughExpressions` also descends into operators and ids.
  private struct Keys {
    static let direct = Keys(throughExpressions: false)
    static let deep = Keys(throughExpressions: true)

    let throughExpressions: Bool

    func of(_ node: RemoteString.Node) -> [Key] {
      switch node {
      case .constant: []
      case .variable(let name, _): [.variable(name)]
      case .state(let slot): [.state(slot)]
      case .number(let number, _, _, _): of(number)
      case .concatenation(let first, let second): of(first) + of(second)
      case .select(let condition, let ifTrue, let ifFalse): of(condition) + of(ifTrue) + of(ifFalse)
      }
    }

    func of(_ node: RemoteFloat.Node) -> [Key] {
      switch node {
      case .variable(let name, _): [.variable(name)]
      case .state(let slot): [.state(slot)]
      case .integerView(let integer): of(integer)
      case .unary(_, let operand) where throughExpressions: of(operand)
      case .binary(_, let first, let second) where throughExpressions: of(first) + of(second)
      default: []
      }
    }

    func of(_ node: RemoteInt.Node) -> [Key] {
      switch node {
      case .variable(let name, _): [.variable(name)]
      case .state(let slot): [.state(slot)]
      case .floatView(let operand) where throughExpressions: of(operand)
      case .unary(_, let operand) where throughExpressions: of(operand)
      case .byID(let operand) where throughExpressions: of(operand)
      case .binary(_, let first, let second) where throughExpressions: of(first) + of(second)
      default: []
      }
    }
  }
}

extension RemoteEncodingError {
  /// A tap action reads or writes `name` (a variable, or a state's `file:line`) that another tap
  /// action writes, and the players would disagree on the result. `action` indexes the view's tap
  /// actions, outermost modifier first.
  static func tapTouchesAKeyAnotherActionWrites(name: String, action: Int) -> Self {
    .unsupportedContent(
      "Tap action \(action) reads or writes \(name), which another tap action writes; "
        + "write it in its own tap, or show the value with RemoteText")
  }
}
