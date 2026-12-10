import Foundation

// The canvas operations a resolution walks in wire order, as AndroidX's CanvasLayout applies them
// (eea249910d72 CanvasLayout.java:214-229).

/// A `PaintData` outside a function body as a resolution step: AndroidX `PaintBundle`'s
/// `updateVariables` then `apply` (eea249910d72 PaintBundle.java:1521-1546 and :198-204), so each
/// field it sets keeps the value its references had here.
struct ParsedPaintDataStep {
  /// Its index in the session's `positionedPaints`.
  let ordinal: Int
  /// The bundle's words, applied over the paint `previous` fixed.
  let words: [Int]
  /// The bundle's byte offset, for errors.
  let offset: Int
  /// The ordinal of the `PaintData` step before it; nil over the default paint.
  let previous: Int?
  /// The bundle applied to the default paint: the fields it sets, and so the ids it reads.
  let paint: ParsedPaint
}

/// A draw outside a function body that a later step writes an input of, as a resolution step:
/// AndroidX applies it after the operations before it in wire order (eea249910d72
/// CanvasLayout.java:214-229). Other draws read the frame's final values, the same.
struct ParsedCanvasDraw {
  /// Its index in the session's `positionedDraws`.
  let ordinal: Int
  let node: ParsedNode
  /// Its index in `node.commands`.
  let command: Int
}

/// A data constant inside canvas content, which AndroidX re-applies before the operations after it
/// on every paint (CanvasLayout.java:214-229), unlike a top-level one, loaded once.
enum ParsedCanvasConstant {
  case float(id: Int, value: Float)
  case integer(id: Int, value: Int)
  case color(id: Int, argb: UInt32)
  case text(id: Int, text: String)

  var valueID: Int {
    switch self {
    case .float(let constantID, _), .integer(let constantID, _), .color(let constantID, _),
      .text(let constantID, _):
      constantID
    }
  }
}

extension ParsedResolutionStep {
  /// `steps` without the draws that no later step writes an input of, the kept draws numbered
  /// again, and the ids the dropped draws read. O(steps + reads).
  static func keepingPositionalDraws(_ steps: [ParsedResolutionStep]) -> (
    steps: [ParsedResolutionStep], endReadIDs: Set<Int>
  ) {
    var lastWriter: [Int: Int] = [:]
    for (index, step) in steps.enumerated() {
      step.forEachOutputID { outputID, _ in lastWriter[outputID] = index }
    }
    var kept: [ParsedResolutionStep] = []
    kept.reserveCapacity(steps.count)
    var endReadIDs: Set<Int> = []
    var keptDrawCount = 0
    for (index, step) in steps.enumerated() {
      guard case .draw(let draw) = step else {
        kept.append(step)
        continue
      }
      var inputIDs: [Int] = []
      draw.node.commands[draw.command].forEachDrawInput { inputIDs.append($0) }
      if inputIDs.contains(where: { lastWriter[$0].map { $0 > index } ?? false }) {
        kept.append(
          .draw(ParsedCanvasDraw(ordinal: keptDrawCount, node: draw.node, command: draw.command)))
        keptDrawCount += 1
      } else {
        endReadIDs.formUnion(inputIDs)
      }
    }
    return (kept, endReadIDs)
  }
}

/// The walks a frame adds so canvas reads of later writers see the settled value, and the steps
/// those walks rerun.
struct ParsedCanvasSettlement {
  /// AndroidX jumps then lags on chains of two or more (axprobe/out-chain-*.txt); R40 keeps settled.
  let depth: Int
  /// In wire order: the steps reading a later writer, every reader and writer of what they write
  /// (a PaintData step's paint included), and the writer before each of their reads that a later
  /// step overwrites, so a walk of these alone ends as a walk of all.
  let stepIndices: [Int]

  static let none = ParsedCanvasSettlement(depth: 0, stepIndices: [])

  private init(depth: Int, stepIndices: [Int]) {
    self.depth = depth
    self.stepIndices = stepIndices
  }

  /// The settlement of `steps`, whose canvases also read `endReadIDs` after the last step;
  /// `stepInputIDs` lists each step's `forEachInputID`. O(steps + reads log writers).
  init(steps: [ParsedResolutionStep], stepInputIDs: [[Int]], endReadIDs: Set<Int>) {
    let writersByID = ParsedComponentPaintPlan.writers(of: steps)
    let readersByID = ParsedComponentPaintPlan.readers(of: stepInputIDs)
    let paintReaders = Self.paintReaders(of: steps)
    // Each read's writer: the last one before it, else (a forward read, weight 1) the last one.
    let edges = stepInputIDs.indices.map { index in
      stepInputIDs[index].compactMap { inputID -> (target: Int, weight: Int)? in
        guard let writers = writersByID[inputID] else { return nil }
        let earlierCount = Self.countBefore(index, in: writers)
        return earlierCount > 0 ? (writers[earlierCount - 1], 0) : (writers[writers.count - 1], 1)
      }
    }
    let lags = Self.longestPathLengths(edges)
    let drawLags = steps.indices.map { index -> Int in
      switch steps[index] {
      case .draw, .paintData: lags[index]
      default: 0
      }
    }
    let endReadLags = endReadIDs.compactMap { writersByID[$0]?.last.map { lags[$0] } }
    depth = (drawLags + endReadLags).max() ?? 0
    guard depth > 0 else {
      stepIndices = []
      return
    }
    var isIncluded = [Bool](repeating: false, count: steps.count)
    var pendingSteps: [Int] = []
    func include(_ index: Int) {
      guard !isIncluded[index] else { return }
      isIncluded[index] = true
      pendingSteps.append(index)
    }
    for index in edges.indices where edges[index].contains(where: { $0.weight == 1 }) {
      include(index)
    }
    var spreadIDs: Set<Int> = []
    while let index = pendingSteps.popLast() {
      if case .paintData(let paintData) = steps[index] {
        for reader in paintReaders[paintData.ordinal] ?? [] { include(reader) }
      }
      steps[index].forEachOutputID { outputID, _ in
        guard spreadIDs.insert(outputID).inserted else { return }
        for writer in writersByID[outputID] ?? [] { include(writer) }
        for reader in readersByID[outputID] ?? [] { include(reader) }
      }
      for inputID in stepInputIDs[index] {
        guard let writers = writersByID[inputID], let lastWriter = writers.last, lastWriter > index
        else { continue }
        let earlierCount = Self.countBefore(index, in: writers)
        if earlierCount > 0 { include(writers[earlierCount - 1]) }
      }
    }
    stepIndices = isIncluded.indices.filter { isIncluded[$0] }
  }

  /// The positions of the draw and PaintData steps building on each PaintData step's paint, by its
  /// ordinal.
  private static func paintReaders(of steps: [ParsedResolutionStep]) -> [Int: [Int]] {
    steps.indices.reduce(into: [:]) { readers, index in
      switch steps[index] {
      case .draw(let draw):
        if let paintData = draw.node.commands[draw.command].paintData {
          readers[paintData, default: []].append(index)
        }
      case .paintData(let paintData):
        if let previous = paintData.previous { readers[previous, default: []].append(index) }
      default: break
      }
    }
  }

  /// How many of the ascending `positions` are before `position`: a binary search.
  private static func countBefore(_ position: Int, in positions: [Int]) -> Int {
    var (low, high) = (0, positions.count)
    while low < high {
      let middle = (low + high) / 2
      if positions[middle] < position { low = middle + 1 } else { high = middle }
    }
    return low
  }

  /// For each node, the heaviest path from it, with the edges inside a cycle dropped: Tarjan's
  /// strongly connected components, iterative for deep chains, finish sinks first. O(nodes + edges).
  private static func longestPathLengths(_ edges: [[(target: Int, weight: Int)]]) -> [Int] {
    let unvisited = -1
    var order = [Int](repeating: unvisited, count: edges.count)
    var lowLink = order
    var component = order
    var onStack = [Bool](repeating: false, count: edges.count)
    var stack: [Int] = []
    var componentLengths: [Int] = []
    var nextOrder = 0
    func open(_ node: Int) {
      (order[node], lowLink[node]) = (nextOrder, nextOrder)
      nextOrder += 1
      stack.append(node)
      onStack[node] = true
    }
    for root in edges.indices where order[root] == unvisited {
      open(root)
      var frames = [(node: root, nextEdge: 0)]
      while let (node, nextEdge) = frames.popLast() {
        if nextEdge < edges[node].count {
          frames.append((node, nextEdge + 1))
          let target = edges[node][nextEdge].target
          if order[target] == unvisited {
            open(target)
            frames.append((target, 0))
          } else if onStack[target] {
            lowLink[node] = min(lowLink[node], order[target])
          }
          continue
        }
        if lowLink[node] == order[node] {
          let componentIndex = componentLengths.count
          var members: [Int] = []
          while members.last != node, let member = stack.popLast() {
            onStack[member] = false
            component[member] = componentIndex
            members.append(member)
          }
          let length =
            members.flatMap { edges[$0] }
            .filter { component[$0.target] != componentIndex }
            .map { componentLengths[component[$0.target]] + $0.weight }.max() ?? 0
          componentLengths.append(length)
        }
        if let parent = frames.last?.node { lowLink[parent] = min(lowLink[parent], lowLink[node]) }
      }
    }
    return component.map { componentLengths[$0] }
  }
}

/// What `paintCommands` reruns at shown sizes, as AndroidX re-evaluates only dirty operations
/// (eea249910d72 CoreDocument.java:2298-2308).
struct ParsedComponentPaintPlan {
  /// The positions in `resolutionSteps`, in wire order, of the steps writing an id that both a
  /// ComponentValue reaches and a canvas reads through steps, of `nodes`' draws, and of the
  /// PaintData steps reading a reached id or after a replayed one; empty when no canvas reads one.
  let stepIndices: [Int]
  /// The steps at `stepIndices`.
  let steps: [ParsedResolutionStep]
  /// For each of `steps`, the inputs whose last writer before it is a step the pass skips: the
  /// frame records their values where the step reads them, and the pass feeds them back.
  let recordedInputIDs: [[Int]]
  /// The recorded inputs no plan step writes, restored before the canvases resolve.
  let inputOnlyIDs: [Int]
  /// The canvases whose commands read a reached value.
  let nodes: [ParsedNode]
  /// The component ids of `nodes`.
  let nodeIDs: Set<Int>
  /// The ids the bindings and the steps write, so the pass restores only those.
  let writtenIDs: [Int]

  /// The plan for `canvases`, whose commands read `canvasInputIDs`; `stepInputIDs` lists each
  /// step's `forEachInputID`. O(steps + reads).
  init(
    componentValues: [ParsedComponentValue], steps allSteps: [ParsedResolutionStep],
    stepInputIDs: [[Int]], reaching reached: Set<Int>, canvases nodes: [ParsedNode],
    canvasInputIDs: Set<Int>
  ) {
    self.nodes = nodes
    nodeIDs = Set(nodes.map(\.componentID))
    guard !nodes.isEmpty else {
      (stepIndices, steps, recordedInputIDs, inputOnlyIDs, writtenIDs) = ([], [], [], [], [])
      return
    }
    let readByCanvases = Self.closure(
      of: canvasInputIDs, through: Self.writers(of: allSteps), reading: stepInputIDs)
    let canvases = Set(nodes.map(ObjectIdentifier.init))
    // A PaintData step is replayed when it reads a moved value or builds on a replayed one.
    var replayedPaintData: Set<Int> = []
    stepIndices = allSteps.indices.filter { index in
      switch allSteps[index] {
      case .draw(let draw): return canvases.contains(ObjectIdentifier(draw.node))
      case .paintData(let step):
        let replayed =
          stepInputIDs[index].contains(where: reached.contains)
          || step.previous.map(replayedPaintData.contains) ?? false
        if replayed { replayedPaintData.insert(step.ordinal) }
        return replayed
      default:
        var feedsACanvas = false
        allSteps[index].forEachOutputID { outputID, _ in
          let movesARead = reached.contains(outputID) && readByCanvases.contains(outputID)
          feedsACanvas = feedsACanvas || movesARead
        }
        return feedsACanvas
      }
    }
    steps = stepIndices.map { allSteps[$0] }
    var written = Set(componentValues.map(\.valueID))
    // The ids whose last writer so far is a step the pass skips: only their reads are recorded.
    // An id no step wrote yet reads forward, the canonical walk's settled value the pass starts on.
    var skippedLast: Set<Int> = []
    var recorded: [[Int]] = []
    var nextPlanPosition = 0
    for (stepIndex, step) in allSteps.enumerated() {
      let isReplayed =
        nextPlanPosition < stepIndices.count && stepIndices[nextPlanPosition] == stepIndex
      if isReplayed {
        recorded.append(Array(Set(stepInputIDs[stepIndex]).intersection(skippedLast)))
        nextPlanPosition += 1
      }
      step.forEachOutputID { outputID, _ in
        if isReplayed {
          written.insert(outputID)
          skippedLast.remove(outputID)
        } else {
          skippedLast.insert(outputID)
        }
      }
    }
    recordedInputIDs = recorded
    inputOnlyIDs = Array(Set(recorded.joined()).subtracting(written))
    writtenIDs = Array(written)
  }

  /// Each step's `forEachInputID`, by position. O(steps + reads).
  static func inputIDs(
    of steps: [ParsedResolutionStep], idLists: [Int: [Int]],
    dataMaps: [Int: [String: (type: Int, valueID: Int)]]
  ) -> [[Int]] {
    steps.map { step in
      var inputIDs: [Int] = []
      step.forEachInputID(idLists: idLists, dataMaps: dataMaps) {
        inputIDs.append($0)
      }
      return inputIDs
    }
  }

  /// The ids a ComponentValue moves: its own, and the outputs of every step reading a moved id.
  /// O(steps + reads).
  static func reachedValueIDs(
    componentValues: [ParsedComponentValue], steps: [ParsedResolutionStep],
    stepInputIDs: [[Int]]
  ) -> Set<Int> {
    let readersOutputs = readers(of: stepInputIDs).mapValues { readers in
      readers.flatMap { reader in
        var outputIDs: [Int] = []
        steps[reader].forEachOutputID { outputID, _ in outputIDs.append(outputID) }
        return outputIDs
      }
    }
    return closure(of: Set(componentValues.map(\.valueID)), through: readersOutputs)
  }

  /// The step positions writing each id, ascending.
  static func writers(of steps: [ParsedResolutionStep]) -> [Int: [Int]] {
    steps.indices.reduce(into: [:]) { writers, index in
      steps[index].forEachOutputID { outputID, _ in writers[outputID, default: []].append(index) }
    }
  }

  /// The step positions reading each id, ascending, from each step's `forEachInputID`.
  static func readers(of stepInputIDs: [[Int]]) -> [Int: [Int]] {
    stepInputIDs.indices.reduce(into: [:]) { readers, index in
      for inputID in stepInputIDs[index] { readers[inputID, default: []].append(index) }
    }
  }

  /// `seeds` and every id that a writer of an id in the result reads.
  private static func closure(
    of seeds: Set<Int>, through writers: [Int: [Int]], reading stepInputIDs: [[Int]]
  ) -> Set<Int> {
    closure(of: seeds, through: writers.mapValues { $0.flatMap { stepInputIDs[$0] } })
  }

  /// `seeds` and every id `next` gives for an id in the result. O(ids + edges).
  private static func closure(of seeds: Set<Int>, through next: [Int: [Int]]) -> Set<Int> {
    var result = seeds
    var pendingIDs = Array(seeds)
    while let valueID = pendingIDs.popLast() {
      for nextID in next[valueID] ?? [] where result.insert(nextID).inserted {
        pendingIDs.append(nextID)
      }
    }
    return result
  }
}
