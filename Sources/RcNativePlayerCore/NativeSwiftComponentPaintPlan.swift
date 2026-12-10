import Foundation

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
