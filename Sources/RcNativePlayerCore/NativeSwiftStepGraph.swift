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

  /// The positions, in wire order, of the steps reading `seeds` directly or through other steps'
  /// outputs, animated floats' targets included; of the later writers of their outputs, so a walk
  /// of only these ends each id on its last writer; and of the writer before a read of an id a
  /// later step rewrites, so the read sees what a walk of every step shows it. O(steps + reads).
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

  /// How often a pass over the steps at `indices` runs until every chain of forward reads (a read
  /// whose writer comes later, so it sees the previous run's value) settles, and the ids last
  /// written by a step on a cycle of reads, as a counter, which never settles and adds no run.
  /// Tarjan's strongly connected components, iteratively, each found after those it reads.
  /// O(steps + reads).
  func settling(_ indices: [Int]) -> (runs: Int, idsWrittenOnCycles: Set<Int>) {
    var lastWriters: [Int: Int] = [:]
    var writers = [[(position: Int, addedRuns: Int)]](repeating: [], count: indices.count)
    var forwardReads: [(position: Int, valueID: Int)] = []
    for (position, index) in indices.enumerated() {
      for inputID in inputIDs[index] {
        if let writer = lastWriters[inputID] {
          writers[position].append((writer, 0))
        } else {
          forwardReads.append((position, inputID))
        }
      }
      for outputID in outputIDs[index] { lastWriters[outputID] = position }
    }
    for read in forwardReads {
      if let writer = lastWriters[read.valueID] { writers[read.position].append((writer, 1)) }
    }
    var order = [Int?](repeating: nil, count: indices.count)
    var lowLink = [Int](repeating: 0, count: indices.count)
    var runsToSettle = [Int](repeating: 1, count: indices.count)
    var stack: [Int] = []
    var isOnStack = [Bool](repeating: false, count: indices.count)
    var visitedCount = 0
    var isOnCycle = [Bool](repeating: false, count: indices.count)
    for start in indices.indices where order[start] == nil {
      var path: [(position: Int, nextWriter: Int)] = []
      var pending: Int? = start
      while true {
        if let position = pending {
          (order[position], lowLink[position]) = (visitedCount, visitedCount)
          visitedCount += 1
          stack.append(position)
          isOnStack[position] = true
          path.append((position, 0))
          pending = nil
        }
        guard let (position, nextWriter) = path.last else { break }
        if nextWriter < writers[position].count {
          path[path.count - 1].nextWriter += 1
          let writer = writers[position][nextWriter].position
          if let writerOrder = order[writer] {
            if isOnStack[writer] { lowLink[position] = min(lowLink[position], writerOrder) }
          } else {
            pending = writer
          }
          continue
        }
        path.removeLast()
        if let parent = path.last {
          lowLink[parent.position] = min(lowLink[parent.position], lowLink[position])
        }
        guard lowLink[position] == order[position] else { continue }
        let componentStart = stack.lastIndex(of: position) ?? stack.count
        let component = Array(stack[componentStart...])
        stack.removeSubrange(componentStart...)
        for member in component { isOnStack[member] = false }
        let isComponent = Set(component)
        let outsideWriters = component.lazy.flatMap { writers[$0] }
          .filter { !isComponent.contains($0.position) }
        let runs = outsideWriters.map { runsToSettle[$0.position] + $0.addedRuns }.max() ?? 1
        for member in component { runsToSettle[member] = runs }
        if component.count > 1 || writers[position].contains(where: { $0.position == position }) {
          for member in component { isOnCycle[member] = true }
        }
      }
    }
    let idsWrittenOnCycles = lastWriters.lazy.filter { isOnCycle[$0.value] }.map(\.key)
    return (runsToSettle.max() ?? 1, Set(idsWrittenOnCycles))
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
  /// The ids the canvas operations write, less those a counter or a cycle writes last: what a
  /// paint pass hands the next frame's, as AndroidX's one state does.
  let carriedIDs: [Int]
  /// How often a paint pass runs its steps: until the longest chain of forward reads settles, so
  /// a chain shows its value at this frame's size (R40: AndroidX's one-frame lag is not copied).
  let settleRuns: Int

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
    recordings = shownSizeIndices.indices.compactMap { shownOrdinal in
      let index = shownSizeIndices[shownOrdinal]
      return isInCanvas[index] ? nil : (index, shownOrdinal, Array(unwrittenInputs(index)))
    }
    writtenIDs = Array(written.union(inputOnlyIDs).union(recordings.lazy.flatMap(\.inputIDs)))
    // The draws of canvases not shown write nothing, so this settles both passes.
    let settling = graph.settling(Array(Set(canvasIndices + shownSizeIndices)).sorted())
    settleRuns = settling.runs
    carriedIDs = Array(
      Set(canvasIndices.lazy.flatMap { graph.outputIDs[$0] }).subtracting(
        settling.idsWrittenOnCycles))
  }
}
