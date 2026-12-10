import Foundation

/// How the resolution steps read and write each other's values, built once at decode for the
/// frame's passes and the paint plan.
struct ParsedStepGraph {
  /// One value a step reads, and the step whose write it sees.
  struct Read {
    let valueID: Int
    /// The last writer before the read, else (a forward read) the last writer.
    let writer: Int
    let isForward: Bool
  }

  /// Each step's `forEachInputID`, by position.
  let inputIDs: [[Int]]
  /// Each step's `forEachOutputID`, by position.
  let outputIDs: [[Int]]
  /// The step positions writing each id, ascending.
  let writers: [Int: [Int]]
  /// Each step's reads of the ids some step writes.
  let reads: [[Read]]
  /// Whether each step is on a read cycle: `c = c + 1`, or `r = s + 1; s = r + 1`.
  let isCyclic: [Bool]
  /// Every step, each after the writers its reads see unless they share a cycle.
  let writersFirstOrder: [Int]

  /// The graph of `steps`. O(steps + reads log writers).
  init(
    steps: [ParsedResolutionStep], idLists: [Int: [Int]],
    dataMaps: [Int: [String: (type: Int, valueID: Int)]]
  ) {
    let stepInputIDs = steps.map { step in
      var inputIDs: [Int] = []
      step.forEachInputID(idLists: idLists, dataMaps: dataMaps) { inputIDs.append($0) }
      return inputIDs
    }
    let stepOutputIDs = steps.map { step in
      var outputIDs: [Int] = []
      step.forEachOutputID { outputID, _ in outputIDs.append(outputID) }
      return outputIDs
    }
    let writersByID = stepOutputIDs.indices.reduce(into: [Int: [Int]]()) { writersByID, index in
      for outputID in stepOutputIDs[index] { writersByID[outputID, default: []].append(index) }
    }
    let stepReads = stepInputIDs.indices.map { index in
      stepInputIDs[index].compactMap { inputID -> Read? in
        guard let idWriters = writersByID[inputID] else { return nil }
        let earlierCount = Self.countBefore(index, in: idWriters)
        return earlierCount > 0
          ? Read(valueID: inputID, writer: idWriters[earlierCount - 1], isForward: false)
          : Read(valueID: inputID, writer: idWriters[idWriters.count - 1], isForward: true)
      }
    }
    (inputIDs, outputIDs, writers, reads) = (stepInputIDs, stepOutputIDs, writersByID, stepReads)
    (isCyclic, writersFirstOrder) = Self.components(reads)
  }

  /// `seeds` and every id a writer of an id in the result reads. O(ids + reads).
  func idsFeeding(_ seeds: Set<Int>) -> Set<Int> {
    Self.closure(of: seeds) { valueID in
      writers[valueID, default: []].flatMap { inputIDs[$0] }
    }
  }

  /// `seeds` and the outputs of every step reading an id in the result. O(ids + reads).
  func idsReached(from seeds: Set<Int>) -> Set<Int> {
    let readers = inputIDs.indices.reduce(into: [Int: [Int]]()) { readers, index in
      for inputID in inputIDs[index] { readers[inputID, default: []].append(index) }
    }
    return Self.closure(of: seeds) { valueID in
      readers[valueID, default: []].flatMap { outputIDs[$0] }
    }
  }

  /// `seeds` and the steps a walk of only these needs to read and leave every value as a walk of all
  /// steps; cyclic ones left out, or kept as replays with `replayingCycles`. O(steps + reads).
  func positionalClosure(of seeds: some Sequence<Int>, replayingCycles: Bool = false) -> [Int] {
    var isIncluded = [Bool](repeating: false, count: reads.count)
    var pendingSteps: [Int] = []
    func include(_ step: Int) {
      guard replayingCycles || !isCyclic[step], !isIncluded[step] else { return }
      isIncluded[step] = true
      pendingSteps.append(step)
    }
    seeds.forEach(include)
    while let step = pendingSteps.popLast() {
      // A read of an id a later step rewrites needs the writer before it; a forward read of a
      // cycle's output needs its replay, which steps once per frame.
      for read in reads[step] where !isCyclic[step] {
        if read.isForward {
          if replayingCycles, isCyclic[read.writer] { include(read.writer) }
        } else if let lastWriter = writers[read.valueID]?.last, lastWriter > step {
          include(read.writer)
        }
      }
      // A write needs the later writers of its id, so the walk ends on their values.
      for outputID in outputIDs[step] {
        for writer in writers[outputID, default: []] where writer > step { include(writer) }
      }
    }
    return isIncluded.indices.filter { isIncluded[$0] }
  }

  /// `members` in `writersFirstOrder`, so one walk leaves each value as walks in wire order repeated
  /// until nothing moves. `members` holds no cyclic step and every later writer of an id it writes,
  /// as `positionalClosure` gives. O(members + their reads and writes).
  func dependencyOrderWalk(of members: some Sequence<Int>) -> ParsedDependencyOrderWalk {
    typealias Write = ParsedDependencyOrderWalk.Write
    var isMember = [Bool](repeating: false, count: reads.count)
    for step in members { isMember[step] = true }
    // The member whose write of each id the table holds at this point of the walk.
    var lastRunWriter: [Int: Int] = [:]
    var slots: [Write: Int] = [:]
    func slot(of write: Write) -> Int {
      if let slot = slots[write] { return slot }
      slots[write] = slots.count
      return slots.count - 1
    }
    let order = writersFirstOrder.filter { isMember[$0] }
    var restoredReads: [[(valueID: Int, slot: Int)]] = []
    for step in order {
      // A read sees its writer's write; where another writer of the id ran since, it is put back.
      restoredReads.append(
        reads[step].compactMap { read in
          guard isMember[read.writer], lastRunWriter[read.valueID] != read.writer else {
            return nil
          }
          lastRunWriter[read.valueID] = read.writer
          return (read.valueID, slot(of: Write(step: read.writer, valueID: read.valueID)))
        })
      for outputID in outputIDs[step] { lastRunWriter[outputID] = step }
    }
    // Each id ends on its last member writer in wire order, as a walk in wire order leaves it.
    let restoredEnds = lastRunWriter.compactMap { valueID, lastRun -> (valueID: Int, slot: Int)? in
      let lastWriter = writers[valueID]?.last { isMember[$0] }  // lint-ok: O(writes) over all ids
      guard let lastWriter, lastWriter != lastRun else { return nil }
      return (valueID, slot(of: Write(step: lastWriter, valueID: valueID)))
    }
    let keptWrites = slots.reduce(into: [Int: [(valueID: Int, slot: Int)]]()) { kept, entry in
      kept[entry.key.step, default: []].append((entry.key.valueID, entry.value))
    }
    let steps = zip(order, restoredReads).map { step, restoredReads in
      ParsedDependencyOrderWalk.Step(
        index: step, restoredReads: restoredReads, keptWrites: keptWrites[step, default: []])
    }
    return ParsedDependencyOrderWalk(
      steps: steps, restoredEnds: restoredEnds, slotCount: slots.count)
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

  /// `seeds` and every id `next` gives for an id in the result. O(ids + edges).
  private static func closure(of seeds: Set<Int>, through next: (Int) -> [Int]) -> Set<Int> {
    var result = seeds
    var pendingIDs = Array(seeds)
    while let valueID = pendingIDs.popLast() {
      for nextID in next(valueID) where result.insert(nextID).inserted {
        pendingIDs.append(nextID)
      }
    }
    return result
  }

  /// Per step, whether it is on a read cycle, and the steps in the order Tarjan's strongly
  /// connected components finish, which puts writers before their readers. Iterative, O(steps +
  /// reads).
  private static func components(_ reads: [[Read]]) -> (isCyclic: [Bool], order: [Int]) {
    let unvisited = -1
    var visitOrder = [Int](repeating: unvisited, count: reads.count)
    var lowLink = visitOrder
    var onStack = [Bool](repeating: false, count: reads.count)
    var isCyclic = onStack
    var stack: [Int] = []
    var order: [Int] = []
    order.reserveCapacity(reads.count)
    var nextVisit = 0
    func open(_ step: Int) {
      visitOrder[step] = nextVisit
      lowLink[step] = nextVisit
      nextVisit += 1
      stack.append(step)
      onStack[step] = true
    }
    for root in reads.indices where visitOrder[root] == unvisited {
      open(root)
      var frames = [(step: root, nextRead: 0)]
      while let (step, nextRead) = frames.popLast() {
        if nextRead < reads[step].count {
          frames.append((step, nextRead + 1))
          let writer = reads[step][nextRead].writer
          if visitOrder[writer] == unvisited {
            open(writer)
            frames.append((writer, 0))
          } else if onStack[writer] {
            lowLink[step] = min(lowLink[step], visitOrder[writer])
          }
          continue
        }
        if lowLink[step] == visitOrder[step] {
          let firstMember = order.count
          while order.last != step, let member = stack.popLast() {
            onStack[member] = false
            order.append(member)
          }
          let componentIsCyclic =
            order.count - firstMember > 1 || reads[step].contains { $0.writer == step }
          for member in order[firstMember...] { isCyclic[member] = componentIsCyclic }
        }
        if let parent = frames.last?.step { lowLink[parent] = min(lowLink[parent], lowLink[step]) }
      }
    }
    return (isCyclic, order)
  }
}

/// Steps run in dependency order rather than wire order. A step may then run after a later writer
/// of an id it reads, so the walk keeps the write it reads aside and puts it back before the step.
struct ParsedDependencyOrderWalk {
  /// One step's write of one id.
  struct Write: Hashable {
    let step: Int
    let valueID: Int
  }

  /// One step of the walk and the values it moves in and out of the kept slots.
  struct Step {
    /// Its position in `resolutionSteps`.
    let index: Int
    /// The ids to put back before it runs, from the slot holding the write it reads.
    let restoredReads: [(valueID: Int, slot: Int)]
    /// The ids to keep after it runs, in the slot a later read or `restoredEnds` takes them from.
    let keptWrites: [(valueID: Int, slot: Int)]
  }

  let steps: [Step]
  /// The ids to put back after the walk, so each ends on its last writer in wire order.
  let restoredEnds: [(valueID: Int, slot: Int)]
  /// How many writes the walk keeps aside.
  let slotCount: Int
}

/// What `paintCommands` reruns at shown sizes, as AndroidX re-evaluates only dirty operations
/// (eea249910d72 CoreDocument.java:2298-2308). A class, so a paint pass takes it without retaining
/// each of its arrays.
final class ParsedComponentPaintPlan {
  /// The positions in `resolutionSteps`, in wire order, of the steps writing an id that both a
  /// ComponentValue reaches and a canvas reads through steps, of `nodes`' draws, and of the
  /// PaintData steps reading a reached id or after a rerun one; empty when no canvas reads one.
  let stepIndices: [Int]
  /// The steps at `stepIndices`.
  let steps: [ParsedResolutionStep]
  /// The ordinals of the `PaintData` steps among `steps`, whose frame results a pass replaces.
  let paintDataOrdinals: [Int]
  /// For each of `steps`, the inputs the pass has not written before it: the frame's paint walk
  /// records their values where the step reads them, and the pass feeds them back.
  let recordedInputIDs: [[Int]]
  /// The recorded inputs no plan step writes, restored before the canvases resolve.
  let inputOnlyIDs: [Int]
  /// The canvases whose commands read a reached value.
  let nodes: [ParsedNode]
  /// For each of `steps`, the canvas command it draws, by the canvas's position in `nodes`; nil
  /// for a value or `PaintData` step.
  let draws: [(nodePosition: Int, commandIndex: Int)?]
  /// The positions in `nodes` of those with a command no draw step resolves (a function body's).
  let nodePositionsDrawingOutsideSteps: [Int]
  /// The component ids of `nodes`.
  let nodeIDs: Set<Int>
  /// The ids the bindings and the steps write, so the pass restores only those.
  let writtenIDs: [Int]

  /// The plan for `canvases`, whose commands read `canvasInputIDs`, given the ids `reached` from
  /// the ComponentValues. O(steps + reads).
  init(
    componentValues: [ParsedComponentValue], steps allSteps: [ParsedResolutionStep],
    graph: ParsedStepGraph, reaching reached: Set<Int>, canvases nodes: [ParsedNode],
    canvasInputIDs: Set<Int>
  ) {
    self.nodes = nodes
    nodePositionsDrawingOutsideSteps = nodes.indices.filter { position in
      nodes[position].commands.contains { $0.drawStepOrdinal == nil }
    }
    nodeIDs = Set(nodes.map(\.componentID))
    guard !nodes.isEmpty else {
      (stepIndices, steps, recordedInputIDs, inputOnlyIDs, writtenIDs) = ([], [], [], [], [])
      (paintDataOrdinals, draws) = ([], [])
      return
    }
    let nodePositions = Dictionary(
      nodes.indices.map { (ObjectIdentifier(nodes[$0]), $0) },
      uniquingKeysWith: { first, _ in first })
    let readByCanvases = graph.idsFeeding(canvasInputIDs)
    var rerunPaints: Set<Int> = []
    stepIndices = allSteps.indices.filter { index in
      switch allSteps[index] {
      case .draw(let draw):
        return nodePositions[ObjectIdentifier(draw.node)] != nil
      case .paintData(let step):
        let reruns =
          graph.inputIDs[index].contains(where: reached.contains)
          || step.previous.map(rerunPaints.contains) ?? false
        if reruns { rerunPaints.insert(step.ordinal) }
        return reruns
      default:
        return graph.outputIDs[index].contains {
          reached.contains($0) && readByCanvases.contains($0)
        }
      }
    }
    steps = stepIndices.map { allSteps[$0] }
    paintDataOrdinals = steps.compactMap {
      guard case .paintData(let step) = $0 else { return nil }
      return step.ordinal
    }
    draws = steps.map { step in
      guard case .draw(let draw) = step,
        let nodePosition = nodePositions[ObjectIdentifier(draw.node)]
      else { return nil }
      return (nodePosition, draw.commandIndex)
    }
    var written = Set(componentValues.map(\.valueID))
    // The ids the pass itself last wrote so far: a binding's, or a rerun step's output.
    var writtenByThePass = written
    var recorded: [[Int]] = []
    var nextPlanPosition = 0
    for stepIndex in allSteps.indices {
      let isRerun =
        nextPlanPosition < stepIndices.count && stepIndices[nextPlanPosition] == stepIndex
      if isRerun {
        recorded.append(Array(Set(graph.inputIDs[stepIndex]).subtracting(writtenByThePass)))
        nextPlanPosition += 1
      }
      for outputID in graph.outputIDs[stepIndex] {
        if isRerun {
          written.insert(outputID)
          writtenByThePass.insert(outputID)
        } else {
          writtenByThePass.remove(outputID)
        }
      }
    }
    recordedInputIDs = recorded
    inputOnlyIDs = Array(Set(recorded.joined()).subtracting(written))
    writtenIDs = Array(written)
  }
}
