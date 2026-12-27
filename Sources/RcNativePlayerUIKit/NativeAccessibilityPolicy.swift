import Foundation

#if canImport(RcNativePlayerCore)
  import RcNativePlayerCore
#endif

enum NativeAccessibilityRole: Int, Sendable {
  case button = 0
  case checkbox = 1
  case toggle = 2
  case radioButton = 3
  case tab = 4
  case image = 5
  case dropdownList = 6
  case picker = 7
  case carousel = 8
  case unknown = 9
}

enum NativeAccessibilityMode: Int, Sendable {
  case set = 0
  case clearAndSet = 1
  case merge = 2
}

enum NativeAccessibilityElementKind: Equatable, Sendable {
  case button
  case checkbox
  case toggle
  case radioButton
  case tab
  case image
  case dropdownList
  case picker
  case carousel
  case generic
}

/// The accessibility identifier of the view that draws the document component `componentID`, on
/// both hosts; UI and unit tests find a component's view by it.
func nativeComponentAccessibilityIdentifier(componentID: Int) -> String {
  "rc-native-component-\(componentID)"
}

struct NativeAccessibilityDescriptor: Equatable, Sendable {
  private(set) var role: NativeAccessibilityRole?
  let mode: NativeAccessibilityMode
  let contentDescription: String?
  let text: String?
  private(set) var stateDescription: String?
  private(set) var isEnabled: Bool
  private(set) var isClickable: Bool

  var elementKind: NativeAccessibilityElementKind {
    switch role {
    case .button: .button
    case .checkbox: .checkbox
    case .toggle: .toggle
    case .radioButton: .radioButton
    case .tab: .tab
    case .image: .image
    case .dropdownList: .dropdownList
    case .picker: .picker
    case .carousel: .carousel
    case .unknown, nil: isClickable ? .button : .generic
    }
  }

  var hasOwnLabel: Bool {
    Self.nonBlank(contentDescription) != nil || Self.nonBlank(text) != nil
  }

  var derivesLabelFromDescendants: Bool {
    guard !hasOwnLabel else { return false }
    switch elementKind {
    case .button, .checkbox, .toggle, .radioButton, .tab, .dropdownList, .picker, .carousel:
      return true
    case .image, .generic:
      return false
    }
  }

  /// Whether the label holds what the descendants say.
  var readsDescendantLabels: Bool { mode == .merge || derivesLabelFromDescendants }

  var hidesDescendants: Bool {
    mode == .clearAndSet || mode == .merge || derivesLabelFromDescendants
  }

  /// Adds what a descendant does to a merging node: its role and state if the node has none, and
  /// whether it is enabled and clickable. In place, as a group may have hundreds of descendants.
  mutating func mergeBehavior(of descendant: NativeAccessibilityDescriptor) {
    guard mode == .merge else { return }
    if mergeRole == nil { role = descendant.mergeRole }
    if stateDescription == nil { stateDescription = descendant.stateDescription }
    isEnabled = isEnabled && descendant.isEnabled
    isClickable = isClickable || descendant.isClickable
  }

  private var mergeRole: NativeAccessibilityRole? {
    role == .unknown ? nil : role
  }

  /// `descendantLabels` is asked for only when the label uses it: collecting it reads the subtree.
  func resolvedLabel(descendantLabels: @autoclosure () -> [String]) -> String? {
    var fragments: [String] = []
    if let description = Self.nonBlank(contentDescription) { fragments.append(description) }
    if let text = Self.nonBlank(text) { fragments.append(text) }
    if readsDescendantLabels {
      fragments += descendantLabels().compactMap(Self.nonBlank)
    }
    if fragments.count < 2 { return fragments.first }
    var seen = Set<String>()
    let unique = fragments.filter { seen.insert($0).inserted }
    return unique.joined(separator: ", ")
  }

  static func nonBlank(_ value: String?) -> String? {
    // A visible ASCII character first is the common case, and trimming is slow.
    if let first = value?.utf8.first, (0x21...0x7E).contains(first) { return value }
    guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      return nil
    }
    return value
  }
}

/// What a renderer announces for one semantic node: the (possibly merged) descriptor, and the
/// component whose tap an activation dispatches.
struct NativeAccessibilityBehavior: Equatable, Sendable {
  let descriptor: NativeAccessibilityDescriptor
  /// The component an activation taps: the node itself, or for a merging node without an action of
  /// its own, the topmost merged descendant that takes a tap.
  let componentID: Int
  let clickActionTypes: [NativeSwiftGestureKind]
  /// Whether the node itself accepts the pointer action, rather than a merged descendant.
  let acceptsPointerAction: Bool

  /// Whether activating this node dispatches a tap: an enabled node with a tap action.
  var activatesTap: Bool {
    descriptor.isEnabled && clickActionTypes.contains(.tap)
  }
}

/// A document node as the accessibility policy reads it, so each host resolves roles, labels,
/// merging and hiding identically from its own node model.
protocol NativeAccessibilityNode {
  var semanticComponentID: Int { get }
  /// Nil when the node carries no accessibility semantics and is not clickable.
  var semanticDescriptor: NativeAccessibilityDescriptor? { get }
  /// The text and image descriptions the node itself draws, before any descendant's.
  var semanticLocalLabels: [String] { get }
  /// The gestures the node accepts; empty when it is disabled.
  var semanticClickActionTypes: [NativeSwiftGestureKind] { get }
  var isSemanticallyVisible: Bool { get }
  var semanticChildren: [Self] { get }
  /// Where the node lies among its siblings: a higher one is pressed first.
  var semanticZIndex: Float { get }
}

/// A component and the gestures it takes.
typealias NativeAccessibilityAction = (
  componentID: Int, clickActionTypes: [NativeSwiftGestureKind]
)

extension NativeAccessibilityNode {
  /// Gives `body` each label this subtree contributes to an ancestor that merges or derives its
  /// label, in document order, until `body` returns false. Returns whether it never did.
  @discardableResult
  private func forEachEffectiveSemanticLabel(_ body: (String) -> Bool) -> Bool {
    guard isSemanticallyVisible else { return true }
    guard let descriptor = semanticDescriptor else { return forEachSubtreeSemanticLabel(body) }
    let label =
      descriptor.mode == .merge
      ? resolvedSemanticLabel : descriptor.resolvedLabel(descendantLabels: [])
    if let label, !body(label) { return false }
    return descriptor.mode != .set || forEachSubtreeSemanticLabel(body)
  }

  private func forEachSubtreeSemanticLabel(_ body: (String) -> Bool) -> Bool {
    semanticLocalLabels.allSatisfy(body)
      && semanticChildren.allSatisfy { $0.forEachEffectiveSemanticLabel(body) }
  }

  /// The labels this subtree contributes to an ancestor that merges or derives its label.
  var effectiveSemanticLabels: [String] {
    var labels: [String] = []
    forEachEffectiveSemanticLabel {
      labels.append($0)
      return true
    }
    return labels
  }

  var descendantSemanticLabels: [String] {
    semanticChildren.flatMap { $0.effectiveSemanticLabels }
  }

  /// The label the node's own element announces, or nil when it has no semantic behavior or
  /// nothing to say.
  var resolvedSemanticLabel: String? {
    // The node's own descriptor: merging changes neither its description, text nor mode.
    guard let descriptor = semanticDescriptor else { return nil }
    return descriptor.resolvedLabel(
      descendantLabels: semanticLocalLabels + descendantSemanticLabels)
  }

  /// Whether `resolvedSemanticLabel` is not nil. Stops at the first label it finds.
  var hasSemanticLabel: Bool {
    guard let descriptor = semanticDescriptor else { return false }
    if descriptor.hasOwnLabel { return true }
    return descriptor.readsDescendantLabels
      && !forEachSubtreeSemanticLabel { NativeAccessibilityDescriptor.nonBlank($0) == nil }
  }

  /// The node's semantic element, if it has one: its own descriptor, or for a merging node, the
  /// descriptor with its descendants' role, state, enablement and action folded in.
  var semanticBehavior: NativeAccessibilityBehavior? {
    guard let own = semanticDescriptor else { return nil }
    guard own.mode == .merge else {
      return NativeAccessibilityBehavior(
        descriptor: own, componentID: semanticComponentID,
        clickActionTypes: semanticClickActionTypes,
        acceptsPointerAction: !semanticClickActionTypes.isEmpty)
    }
    let ownsAction = !semanticClickActionTypes.isEmpty
    let action =
      ownsAction ? (semanticComponentID, semanticClickActionTypes) : descendantTapAction
    return NativeAccessibilityBehavior(
      descriptor: mergedDescriptor(of: own),
      componentID: action?.componentID ?? semanticComponentID,
      clickActionTypes: action?.clickActionTypes ?? [],
      acceptsPointerAction: ownsAction)
  }

  /// Children in the order they are pressed through, last first: by `zIndex`, declaration order
  /// breaking ties (`LayoutComponent.stableSortByZIndex`).
  var childrenInPressOrder: [Self] {
    let children = semanticChildren
    guard children.contains(where: { $0.semanticZIndex != 0 }) else { return children }
    return children.enumerated().sorted {
      ($0.element.semanticZIndex, $0.offset) < ($1.element.semanticZIndex, $1.offset)
    }.map(\.element)
  }

  /// The tap a click on this node without a handler of its own runs: as in AndroidX's
  /// `Component.onClick`, the topmost child that takes it.
  private var descendantTapAction: NativeAccessibilityAction? {
    for child in childrenInPressOrder.reversed() {
      if let action = child.effectiveTapAction { return action }
    }
    return nil
  }

  /// The tap this subtree gives an ancestor that merges: a descendant's before the node's own.
  private var effectiveTapAction: NativeAccessibilityAction? {
    guard isSemanticallyVisible else { return nil }
    guard let mode = semanticDescriptor?.mode else { return descendantTapAction }
    let gestures = semanticClickActionTypes
    let ownAction = gestures.contains(.tap) ? (semanticComponentID, gestures) : nil
    let hidesDescendants = mode == .clearAndSet || mode == .merge && !gestures.isEmpty
    return hidesDescendants ? ownAction : descendantTapAction ?? ownAction
  }

  /// `own` with the role, state and enablement of the descendants folded in, in document order.
  private func mergedDescriptor(
    of own: NativeAccessibilityDescriptor
  ) -> NativeAccessibilityDescriptor {
    var merged = own
    for child in semanticChildren {
      child.forEachEffectiveSemanticDescriptor { merged.mergeBehavior(of: $0) }
    }
    return merged
  }

  /// The descriptor of each behavior this subtree contributes to an ancestor that merges, in
  /// document order.
  private func forEachEffectiveSemanticDescriptor(_ body: (NativeAccessibilityDescriptor) -> Void) {
    guard isSemanticallyVisible else { return }
    if let descriptor = semanticDescriptor {
      if descriptor.mode == .merge { return body(mergedDescriptor(of: descriptor)) }
      body(descriptor)
      if descriptor.mode == .clearAndSet { return }
    }
    for child in semanticChildren { child.forEachEffectiveSemanticDescriptor(body) }
  }
}

/// The document core's resolved node, read the way the UIKit host's `NativeNode` reads it.
extension NativeSwiftNodeSnapshot: NativeAccessibilityNode {
  var semanticComponentID: Int { componentID }

  var semanticDescriptor: NativeAccessibilityDescriptor? {
    let clickable = isClickable || accessibility?.isClickable == true
    guard accessibility != nil || clickable else { return nil }
    // A clickable node without semantics of its own is a button, as on UIKit.
    let role: NativeAccessibilityRole?
    if let accessibility {
      role = NativeAccessibilityRole(rawValue: accessibility.role)
    } else {
      role = clickable ? .button : nil
    }
    return NativeAccessibilityDescriptor(
      role: role,
      mode: accessibility.flatMap { NativeAccessibilityMode(rawValue: $0.mode) } ?? .set,
      contentDescription: accessibility?.contentDescription,
      text: accessibility?.text ?? text?.value,
      stateDescription: accessibility?.stateDescription,
      isEnabled: accessibility?.isEnabled ?? true,
      isClickable: clickable)
  }

  /// The UIKit host's order: the node's own description and text, then what its draw commands
  /// say, then its promoted text, which the UIKit host appends as one more draw command.
  var semanticLocalLabels: [String] {
    var labels: [String] = []
    if let description = accessibility?.contentDescription { labels.append(description) }
    if let ownText = accessibility?.text ?? text?.value { labels.append(ownText) }
    for command in commands {
      if let drawnText = command.text { labels.append(drawnText) }
      if let description = command.image?.contentDescription { labels.append(description) }
    }
    if let promoted = text?.value { labels.append(promoted) }
    return labels
  }

  var semanticClickActionTypes: [NativeSwiftGestureKind] {
    (accessibility?.isEnabled ?? true) ? supportedGestures : []
  }

  var isSemanticallyVisible: Bool { visibility == NativeSwiftVisibility.visible }

  var semanticChildren: [NativeSwiftNodeSnapshot] { children }

  var semanticZIndex: Float { zIndex }
}
