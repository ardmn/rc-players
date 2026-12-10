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
    var readers: [Int: [Int]] = [:]
    for index in inputIDs.indices {
      for inputID in inputIDs[index] { readers[inputID, default: []].append(index) }
    }
    return Self.closure(of: seeds) { valueID in
      readers[valueID, default: []].flatMap { outputIDs[$0] }
    }
  }

  /// `seeds` and the steps a walk of only these must also run so each reads the values at its
  /// wire position and leaves every id it writes as a walk of all steps would. A cyclic step is
  /// left out, or with `replayingCycles` kept as a write replayed without reading. Ascending.
  /// O(steps + reads).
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
      (visitOrder[step], lowLink[step]) = (nextVisit, nextVisit)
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
