import Foundation

/// Which ids the resolution steps read and write, built once at decode for the paint pass.
struct ParsedStepGraph {
  /// Each step's `forEachInputID`, by position.
  let inputIDs: [[Int]]
  /// Each step's `forEachOutputID`, by position.
  let outputIDs: [[Int]]
  /// The ids each animated float's target reads, by position: no `inputIDs`, as the eased value
  /// moves on the clock, but a target moved within a frame restarts the animation.
  let animationTargetIDs: [Int: [Int]]

  /// The graph of `steps`. O(steps + reads).
  init(
    steps: [ParsedResolutionStep], idLists: [Int: [Int]],
    dataMaps: [Int: [String: (type: Int, valueID: Int)]]
  ) {
    inputIDs = steps.map { step in
      var inputIDs: [Int] = []
      step.forEachInputID(idLists: idLists, dataMaps: dataMaps) { inputIDs.append($0) }
      return inputIDs
    }
    outputIDs = steps.map { step in
      var outputIDs: [Int] = []
      step.forEachOutputID { outputID, _ in outputIDs.append(outputID) }
      return outputIDs
    }
    animationTargetIDs = steps.indices.reduce(into: [:]) { targetIDs, index in
      guard case .floatExpression(let expression) = steps[index], expression.animationWords != nil
      else { return }
      targetIDs[index] = expression.words.compactMap(NativeSwiftFloatExpression.referenceID)
    }
  }

  /// The steps, in wire order, reading `seeds` directly or through outputs (animation targets too),
  /// the later writers of their outputs, and the writer before a read of an id rewritten later.
  /// O(steps + reads x writers per id).
  func readerSteps(of seeds: Set<Int>) -> [Int] {
    var readers: [Int: [Int]] = [:]
    var writers: [Int: [Int]] = [:]
    for index in inputIDs.indices {
      for inputID in inputIDs[index] + animationTargetIDs[index, default: []] {
        readers[inputID, default: []].append(index)
      }
      for outputID in outputIDs[index] { writers[outputID, default: []].append(index) }
    }
    var isIncluded = [Bool](repeating: false, count: inputIDs.count)
    var reachedIDs = seeds
    var pendingIDs = Array(seeds)
    var pendingSteps: [Int] = []
    repeat {
      while let valueID = pendingIDs.popLast() {
        pendingSteps += readers[valueID, default: []].filter { !isIncluded[$0] }
      }
      while let step = pendingSteps.popLast() {
        guard !isIncluded[step] else { continue }
        isIncluded[step] = true
        for inputID in inputIDs[step] {
          guard let idWriters = writers[inputID], let lastWriter = idWriters.last,
            lastWriter > step, let writerBefore = idWriters.last(where: { $0 < step })
          else { continue }
          pendingSteps.append(writerBefore)
        }
        for outputID in outputIDs[step] {
          if reachedIDs.insert(outputID).inserted { pendingIDs.append(outputID) }
          pendingSteps += writers[outputID, default: []].filter { $0 > step && !isIncluded[$0] }
        }
      }
    } while !pendingIDs.isEmpty
    return isIncluded.indices.filter { isIncluded[$0] }
  }

  /// `seeds` and every id a writer of an id in the result reads. O(ids + reads).
  func idsFeeding(_ seeds: Set<Int>) -> Set<Int> {
    let writers = outputIDs.indices.reduce(into: [Int: [Int]]()) { writers, index in
      for outputID in outputIDs[index] { writers[outputID, default: []].append(index) }
    }
    return Self.closure(of: seeds) { valueID in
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

  /// Whether a step reads an id that it or a later step writes last. O(steps + reads).
  func readsALaterWrite() -> Bool {
    let lastWriters = outputIDs.indices.reduce(into: [Int: Int]()) { lastWriters, index in
      for outputID in outputIDs[index] { lastWriters[outputID] = index }
    }
    return inputIDs.indices.contains { index in
      inputIDs[index].contains { lastWriters[$0].map { $0 >= index } ?? false }
    }
  }

  /// The walk that, run before one wire-order run of the steps at `indices`, gives each read of an
  /// id before its last write (a forward read) the value runs repeated until nothing moves leave.
  /// It holds the writers those reads take and every writer they read through, cycles (a counter)
  /// left out as they never settle; its steps are positions in `indices`. O(steps + reads log
  /// writers).
  func settleWalk(of indices: [Int]) -> ParsedDependencyOrderWalk {
    let reads = PassReads(
      inputIDs: indices.map { inputIDs[$0] }, outputIDs: indices.map { outputIDs[$0] })
    var isMember = [Bool](repeating: false, count: indices.count)
    var pendingSteps: [Int] = []
    func include(_ step: Int) {
      guard !reads.isCyclic[step], !isMember[step] else { return }
      isMember[step] = true
      pendingSteps.append(step)
    }
    for read in reads.reads.joined() where read.isForward { include(read.writer) }
    while let step = pendingSteps.popLast() {
      for read in reads.reads[step] { include(read.writer) }
    }
    return reads.dependencyOrderWalk(of: isMember)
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
}

/// Which write each read of one pass's steps sees, in wire order. Built from 552d1675's
/// `ParsedStepGraph`, whose dependency-order walk a review found correct.
private struct PassReads {
  /// One value a step reads, and the step whose write it sees.
  struct Read {
    let valueID: Int
    /// The last writer before the read, else (a forward read) the last writer.
    let writer: Int
    let isForward: Bool
  }

  /// Each step's output ids, by position.
  let outputIDs: [[Int]]
  /// The step positions writing each id, ascending.
  let writers: [Int: [Int]]
  /// Each step's reads of the ids some step writes.
  let reads: [[Read]]
  /// Whether each step is on a read cycle: `c = c + 1`, or `r = s + 1; s = r + 1`.
  let isCyclic: [Bool]
  /// Every step, each after the writers its reads see unless they share a cycle.
  let writersFirstOrder: [Int]

  /// The reads of steps reading `inputIDs` and writing `outputIDs`, by position. O(steps + reads
  /// log writers).
  init(inputIDs: [[Int]], outputIDs: [[Int]]) {
    let writersByID = outputIDs.indices.reduce(into: [Int: [Int]]()) { writersByID, index in
      for outputID in outputIDs[index] { writersByID[outputID, default: []].append(index) }
    }
    reads = inputIDs.indices.map { index in
      inputIDs[index].compactMap { inputID -> Read? in
        guard let idWriters = writersByID[inputID] else { return nil }
        let earlierCount = Self.countBefore(index, in: idWriters)
        return earlierCount > 0
          ? Read(valueID: inputID, writer: idWriters[earlierCount - 1], isForward: false)
          : Read(valueID: inputID, writer: idWriters[idWriters.count - 1], isForward: true)
      }
    }
    (self.outputIDs, writers) = (outputIDs, writersByID)
    (isCyclic, writersFirstOrder) = Self.components(reads)
  }

  /// The members in `writersFirstOrder`, so one walk leaves each value as walks in wire order
  /// repeated until nothing moves. No member is cyclic. O(steps + member reads and writes).
  func dependencyOrderWalk(of isMember: [Bool]) -> ParsedDependencyOrderWalk {
    typealias Write = ParsedDependencyOrderWalk.Write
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
    /// Its position in the pass's steps.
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

/// The paint pass, AndroidX's paint loop (eea249910d72 CoreDocument.java:2466-2489): each canvas's
/// operations in wire order (CanvasLayout.java:214-229), each reading what the steps before it
/// left. A class, so a pass takes it without retaining each of its arrays.
final class ParsedComponentPaintPlan {
  /// Every canvas operation in wire order: the draws, the `PaintData` and the steps in canvas
  /// content. The frame's paint at the laid-out size runs these.
  let canvasSteps: [ParsedResolutionStep]
  /// What `paintCommands` runs at shown sizes, in wire order: the canvas operations less the draws
  /// of canvases outside `nodes`, and the steps writing an id that both a ComponentValue reaches
  /// and a canvas reads, which AndroidX reruns as dirty (CoreDocument.java:2298-2308).
  let shownSizeSteps: [ParsedResolutionStep]
  /// The ids the canvas operations among `shownSizeSteps` read and no pass step writes:
  /// `paintCommands` reads the frame's.
  let inputOnlyIDs: [Int]
  /// The `shownSizeSteps` outside canvases, ascending, and the inputs each reads that no pass step
  /// writes: the frame's walk records those where the step reads them, and `paintCommands` reads
  /// the records, so the step sees the operands it saw in the frame.
  let recordings: [(stepIndex: Int, shownOrdinal: Int, inputIDs: [Int])]
  /// The canvases whose commands read a reached value.
  let nodes: [ParsedNode]
  /// The component ids of `nodes`.
  let nodeIDs: Set<Int>
  /// The ids the bindings and the pass steps write, and the recorded ones: a pass restores only
  /// these.
  let writtenIDs: [Int]
  /// The `shownSizeSteps` `paintCommands` runs first, so a chain of forward reads shows its value
  /// at this frame's size (R40: AndroidX's one-frame lag is not copied).
  let shownSizeSettleWalk: ParsedDependencyOrderWalk
  /// Each of `shownSizeSteps`' position in `recordings`, nil for a step without one.
  let recordingIndices: [Int?]

  /// The pass over `steps`, of which those `isInCanvas` are canvas operations; `canvases`, whose
  /// commands read `canvasInputIDs`, read ids `reached` from the ComponentValues. O(steps + reads).
  init(
    componentValues: [ParsedComponentValue], steps allSteps: [ParsedResolutionStep],
    isInCanvas: [Bool], graph: ParsedStepGraph, reaching reached: Set<Int>,
    canvases nodes: [ParsedNode], canvasInputIDs: Set<Int>
  ) {
    self.nodes = nodes
    nodeIDs = Set(nodes.map(\.componentID))
    let canvasIndices = allSteps.indices.filter { isInCanvas[$0] }
    canvasSteps = canvasIndices.map { allSteps[$0] }
    let shownSizeIndices: [Int]
    if nodes.isEmpty {
      shownSizeIndices = []
    } else {
      let shownCanvases = Set(nodes.map(ObjectIdentifier.init))
      let readByCanvases = graph.idsFeeding(canvasInputIDs)
      shownSizeIndices = allSteps.indices.filter { index in
        if case .draw(let draw) = allSteps[index] {
          return shownCanvases.contains(ObjectIdentifier(draw.node))
        }
        return isInCanvas[index]
          || graph.outputIDs[index].contains { reached.contains($0) && readByCanvases.contains($0) }
      }
    }
    shownSizeSteps = shownSizeIndices.map { allSteps[$0] }
    let written = Set(componentValues.map(\.valueID))
      .union((canvasIndices + shownSizeIndices).lazy.flatMap { graph.outputIDs[$0] })
    func unwrittenInputs(_ index: Int) -> Set<Int> {
      Set(graph.inputIDs[index]).subtracting(written)
    }
    inputOnlyIDs = Array(
      shownSizeIndices.lazy.filter { isInCanvas[$0] }
        .reduce(into: Set<Int>()) { $0.formUnion(unwrittenInputs($1)) })
    let recordings = shownSizeIndices.indices.compactMap {
      shownOrdinal -> (stepIndex: Int, shownOrdinal: Int, inputIDs: [Int])? in
      let index = shownSizeIndices[shownOrdinal]
      return isInCanvas[index] ? nil : (index, shownOrdinal, Array(unwrittenInputs(index)))
    }
    self.recordings = recordings
    writtenIDs = Array(written.union(inputOnlyIDs).union(recordings.lazy.flatMap(\.inputIDs)))
    recordingIndices = recordings.indices.reduce(
      into: [Int?](repeating: nil, count: shownSizeIndices.count)
    ) { $0[recordings[$1].shownOrdinal] = $1 }
    shownSizeSettleWalk = graph.settleWalk(of: shownSizeIndices)
  }
}
