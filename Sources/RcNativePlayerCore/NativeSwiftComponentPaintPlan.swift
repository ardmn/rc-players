import Foundation

/// The canvases `paintCommands` repaints when a component shows another size (AndroidX's paint
/// loop, eea249910d72 CoreDocument.java:2466-2489). A class, so a pass takes it without retaining
/// each of its arrays.
final class ParsedComponentPaintPlan {
  /// The canvases whose commands read a reached value.
  let nodes: [ParsedNode]
  /// The component ids of `nodes`.
  let nodeIDs: Set<Int>

  /// The plan of `canvases`, which read ids a ComponentValue reaches.
  init(canvases nodes: [ParsedNode]) {
    self.nodes = nodes
    nodeIDs = Set(nodes.map(\.componentID))
  }
}
