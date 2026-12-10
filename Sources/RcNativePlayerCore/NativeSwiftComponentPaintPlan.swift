import Foundation

/// The paint passes, AndroidX's paint loop (eea249910d72 CoreDocument.java:2466-2489): the frame's
/// whole walk again, canvas operations in wire order (CanvasLayout.java:214-229), each reading what
/// the steps before it left. A class, so a pass takes it without retaining each of its arrays.
final class ParsedComponentPaintPlan {
  /// Whether a step draws or is a `PaintData` that the frame's walk leaves to the paint passes.
  let paintsAfterTheWalk: Bool
  /// The canvases whose commands read a reached value.
  let nodes: [ParsedNode]
  /// The component ids of `nodes`.
  let nodeIDs: Set<Int>
  /// The steps a pass, or a frame's rerun, runs before its wire-order walk, so a read before its
  /// id's last write takes the settled value (R40: AndroidX's one-frame lag is not copied).
  let settleWalk: ParsedDependencyOrderWalk

  /// The passes over `steps`, which draw after the walk unless `drawsAtRoot`; `canvases` read ids a
  /// ComponentValue reaches. O(steps + reads).
  init(
    steps: [ParsedResolutionStep], drawsAtRoot: Bool, graph: ParsedStepGraph,
    canvases nodes: [ParsedNode]
  ) {
    paintsAfterTheWalk = !drawsAtRoot && steps.contains { $0.isCanvasRead }
    self.nodes = nodes
    nodeIDs = Set(nodes.map(\.componentID))
    settleWalk = graph.settleWalk(of: Array(steps.indices))
  }
}
