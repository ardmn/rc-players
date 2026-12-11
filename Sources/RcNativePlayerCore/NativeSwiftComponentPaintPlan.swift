import Foundation

/// AndroidX's paint loop (eea249910d72 CoreDocument.java:2466-2489): canvas operations in wire
/// order (CanvasLayout.java:214-229), each reading what the steps before it left, in the frame's
/// walk and the paint passes. A class, so a pass takes it without retaining each of its arrays.
final class ParsedComponentPaintPlan {
  /// Whether a canvas (not the root) draws or holds a `PaintData`: a frame walk that draws it
  /// settles its forward reads first.
  let drawsInCanvases: Bool
  /// The canvases whose commands read a reached value.
  let nodes: [ParsedNode]
  /// The component ids of `nodes`.
  let nodeIDs: Set<Int>
  /// The steps a pass, a drawing frame or a rerun runs before its wire-order walk, so a read
  /// before its id's last write takes the settled value (R40: AndroidX's one-frame lag is not
  /// copied).
  let settleWalk: ParsedDependencyOrderWalk

  /// The plan of `steps`, whose canvas reads run in the walk unless `drawsAtRoot`; `canvases` read
  /// ids a ComponentValue reaches. O(steps + reads).
  init(
    steps: [ParsedResolutionStep], drawsAtRoot: Bool, graph: ParsedStepGraph,
    canvases nodes: [ParsedNode]
  ) {
    drawsInCanvases = !drawsAtRoot && steps.contains { $0.isCanvasRead }
    self.nodes = nodes
    nodeIDs = Set(nodes.map(\.componentID))
    settleWalk = graph.settleWalk(of: Array(steps.indices))
  }
}
