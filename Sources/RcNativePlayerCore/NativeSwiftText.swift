import Foundation

struct ParsedTextFromFloat {
  let wireOffset: Int
  let outputID: Int
  let value: UInt32
  let digitsBefore: Int
  let digitsAfter: Int
  let flags: Int
}

struct ParsedTextMerge {
  let wireOffset: Int
  let outputID: Int
  let leftID: Int
  let rightID: Int
}

struct ParsedTextLookupInt {
  let wireOffset: Int
  let outputID: Int
  let listID: Int
  let indexID: Int
}

struct ParsedTextLookup {
  let wireOffset: Int
  let outputID: Int
  let listID: Int
  let index: UInt32
}

struct ParsedTextTransform {
  let wireOffset: Int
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
  case dataMapLookup(ParsedDataMapLookup)
  case transform(ParsedTextTransform)
  /// `TEXT_SUBTEXT`: a slice by UTF-16 offset, where a length of -1 means "to the end".
  case subtext(ParsedTextTransform)

  /// Distinguishes wire occurrences, even when two writers have the same operands and output.
  var wireOffset: Int {
    switch self {
    case .fromFloat(let conversion): conversion.wireOffset
    case .merge(let merge): merge.wireOffset
    case .lookupInt(let lookup): lookup.wireOffset
    case .lookup(let lookup): lookup.wireOffset
    case .dataMapLookup(let lookup): lookup.offset
    case .transform(let transform), .subtext(let transform): transform.wireOffset
    }
  }

  /// The text the operation writes.
  var outputID: Int {
    switch self {
    case .fromFloat(let conversion): conversion.outputID
    case .merge(let merge): merge.outputID
    case .lookupInt(let lookup): lookup.outputID
    case .lookup(let lookup): lookup.outputID
    case .dataMapLookup(let lookup): lookup.outputID
    case .transform(let transform), .subtext(let transform): transform.outputID
    }
  }

  /// Operations an action can rerun (`RcPlayerState.textProducers`): a text's sole writer whose
  /// inputs are constant or rerunnable. O(operations + inputs), iterative for deep chains.
  ///
  /// - Parameter scopedOutputs: texts written in a body that may skip frames; never rerunnable.
  static func producers(
    of operations: [ParsedTextOperation], idLists: [Int: [Int]], excluding scopedOutputs: Set<Int>
  ) -> [Int: ParsedTextOperation] {
    var writersByOutput: [Int: [ParsedTextOperation]] = [:]
    for operation in operations {
      writersByOutput[operation.outputID, default: []].append(operation)
    }
    var isReplayable: [Int: Bool] = [:]
    for root in writersByOutput.keys where isReplayable[root] == nil {
      // An id met again on the path is a cycle: it and every id reading it are ruled out.
      var stack: [(id: Int, expanded: Bool)] = [(root, false)]
      var onPath: Set<Int> = []
      while let (id, expanded) = stack.popLast() {
        guard let writers = writersByOutput[id] else {
          isReplayable[id] = true
          continue
        }
        if isReplayable[id] != nil { continue }
        guard writers.count == 1, !scopedOutputs.contains(id), let operation = writers.first else {
          isReplayable[id] = false
          continue
        }
        let inputs = operation.textInputs(idLists: idLists)
        if expanded {
          onPath.remove(id)
          isReplayable[id] = inputs.allSatisfy { $0 != id && isReplayable[$0] == true }
          continue
        }
        if onPath.contains(id) || inputs.contains(id) {
          isReplayable[id] = false
          continue
        }
        onPath.insert(id)
        stack.append((id, true))
        for input in inputs where isReplayable[input] == nil {
          if onPath.contains(input) {
            isReplayable[input] = false
          } else {
            stack.append((input, false))
          }
        }
      }
    }
    var result: [Int: ParsedTextOperation] = [:]
    for (id, writers) in writersByOutput where isReplayable[id] == true {
      result[id] = writers.first
    }
    return result
  }

  /// The texts the operation reads (`RcPlayerState.textInputs`): a lookup reads every text its
  /// list names, as any of them may be the one picked.
  func textInputs(idLists: [Int: [Int]]) -> [Int] {
    switch self {
    case .fromFloat: []
    case .merge(let merge): [merge.leftID, merge.rightID]
    case .lookupInt(let lookup): idLists[lookup.listID] ?? []
    case .lookup(let lookup): idLists[lookup.listID] ?? []
    case .dataMapLookup(let lookup): [lookup.keyTextID]
    case .transform(let transform), .subtext(let transform): [transform.textID]
    }
  }
}

struct NativeSwiftTextProducerInputs: Equatable, Sendable {
  let numbers: [Int64]
  let strings: [String?]
  let lookupEntries: NativeSwiftTextLookupEntries?

  init(
    numbers: [Int64], strings: [String?] = [], lookupEntries: NativeSwiftTextLookupEntries? = nil
  ) {
    self.numbers = numbers
    self.strings = strings
    self.lookupEntries = lookupEntries
  }

  static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.numbers == rhs.numbers && lhs.lookupEntries == rhs.lookupEntries
      && lhs.strings.count == rhs.strings.count
      && zip(lhs.strings, rhs.strings).allSatisfy {
        NativeSwiftKotlinEquality.sameCodeUnits($0.0, $0.1)
      }
  }
}

/// An immutable snapshot shared by every editable producer reading this list.
final class NativeSwiftTextLookupEntries: Sendable, Equatable {
  private let texts: [String?]
  private let hash: Int

  init(_ texts: [String?]) {
    self.texts = texts
    var hasher = Hasher()
    hasher.combine(texts)
    hash = hasher.finalize()
  }

  static func == (lhs: NativeSwiftTextLookupEntries, rhs: NativeSwiftTextLookupEntries) -> Bool {
    lhs === rhs
      || (lhs.hash == rhs.hash && lhs.texts.count == rhs.texts.count
        && zip(lhs.texts, rhs.texts).allSatisfy(NativeSwiftKotlinEquality.sameCodeUnits))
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
