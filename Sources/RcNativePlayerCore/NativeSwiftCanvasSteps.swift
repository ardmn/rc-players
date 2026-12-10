import Foundation

// The canvas operations a resolution walks in wire order, as AndroidX's CanvasLayout applies them
// (eea249910d72 CanvasLayout.java:214-229).

/// A `PaintData` outside a function body as a resolution step: AndroidX `PaintBundle`'s
/// `updateVariables` then `apply` (eea249910d72 PaintBundle.java:1521-1546 and :198-204), so each
/// field it sets keeps the value its references had here.
struct ParsedPaintDataStep {
  /// Its index in the walk's `CanvasStepResults.paints`.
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

/// A draw outside a function body as a resolution step: AndroidX applies it after the operations
/// before it in wire order (eea249910d72 CanvasLayout.java:214-229).
struct ParsedCanvasDraw {
  /// Its index in the walk's `CanvasStepResults.draws`.
  let ordinal: Int
  let node: ParsedNode
  /// Its index in `node.commands`.
  let commandIndex: Int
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

/// A walk's results of its PaintData and draw steps, by ordinal: the frame's in the session, a
/// paint pass's in a buffer of its own.
struct CanvasStepResults {
  /// Each `PaintData` step's paint as the walk fixed it there (AndroidX `mOutArray`).
  var paints: [Result<ParsedPaint, any Error>?]
  /// Each draw step's command as the walk resolved it at its wire position; nil where it failed
  /// or has not run. Not a `Result`: a large payload in one copies through generic witnesses.
  private var draws: [NativeSwiftDrawCommandSnapshot?]
  /// Why each failed draw step failed, by ordinal.
  private var drawErrors: [Int: any Error] = [:]

  /// Results for `paintCount` PaintData steps and `drawCount` draw steps, none run yet.
  init(paintCount: Int, drawCount: Int) {
    paints = Array(repeating: nil, count: paintCount)
    draws = Array(repeating: nil, count: drawCount)
  }

  /// Records draw step `ordinal`'s result.
  mutating func setDraw(_ ordinal: Int, _ resolve: () throws -> NativeSwiftDrawCommandSnapshot) {
    do {
      draws[ordinal] = try resolve()
      if !drawErrors.isEmpty { drawErrors[ordinal] = nil }
    } catch {
      draws[ordinal] = nil
      drawErrors[ordinal] = error
    }
  }

  /// Draw step `ordinal`'s command, nil when it has not run; rethrows its failure.
  func draw(_ ordinal: Int) throws -> NativeSwiftDrawCommandSnapshot? {
    if let error = drawErrors[ordinal] { throw error }
    return draws[ordinal]
  }

  /// `draw(_:)`, moved out rather than copied, for a buffer read once.
  mutating func takeDraw(_ ordinal: Int) throws -> NativeSwiftDrawCommandSnapshot? {
    if !drawErrors.isEmpty, let error = drawErrors[ordinal] { throw error }
    return draws[ordinal].take()
  }
}

extension ParsedResolutionStep {
  /// Whether the step is a canvas read: a draw or a `PaintData`.
  var isCanvasRead: Bool {
    switch self {
    case .draw, .paintData: true
    default: false
    }
  }
}

/// One value a step reads, and the step whose write it sees.
private struct ParsedStepRead {
  let valueID: Int
  /// The last writer before the read, else (a forward read) the last writer.
  let writer: Int
  let isForward: Bool
}

/// The walks a frame adds so a canvas read of a later writer sees the settled value, and the
/// steps those walks rerun.
struct ParsedCanvasSettlement {
  /// The forward reads on the longest chain of reads ending at a canvas read.
  let depth: Int
  /// In wire order: the steps the paint plan's rule reruns when the forward-read ids move, and
  /// the writers their reads and writes need, so a walk of these alone ends as a walk of all.
  let stepIndices: [Int]
  /// Whether a step reads its own output through steps (`c = c + 1`): each walk moves the
  /// document on, so no frame can be served again.
  let hasReadCycle: Bool

  static let none = ParsedCanvasSettlement(depth: 0, stepIndices: [], hasReadCycle: false)

  private init(depth: Int, stepIndices: [Int], hasReadCycle: Bool) {
    self.depth = depth
    self.stepIndices = stepIndices
    self.hasReadCycle = hasReadCycle
  }

  /// The settlement of `steps`; `stepInputIDs` lists each step's `forEachInputID`.
  /// O(steps + reads log writers).
  init(steps: [ParsedResolutionStep], stepInputIDs: [[Int]]) {
    let writersByID = ParsedComponentPaintPlan.writers(of: steps)
    let reads = stepInputIDs.indices.map { index in
      stepInputIDs[index].compactMap { inputID -> ParsedStepRead? in
        guard let writers = writersByID[inputID] else { return nil }
        let earlierCount = Self.countBefore(index, in: writers)
        return earlierCount > 0
          ? ParsedStepRead(valueID: inputID, writer: writers[earlierCount - 1], isForward: false)
          : ParsedStepRead(valueID: inputID, writer: writers[writers.count - 1], isForward: true)
      }
    }
    let (lags, isCyclic) = Self.forwardLags(reads)
    hasReadCycle = isCyclic.contains(true)
    depth = steps.indices.lazy.filter { steps[$0].isCanvasRead }.map { lags[$0] }.max() ?? 0
    guard depth > 0 else {
      stepIndices = []
      return
    }
    // A cycle has no settled value: it runs once per frame, as AndroidX runs each operation once
    // per pass with no cycle guard (eea249910d72 CanvasLayout.java:227, LayoutManager.java:203).
    var forwardReadIDs: Set<Int> = []
    for index in reads.indices where !isCyclic[index] {
      for read in reads[index] where read.isForward && !isCyclic[read.writer] {
        forwardReadIDs.insert(read.valueID)
      }
    }
    let moved = ParsedComponentPaintPlan.reachedValueIDs(
      from: forwardReadIDs, steps: steps, stepInputIDs: stepInputIDs)
    let canvasReadIDs = Set(
      steps.indices.lazy.filter { steps[$0].isCanvasRead }.flatMap { stepInputIDs[$0] })
    let rerun = ParsedComponentPaintPlan.rerunStepIndices(
      of: steps, stepInputIDs: stepInputIDs, moved: moved,
      readByCanvases: ParsedComponentPaintPlan.readByCanvases(
        canvasReadIDs, steps: steps, stepInputIDs: stepInputIDs)
    ) { index, _, paintReruns in
      paintReruns || stepInputIDs[index].contains(where: moved.contains)
    }
    var isIncluded = [Bool](repeating: false, count: steps.count)
    var pendingSteps: [Int] = []
    func include(_ index: Int) {
      guard !isCyclic[index], !isIncluded[index] else { return }
      isIncluded[index] = true
      pendingSteps.append(index)
    }
    rerun.forEach(include)
    while let index = pendingSteps.popLast() {
      // A read of a value a later step overwrites needs the writer before it to run again.
      for read in reads[index] where !read.isForward {
        if let lastWriter = writersByID[read.valueID]?.last, lastWriter > index {
          include(read.writer)
        }
      }
      // A write needs the later writers of its id, so the walk ends on their values.
      steps[index].forEachOutputID { outputID, _ in
        for writer in writersByID[outputID] ?? [] where writer > index { include(writer) }
      }
    }
    stepIndices = isIncluded.indices.filter { isIncluded[$0] }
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

  /// Per step, the most forward reads on a chain of reads from it, and whether it is on a read
  /// cycle (reads into or out of one count for nothing). Iterative Tarjan, O(steps + reads).
  private static func forwardLags(_ reads: [[ParsedStepRead]]) -> (
    lags: [Int], isCyclic: [Bool]
  ) {
    let unvisited = -1
    var order = [Int](repeating: unvisited, count: reads.count)
    var lowLink = order
    var component = order
    var onStack = [Bool](repeating: false, count: reads.count)
    var stack: [Int] = []
    var componentLags: [Int] = []
    var componentIsCyclic: [Bool] = []
    var nextOrder = 0
    func open(_ step: Int) {
      (order[step], lowLink[step]) = (nextOrder, nextOrder)
      nextOrder += 1
      stack.append(step)
      onStack[step] = true
    }
    for root in reads.indices where order[root] == unvisited {
      open(root)
      var frames = [(step: root, nextRead: 0)]
      while let (step, nextRead) = frames.popLast() {
        if nextRead < reads[step].count {
          frames.append((step, nextRead + 1))
          let writer = reads[step][nextRead].writer
          if order[writer] == unvisited {
            open(writer)
            frames.append((writer, 0))
          } else if onStack[writer] {
            lowLink[step] = min(lowLink[step], order[writer])
          }
          continue
        }
        if lowLink[step] == order[step] {
          let componentIndex = componentLags.count
          var members: [Int] = []
          while members.last != step, let member = stack.popLast() {
            onStack[member] = false
            component[member] = componentIndex
            members.append(member)
          }
          let isCyclic = members.count > 1 || reads[step].contains { $0.writer == step }
          let lag =
            isCyclic
            ? 0
            : reads[step].lazy.filter { !componentIsCyclic[component[$0.writer]] }
              .map { componentLags[component[$0.writer]] + ($0.isForward ? 1 : 0) }.max() ?? 0
          componentLags.append(lag)
          componentIsCyclic.append(isCyclic)
        }
        if let parent = frames.last?.step { lowLink[parent] = min(lowLink[parent], lowLink[step]) }
      }
    }
    return (component.map { componentLags[$0] }, component.map { componentIsCyclic[$0] })
  }
}

/// What `paintCommands` reruns at shown sizes, as AndroidX re-evaluates only dirty operations
/// (eea249910d72 CoreDocument.java:2298-2308).
struct ParsedComponentPaintPlan {
  /// The positions in `resolutionSteps`, in wire order, of the steps writing an id that both a
  /// ComponentValue reaches and a canvas reads through steps, of `nodes`' draws, and of the
  /// PaintData steps reading a reached id or after a rerun one; empty when no canvas reads one.
  let stepIndices: [Int]
  /// The steps at `stepIndices`.
  let steps: [ParsedResolutionStep]
  /// For each of `steps`, the inputs whose last writer before it is a step the pass skips: the
  /// frame records their values where the step reads them, and the pass feeds them back.
  let recordedInputIDs: [[Int]]
  /// The recorded inputs no plan step writes, restored before the canvases resolve.
  let inputOnlyIDs: [Int]
  /// The ordinals of the `PaintData` steps the pass does not rerun whose paints its steps read:
  /// the pass draws with the frame's.
  let framePaintOrdinals: [Int]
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
      (stepIndices, steps, recordedInputIDs, inputOnlyIDs, framePaintOrdinals, writtenIDs) = (
        [], [], [], [], [], []
      )
      return
    }
    let canvases = Set(nodes.map(ObjectIdentifier.init))
    stepIndices = Self.rerunStepIndices(
      of: allSteps, stepInputIDs: stepInputIDs, moved: reached,
      readByCanvases: Self.readByCanvases(
        canvasInputIDs, steps: allSteps, stepInputIDs: stepInputIDs)
    ) { _, draw, _ in canvases.contains(ObjectIdentifier(draw.node)) }
    steps = stepIndices.map { allSteps[$0] }
    var written = Set(componentValues.map(\.valueID))
    // The ids whose last writer so far is a step the pass skips: only their reads are recorded.
    // An id no step wrote yet reads forward, the canonical walk's settled value the pass starts on.
    var skippedLast: Set<Int> = []
    var recorded: [[Int]] = []
    var nextPlanPosition = 0
    for (stepIndex, step) in allSteps.enumerated() {
      let isRerun =
        nextPlanPosition < stepIndices.count && stepIndices[nextPlanPosition] == stepIndex
      if isRerun {
        recorded.append(Array(Set(stepInputIDs[stepIndex]).intersection(skippedLast)))
        nextPlanPosition += 1
      }
      step.forEachOutputID { outputID, _ in
        if isRerun {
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
    var rerunPaints: Set<Int> = []
    var framePaints: Set<Int> = []
    for step in steps {
      switch step {
      case .draw(let draw):
        if let paint = draw.node.commands[draw.commandIndex].paintDataOrdinal,
          !rerunPaints.contains(paint)
        {
          framePaints.insert(paint)
        }
      case .paintData(let paintData):
        rerunPaints.insert(paintData.ordinal)
        if let previous = paintData.previous, !rerunPaints.contains(previous) {
          framePaints.insert(previous)
        }
      default: break
      }
    }
    framePaintOrdinals = Array(framePaints)
  }

  /// The positions, in wire order, of the steps a pass reruns when `moved` change: PaintData
  /// reading one or after a rerun one, the draws `rerunsDraw` picks, and the steps writing a
  /// moved id in `readByCanvases`. O(steps + reads).
  static func rerunStepIndices(
    of steps: [ParsedResolutionStep], stepInputIDs: [[Int]], moved: Set<Int>,
    readByCanvases: Set<Int>,
    rerunsDraw: (_ index: Int, _ draw: ParsedCanvasDraw, _ paintReruns: Bool) -> Bool
  ) -> [Int] {
    var rerunPaints: Set<Int> = []
    return steps.indices.filter { index in
      switch steps[index] {
      case .draw(let draw):
        let paintReruns =
          draw.node.commands[draw.commandIndex].paintDataOrdinal.map(rerunPaints.contains) ?? false
        return rerunsDraw(index, draw, paintReruns)
      case .paintData(let step):
        let reruns =
          stepInputIDs[index].contains(where: moved.contains)
          || step.previous.map(rerunPaints.contains) ?? false
        if reruns { rerunPaints.insert(step.ordinal) }
        return reruns
      default:
        var feedsACanvas = false
        steps[index].forEachOutputID { outputID, _ in
          let movesARead = moved.contains(outputID) && readByCanvases.contains(outputID)
          feedsACanvas = feedsACanvas || movesARead
        }
        return feedsACanvas
      }
    }
  }

  /// `canvasInputIDs` and every id a writer of one reads, through steps.
  static func readByCanvases(
    _ canvasInputIDs: Set<Int>, steps: [ParsedResolutionStep], stepInputIDs: [[Int]]
  ) -> Set<Int> {
    closure(of: canvasInputIDs, through: writers(of: steps), reading: stepInputIDs)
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

  /// The ids `seeds` move: their own, and the outputs of every step reading a moved id.
  /// O(steps + reads).
  static func reachedValueIDs(
    from seeds: Set<Int>, steps: [ParsedResolutionStep], stepInputIDs: [[Int]]
  ) -> Set<Int> {
    let readersOutputs = readers(of: stepInputIDs).mapValues { readers in
      readers.flatMap { reader in
        var outputIDs: [Int] = []
        steps[reader].forEachOutputID { outputID, _ in outputIDs.append(outputID) }
        return outputIDs
      }
    }
    return closure(of: seeds, through: readersOutputs)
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
