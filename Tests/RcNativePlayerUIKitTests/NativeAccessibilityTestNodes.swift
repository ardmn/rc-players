import RcNativePlayerCore

@testable import RcNativePlayerUIKit

/// A node for exercising the shared semantic resolution without a decoded document.
struct TestSemanticNode: NativeAccessibilityNode {
  var semanticComponentID: Int
  var semanticDescriptor: NativeAccessibilityDescriptor?
  var semanticLocalLabels: [String] = []
  var semanticClickActionTypes: [NativeSwiftGestureKind] = []
  var isSemanticallyVisible = true
  var semanticZIndex: Float = 0
  var semanticChildren: [TestSemanticNode] = []
}

/// A descriptor without a text of its own, enabled and not clickable unless told otherwise.
func descriptor(
  _ role: NativeAccessibilityRole?,
  mode: NativeAccessibilityMode = .set,
  label: String? = nil,
  state: String? = nil,
  enabled: Bool = true,
  clickable: Bool = false
) -> NativeAccessibilityDescriptor {
  NativeAccessibilityDescriptor(
    mode: mode, contentDescription: label, text: nil,
    state: NativeAccessibilityState(
      role: role, stateDescription: state, isEnabled: enabled, isClickable: clickable))
}

/// Counts how often anything but its id is read.
final class ReadCountingNode: NativeAccessibilityNode {
  let semanticComponentID: Int
  private let descriptor: NativeAccessibilityDescriptor?
  private let children: [ReadCountingNode]
  private(set) var readCount = 0

  init(componentID: Int, descriptor: NativeAccessibilityDescriptor?, children: [ReadCountingNode]) {
    semanticComponentID = componentID
    self.descriptor = descriptor
    self.children = children
  }

  var semanticDescriptor: NativeAccessibilityDescriptor? { counted(descriptor) }
  var semanticLocalLabels: [String] { counted([]) }
  var semanticClickActionTypes: [NativeSwiftGestureKind] { counted([]) }
  var isSemanticallyVisible: Bool { counted(true) }
  var semanticZIndex: Float { counted(0) }
  var semanticChildren: [ReadCountingNode] { counted(children) }

  private func counted<Value>(_ value: Value) -> Value {
    readCount += 1
    return value
  }
}
