import Foundation

/// The paint pass, AndroidX's paint loop (eea249910d72 CoreDocument.java:2466-2489): each canvas's
/// operations in wire order (CanvasLayout.java:214-229), each reading what the steps before it
/// left. A class, so a pass takes it without retaining each of its arrays.
final class ParsedComponentPaintPlan {
  /// What the frame's paint at the laid-out size runs, in wire order: every canvas operation, and
  /// the steps writing an id that both a canvas operation's write reaches and a canvas reads, so a
  /// read before that write shows it (R40: AndroidX's one-frame lag is not copied).
  let laidOutSizeSteps: [ParsedResolutionStep]
  /// What `paintCommands` runs at shown sizes, in wire order: `laidOutSizeSteps` less the draws of
  /// canvases outside `nodes`, and the steps writing an id that both a ComponentValue reaches and
  /// a canvas reads, which AndroidX reruns as dirty (CoreDocument.java:2298-2308).
  let shownSizeSteps: [ParsedResolutionStep]
  /// The inputs no pass step writes, recorded by the frame's walk in walk order: one per pass step
  /// outside canvases, of its inputs an earlier step writes, read where it stands; then the other
  /// shown-size inputs at the walk's end, so a forward read shows the settled value (R40) and
  /// `paintCommands` paints the frame's operands, never a later host write.
  let recordings: [(stepIndex: Int, inputIDs: [Int])]
  /// The recording the walk takes after its last step.
  var canvasInputsRecording: Int { recordings.count - 1 }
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
  /// Each of `laidOutSizeSteps`' position in `recordings`, nil for a canvas operation.
  let laidOutSizeRecordings: [Int?]
  /// Each of `shownSizeSteps`' position in `recordings`, nil for a canvas operation.
  let shownSizeRecordings: [Int?]

  /// The pass over `steps`, of which those `isInCanvas` are canvas operations; `canvases`, whose
  /// commands read `canvasInputIDs`, read ids `reached` from the ComponentValues. O(steps + reads).
  init(
    componentValues: [ParsedComponentValue], steps allSteps: [ParsedResolutionStep],
    isInCanvas: [Bool], graph: ParsedStepGraph, reaching reached: Set<Int>,
    canvases nodes: [ParsedNode], canvasInputIDs: Set<Int>
  ) {
    self.nodes = nodes
    nodeIDs = Set(nodes.map(\.componentID))
    let readByCanvases = graph.idsFeeding(canvasInputIDs)
    let reachedByCanvasWrites = graph.idsReached(
      from: Set(allSteps.indices.lazy.filter { isInCanvas[$0] }.flatMap { graph.outputIDs[$0] }))
    func writesARead(of reachedIDs: Set<Int>, _ index: Int) -> Bool {
      graph.outputIDs[index].contains { reachedIDs.contains($0) && readByCanvases.contains($0) }
    }
    let laidOutSizeIndices = allSteps.indices.filter {
      isInCanvas[$0] || writesARead(of: reachedByCanvasWrites, $0)
    }
    laidOutSizeSteps = laidOutSizeIndices.map { allSteps[$0] }
    let shownSizeIndices: [Int]
    if nodes.isEmpty {
      shownSizeIndices = []
    } else {
      let shownCanvases = Set(nodes.map(ObjectIdentifier.init))
      shownSizeIndices = allSteps.indices.filter { index in
        if case .draw(let draw) = allSteps[index] {
          return shownCanvases.contains(ObjectIdentifier(draw.node))
        }
        return isInCanvas[index] || writesARead(of: reachedByCanvasWrites, index)
          || writesARead(of: reached, index)
      }
    }
    shownSizeSteps = shownSizeIndices.map { allSteps[$0] }
    let written = Set(componentValues.map(\.valueID))
      .union((laidOutSizeIndices + shownSizeIndices).lazy.flatMap { graph.outputIDs[$0] })
    func unwrittenInputs(_ index: Int) -> Set<Int> {
      Set(graph.inputIDs[index]).subtracting(written)
    }
    /// The unwritten inputs of the step at `index` a walk step writes before it.
    func backwardReads(_ index: Int) -> Set<Int> {
      unwrittenInputs(index).filter { (graph.writers[$0]?.first ?? .max) < index }
    }
    let unwrittenSettledInputIDs = shownSizeIndices.reduce(into: Set<Int>()) { inputIDs, index in
      let inputs = unwrittenInputs(index)
      inputIDs.formUnion(isInCanvas[index] ? inputs : inputs.subtracting(backwardReads(index)))
    }
    var recordings: [(stepIndex: Int, inputIDs: [Int])] = []
    // The shown-size pass, when there is one, holds every laid-out step outside canvases.
    let recordedIndices = (nodes.isEmpty ? laidOutSizeIndices : shownSizeIndices).filter {
      !isInCanvas[$0]
    }
    let recordingOfStep = recordedIndices.reduce(into: [Int: Int]()) { recordingOfStep, index in
      recordingOfStep[index] = recordings.count
      recordings.append((index, Array(backwardReads(index))))
    }
    laidOutSizeRecordings = laidOutSizeIndices.map { recordingOfStep[$0] }
    shownSizeRecordings = shownSizeIndices.map { recordingOfStep[$0] }
    recordings.append((allSteps.count, Array(unwrittenSettledInputIDs)))
    self.recordings = recordings
    writtenIDs = Array(written.union(recordings.lazy.flatMap(\.inputIDs)))
    shownSizeSettleWalk = graph.settleWalk(of: shownSizeIndices)
  }
}
