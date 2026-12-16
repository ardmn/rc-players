import Foundation

struct ParsedTextFromFloat {
  let outputID: Int
  let value: UInt32
  let digitsBefore: Int
  let digitsAfter: Int
  let flags: Int
}

struct ParsedTextMerge {
  let outputID: Int
  let leftID: Int
  let rightID: Int
}

struct ParsedTextLookupInt {
  let outputID: Int
  let listID: Int
  let indexID: Int
}

struct ParsedTextLookup {
  let outputID: Int
  let listID: Int
  let index: UInt32
}

struct ParsedTextTransform {
  let outputID: Int
  let textID: Int
  let start: UInt32
  let length: UInt32
  let operation: Int
}

enum ParsedTextOperation {
  case fromFloat(ParsedTextFromFloat)
  case merge(ParsedTextMerge)
  case lookupInt(ParsedTextLookupInt)
  case lookup(ParsedTextLookup)
  case transform(ParsedTextTransform)
  /// `TEXT_SUBTEXT`: a slice by UTF-16 offset, where a length of -1 means "to the end".
  case subtext(ParsedTextTransform)

  /// The text the operation writes.
  var outputID: Int {
    switch self {
    case .fromFloat(let conversion): conversion.outputID
    case .merge(let merge): merge.outputID
    case .lookupInt(let lookup): lookup.outputID
    case .lookup(let lookup): lookup.outputID
    case .transform(let transform), .subtext(let transform): transform.outputID
    }
  }

  /// The texts the operation reads (`RcPlayerState.textInputs`): a lookup reads every text its
  /// list names, as any of them may be the one picked.
  func textInputs(idLists: [Int: [Int]]) -> [Int] {
    switch self {
    case .fromFloat: []
    case .merge(let merge): [merge.leftID, merge.rightID]
    case .lookupInt(let lookup): idLists[lookup.listID] ?? []
    case .lookup(let lookup): idLists[lookup.listID] ?? []
    case .transform(let transform), .subtext(let transform): [transform.textID]
    }
  }

  /// The numbers the operation reads: a lookup's index, a conversion's value, a range's bounds.
  var numberInputs: [Int] {
    switch self {
    case .fromFloat(let conversion):
      [conversion.value].compactMap(NativeSwiftFloatExpression.referenceID)
    case .merge: []
    case .lookupInt(let lookup): [lookup.indexID]
    case .lookup(let lookup): [lookup.index].compactMap(NativeSwiftFloatExpression.referenceID)
    case .transform(let transform), .subtext(let transform):
      [transform.start, transform.length].compactMap(NativeSwiftFloatExpression.referenceID)
    }
  }
}

/// `ID_LOOKUP`: the id at a (computed) index of an id list, published as an integer.
struct ParsedIdLookup {
  let outputID: Int
  let listID: Int
  let index: UInt32
}

/// A float the host-independent text attributes publish: `TEXT_LENGTH`, and `ATTRIBUTE_TEXT`'s
/// length selector. The bounds selectors need the host's text metrics and are not in this list.
struct ParsedTextLength {
  let outputID: Int
  let textID: Int
}

/// `TEXT_STYLE` and `CoreText`'s shared sparse property vocabulary, as decoded.
struct ParsedTextProperties {
  var integers: [Int: Int] = [:]
  var floats: [Int: UInt32] = [:]
  /// The font-axis arrays, by property: tag text ids for `fontAxis`, float words for
  /// `fontAxisValues`. A style's array replaces its parent's whole, as AndroidX's does.
  var arrays: [Int: [Int]] = [:]
}

struct ParsedText {
  let textID: Int
  let colorARGB: UInt32
  let colorID: Int?
  let sizeWord: UInt32
  let style: Int
  let weightWord: UInt32
  let familyID: Int
  let alignment: NativeSwiftTextAlignment
  let overflow: Int
  let maximumLines: Int
  /// `CoreText`'s autosize flag and the font-size range it searches, as float words so a variable
  /// resolves with the frame's values. Nil when the component does not autosize.
  var autosize: (minimumWord: UInt32?, maximumWord: UInt32?)? = nil
  /// `CoreText`'s font settings: the text ids of the tags and, index for index, the float words of
  /// their values. Remote Compose writes variation axes and layout features into this one list;
  /// `NativeSwiftFontSettings` tells them apart.
  var fontSettingTagIDs: [Int] = []
  var fontSettingValueWords: [UInt32] = []
}

/// An operation an action runs again for a copied text (`RcPlayerState.actionProducers`).
enum ParsedActionProducer {
  case text(ParsedTextOperation)
  case integer(ParsedIntegerExpression)
  case float(ParsedFloatExpression)

  /// The ids this producer must read as current to compute again; a text's numbers count only
  /// when `withNumbers`, at action time.
  func inputIDs(idLists: [Int: [Int]], withNumbers: Bool) -> [Int] {
    switch self {
    case .text(let operation):
      operation.textInputs(idLists: idLists) + (withNumbers ? operation.numberInputs : [])
    case .integer(let expression): expression.inputIDs
    case .float(let expression): expression.inputIDs
    }
  }
}

/// Numbers an action computed for one text, which it never writes back to the session.
struct NativeSwiftScratchNumbers {
  private(set) var floats: [Int: Float] = [:]
  private(set) var integers: [Int: Int] = [:]

  /// Stores both views, as `writeFloatViews` publishes them.
  mutating func store(float value: Float, at id: Int) {
    floats[id] = value
    integers[id] = nativeSwiftIntegerView(value)
  }

  mutating func store(integer value: Int, at id: Int) {
    integers[id] = value
    floats[id] = Float(value)
  }
}

/// The graph an action recomputes a copied text over (`RcActionReplay`). A node is recomputed only
/// if it is its id's sole writer, runs every frame, is pure and in no cycle, and reads replayable
/// or unwritten ids; any other keeps the frame's value.
enum NativeSwiftActionReplay {
  /// The replayable producers by the id they write.
  ///
  /// - Parameter scopedOutputs: ids written in a body that may skip frames, or declared twice.
  static func producers(
    texts: [ParsedTextOperation], idLists: [Int: [Int]],
    integerExpressions: [Int: ParsedIntegerExpression],
    floatExpressions: [Int: ParsedFloatExpression], excluding scopedOutputs: Set<Int>
  ) -> [Int: ParsedActionProducer] {
    let textWriters = Dictionary(grouping: texts, by: \.outputID)
    func producer(of id: Int) -> ParsedActionProducer? {
      let textWriterCount = textWriters[id]?.count ?? 0
      let numberWriterCount =
        (integerExpressions[id] == nil ? 0 : 1) + (floatExpressions[id] == nil ? 0 : 1)
      guard textWriterCount + numberWriterCount == 1 else { return nil }
      if let operation = textWriters[id]?.first { return .text(operation) }
      if let expression = integerExpressions[id] { return .integer(expression) }
      if let expression = floatExpressions[id], expression.animationWords == nil,
        NativeSwiftFloatExpression.isPure(expression.words)
      {
        return .float(expression)
      }
      return nil
    }
    func required(_ id: Int) -> [Int]? {
      guard !scopedOutputs.contains(id), let producer = producer(of: id) else { return nil }
      return producer.inputIDs(idLists: idLists, withNumbers: false)
    }
    let candidates = Set(textWriters.keys).union(integerExpressions.keys)
      .union(floatExpressions.keys)
    let writtenIDs = candidates.union(scopedOutputs)
    let replayableIDs = replayable(candidates, isWritten: writtenIDs.contains, required: required)
    return replayableIDs.reduce(into: [:]) { producers, outputID in
      producers[outputID] = producer(of: outputID)
    }
  }

  /// `root` and the nodes it reads through `node`, inputs first, each once; an id `node` has none
  /// for is skipped. `node` runs once per id, however often lists name it.
  static func inputsFirst<Node>(
    _ root: Int, node: (Int) -> (node: Node, reads: [Int])?
  ) -> [(id: Int, node: Node)] {
    var order: [(id: Int, node: Node)] = []
    var visited: Set<Int> = []
    var pending: [(id: Int, node: Node?)] = [(root, nil)]
    while let (pendingID, readNode) = pending.popLast() {
      if let readNode {
        order.append((pendingID, readNode))
      } else if visited.insert(pendingID).inserted, let (found, reads) = node(pendingID) {
        pending.append((pendingID, found))
        pending += reads.filter { !visited.contains($0) }.map { ($0, nil) }
      }
    }
    return order
  }

  /// The ids among `candidates` whose required inputs are unwritten or replayable, in no cycle.
  /// Iterative, O(nodes + inputs), as a document may chain many operations.
  static func replayable(
    _ candidates: Set<Int>, isWritten: (Int) -> Bool, required: (Int) -> [Int]?
  ) -> Set<Int> {
    var isReplayable: [Int: Bool] = [:]
    for root in candidates where isReplayable[root] == nil {
      var stack: [(id: Int, expanded: Bool)] = [(root, false)]
      var onPath: Set<Int> = []
      while let (id, expanded) = stack.popLast() {
        if !isWritten(id) {
          isReplayable[id] = true
          continue
        }
        if isReplayable[id] != nil { continue }
        guard let reads = required(id) else {
          isReplayable[id] = false
          continue
        }
        if expanded {
          onPath.remove(id)
          isReplayable[id] = reads.allSatisfy { isReplayable[$0] == true }
          continue
        }
        // An operation met again on its own path is in a cycle.
        if onPath.contains(id) {
          isReplayable[id] = false
          continue
        }
        onPath.insert(id)
        stack.append((id, true))
        for input in reads where isReplayable[input] == nil { stack.append((input, false)) }
      }
    }
    return candidates.filter { isReplayable[$0] == true }
  }
}
