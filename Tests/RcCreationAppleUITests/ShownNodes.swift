@_spi(RemoteComposeController) import RcNativePlayerCore

extension NativeSwiftNodeSnapshot {
  /// This node and every descendant, depth first, gone ones included.
  var allNodes: [NativeSwiftNodeSnapshot] { [self] + children.flatMap(\.allNodes) }

  /// This node and its descendants the player shows, depth first: none under a gone node, as a
  /// switch's other states are.
  var shownNodes: [NativeSwiftNodeSnapshot] {
    visibility == NativeSwiftVisibility.gone ? [] : [self] + children.flatMap(\.shownNodes)
  }

  /// The text runs among ``shownNodes``, in the same order.
  var shownTexts: [String] { shownNodes.compactMap(\.text?.value) }

  /// The colours this node alone paints with: its background, its drawing and its text.
  var paintedColors: [UInt32] {
    [backgroundARGB, text?.colorARGB].compactMap { $0 } + commands.map(\.colorARGB)
  }
}
