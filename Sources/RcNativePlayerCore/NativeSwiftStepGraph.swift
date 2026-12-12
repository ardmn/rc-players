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
  /// The steps writing each id, ascending.
  let writers: [Int: [Int]]
  /// The steps reading each id in `inputIDs`, ascending.
  let readers: [Int: [Int]]
  /// The steps, by position.
  private let steps: [ParsedResolutionStep]

  /// The graph of `steps`, whose `RUN_ACTION` float and integer writes evaluate
  /// `floatExpressions` and `integerExpressions` and whose tones read `sounds`. O(steps + reads).
  init(
    steps: [ParsedResolutionStep], idLists: [Int: [Int]],
    dataMaps: [Int: [String: (type: Int, valueID: Int)]],
    floatExpressions: [Int: ParsedFloatExpression],
    integerExpressions: [Int: ParsedIntegerExpression], sounds: [Int: ParsedSound]
  ) {
    inputIDs = steps.map { step in
      var inputIDs: [Int] = []
      step.forEachInputID(
        idLists: idLists, dataMaps: dataMaps, floatExpressions: floatExpressions,
        integerExpressions: integerExpressions, sounds: sounds
      ) { inputIDs.append($0) }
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
    writers = Self.positions(of: outputIDs)
    readers = Self.positions(of: inputIDs)
    self.steps = steps
  }

  /// The positions listing each id in `idsByPosition`, ascending.
  private static func positions(of idsByPosition: [[Int]]) -> [Int: [Int]] {
    idsByPosition.indices.reduce(into: [:]) { positions, index in
      for valueID in idsByPosition[index] { positions[valueID, default: []].append(index) }
    }
  }

  /// The ids the step at `index` reads: its `inputIDs` and its animation's target ids.
  func reads(ofStep index: Int) -> [Int] {
    inputIDs[index] + animationTargetIDs[index, default: []]
  }

  /// `seeds` and the outputs of every step reading an id in the result. O(ids + reads).
  func idsReached(from seeds: Set<Int>) -> Set<Int> {
    Self.closure(of: seeds) { valueID in
      readers[valueID, default: []].flatMap { outputIDs[$0] }
    }
  }

  /// The ids whose values at a walk's start can move what the walk leaves: forward reads and
  /// `componentValueIDs`; empty when no step reads a later write. O(steps + reads)
  func idsReadFromAWalksStart(componentValueIDs: Set<Int>) -> [Int] {
    var forwardReadIDs: Set<Int> = []
    for index in inputIDs.indices {
      for valueID in reads(ofStep: index)
      where writers[valueID]?.last.map({ $0 >= index }) ?? false {
        forwardReadIDs.insert(valueID)
      }
    }
    guard !forwardReadIDs.isEmpty else { return [] }

    return Array(forwardReadIDs.union(componentValueIDs))
  }

  /// The walk settling each forward read a draw or `PaintData` reaches (cycles aside, but a lone
  /// `RUN_ACTION` counter, as in AndroidX); other forward reads keep their lag. O(steps + reads)
  func settleWalk() -> ParsedDependencyOrderWalk {
    let reads = PassReads(inputIDs: settleReads(), outputIDs: outputIDs)
    var feedsACanvas = steps.map(\.isCanvasRead)
    var pendingFeeders = steps.indices.filter { steps[$0].isCanvasRead }
    while let step = pendingFeeders.popLast() {
      for read in reads.reads[step] where !feedsACanvas[read.writer] {
        feedsACanvas[read.writer] = true
        pendingFeeders.append(read.writer)
      }
    }
    var isMember = [Bool](repeating: false, count: inputIDs.count)
    var pendingSteps: [Int] = []
    func include(_ step: Int) {
      let isCounter = steps[step].isRunAction && !reads.sharesACycle[step]
      guard !reads.isCyclic[step] || isCounter, !isMember[step] else { return }
      isMember[step] = true
      pendingSteps.append(step)
    }
    for step in reads.reads.indices where feedsACanvas[step] {
      for read in reads.reads[step] where read.isForward { include(read.writer) }
    }
    while let step = pendingSteps.popLast() {
      for read in reads.reads[step] { include(read.writer) }
    }
    return reads.dependencyOrderWalk(of: isMember)
  }

  /// Each step's `reads(ofStep:)` except the target ids whose writer reads the tween back: AndroidX
  /// restarts such a tween once per paint, so that edge closes no cycle
  /// (review-kit/research/androidx-logs/out-tweencycle-*.txt). O(steps + reads)
  private func settleReads() -> [[Int]] {
    let readsWithTargets = PassReads(
      inputIDs: inputIDs.indices.map(reads(ofStep:)), outputIDs: outputIDs)
    return inputIDs.indices.map { index in
      let components = readsWithTargets.stronglyConnectedComponent
      let closesACycle = Set(
        readsWithTargets.reads[index].filter { components[$0.writer] == components[index] }
          .map(\.valueID))
      return inputIDs[index]
        + animationTargetIDs[index, default: []].filter { !closesACycle.contains($0) }
    }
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
  /// Whether each step is on a read cycle with another step: `r = s + 1; s = r + 1`.
  let sharesACycle: [Bool]
  /// Each step's strongly connected component, numbered in the order they finish.
  let stronglyConnectedComponent: [Int]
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
    (isCyclic, sharesACycle, stronglyConnectedComponent, writersFirstOrder) = Self.components(reads)
  }

  /// The members in `writersFirstOrder`, so one walk leaves each value as walks in wire order
  /// repeated until nothing moves. No two members share a cycle; a member reading its own write (a
  /// lone `RUN_ACTION` counter) runs once. O(steps + member reads and writes).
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

  /// Per step, whether it is on a read cycle, whether another step shares it and its strongly
  /// connected component, and the steps in the order Tarjan's components finish, which puts
  /// writers before their readers. Iterative, O(steps + reads).
  private static func components(
    _ reads: [[Read]]
  ) -> (isCyclic: [Bool], sharesACycle: [Bool], component: [Int], order: [Int]) {
    let unvisited = -1
    var visitOrder = [Int](repeating: unvisited, count: reads.count)
    var lowLink = visitOrder
    var onStack = [Bool](repeating: false, count: reads.count)
    var isCyclic = onStack
    var sharesACycle = onStack
    var component = visitOrder
    var componentCount = 0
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
          let hasOtherMembers = order.count - firstMember > 1
          let componentIsCyclic = hasOtherMembers || reads[step].contains { $0.writer == step }
          for member in order[firstMember...] {
            isCyclic[member] = componentIsCyclic
            sharesACycle[member] = hasOtherMembers
            component[member] = componentCount
          }
          componentCount += 1
        }
        if let parent = frames.last?.step { lowLink[parent] = min(lowLink[parent], lowLink[step]) }
      }
    }
    return (isCyclic, sharesACycle, component, order)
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

// What an action reads and writes, as the step graph orders it.
extension ParsedAction {
  /// The value id running this action writes, and whether a number; nil for an effect.
  var output: (valueID: Int, isNumeric: Bool)? {
    switch self {
    case .integerExpression(let targetID, _), .floatExpression(let targetID, _),
      .integerValue(let targetID, _), .floatValue(let targetID, _):
      (targetID, true)
    case .textValue(let targetID, _): (targetID, false)
    case .named, .hostAction, .hostMetadataAction, .haptic, .playSound: nil
    }
  }

  /// A visitor over the value ids running this action reads, each with whether it reads a number
  /// there rather than a text. An expression action evaluates the operands of its expression in
  /// `floatExpressions` or `integerExpressions` where it runs; an integer action naming an integer
  /// constant instead reads the value at that id; a tone reads its parameters in `sounds`.
  func forEachInputID(
    floatExpressions: [Int: ParsedFloatExpression],
    integerExpressions: [Int: ParsedIntegerExpression], sounds: [Int: ParsedSound],
    _ body: (_ inputID: Int, _ isNumber: Bool) -> Void
  ) {
    func words(_ floatWords: some Sequence<UInt32>) {
      for floatWord in floatWords {
        if let inputID = NativeSwiftFloatExpression.referenceID(floatWord) { body(inputID, true) }
      }
    }
    switch self {
    case .floatValue(_, let valueWord): words([valueWord])
    case .named(let action):
      body(action.nameTextID, false)
      switch action.valueType {
      case NativeSwiftHostActionValueType.float, NativeSwiftHostActionValueType.integer:
        body(action.valueID, true)
      case NativeSwiftHostActionValueType.string: body(action.valueID, false)
      default: break
      }
    case .textValue(_, let textID), .hostMetadataAction(_, let textID): body(textID, false)
    case .playSound(let soundID):
      // The first parameter is the tone's tag, not a value (`NativeSwiftToneSynthesizer.tone`).
      if case .expression(let parameters) = sounds[soundID] { words(parameters.dropFirst()) }
    case .floatExpression(_, let expressionID):
      // The decoder refuses a float action whose expression is not declared.
      words(floatExpressions[expressionID]?.words ?? [])
    case .integerExpression(_, let expressionID):
      guard let expression = integerExpressions[expressionID] else {
        return body(expressionID, true)
      }

      _ = NativeSwiftIntegerExpression.references(
        where: {
          body($0, true)
          return false
        }, mask: expression.mask, tokens: expression.tokens)
    case .integerValue, .hostAction, .haptic: break
    }
  }

  /// Whether the action reaches the host (an action, a haptic, a sound) instead of writing a
  /// value.
  var isEffect: Bool {
    switch self {
    case .hostAction, .hostMetadataAction, .haptic, .playSound, .named: true
    case .integerExpression, .floatExpression, .integerValue, .floatValue, .textValue: false
    }
  }

  /// Whether running this action reads a number `isTarget` accepts: an expression's operands, not
  /// the expression's own id; a text holds no number.
  func readsNumber(
    where isTarget: (Int) -> Bool, floatExpressions: [Int: ParsedFloatExpression],
    integerExpressions: [Int: ParsedIntegerExpression], sounds: [Int: ParsedSound]
  ) -> Bool {
    var readsATarget = false
    forEachInputID(
      floatExpressions: floatExpressions, integerExpressions: integerExpressions, sounds: sounds
    ) { inputID, isNumber in
      readsATarget = readsATarget || (isNumber && isTarget(inputID))
    }
    return readsATarget
  }
}
