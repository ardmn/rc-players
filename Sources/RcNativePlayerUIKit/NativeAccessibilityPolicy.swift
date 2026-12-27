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

  /// The role a merging ancestor takes over; nil when there is none to take.
  var mergeRole: NativeAccessibilityRole? {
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
  /// The component an activation taps: the node itself, or for a merging node without a tap of
  /// its own, the topmost merged descendant that takes one.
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
  /// Where a group's press finds the node among its siblings: a higher one goes first. 0 before
  /// compositional measurement, where AndroidX presses the last declared one
  /// (`Component.getZOrderedChildren`).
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

  /// The node's semantic element, if it has one: its resolved descriptor and the action it runs.
  var semanticBehavior: NativeAccessibilityBehavior? {
    guard let descriptor = resolvedSemanticDescriptor else { return nil }
    let action = tapAction ?? (semanticComponentID, semanticClickActionTypes)
    return NativeAccessibilityBehavior(
      descriptor: descriptor, componentID: action.componentID,
      clickActionTypes: action.clickActionTypes,
      acceptsPointerAction: !semanticClickActionTypes.isEmpty)
  }

  /// The node's own descriptor, and for a merging node with its descendants' role, state and
  /// enablement folded in, in document order.
  var resolvedSemanticDescriptor: NativeAccessibilityDescriptor? {
    resolvedSemanticDescriptor { _ in false }
  }

  /// The same, read only until it answers what the caller asks: a group may have hundreds of
  /// descendants.
  func resolvedSemanticDescriptor(
    until isAnswered: (NativeAccessibilityDescriptor) -> Bool
  ) -> NativeAccessibilityDescriptor? {
    guard var resolved = semanticDescriptor else { return nil }
    guard resolved.mode == .merge, !isAnswered(resolved) else { return resolved }
    _ = semanticChildren.allSatisfy {
      $0.forEachEffectiveSemanticDescriptor {
        resolved.mergeBehavior(of: $0)
        return !isAnswered(resolved)
      }
    }
    return resolved
  }

  /// Children in the order they are pressed through, last first: by `zIndex`, declaration order
  /// breaking ties (`LayoutComponent.stableSortByZIndex`).
  func childrenInPressOrder(by zIndex: (Self) -> Float) -> [Self] {
    let children = semanticChildren
    guard children.contains(where: { zIndex($0) != 0 }) else { return children }
    // The comparisons read no component: a pointer asks for this order at each move.
    return children.enumerated().map { (zIndex: zIndex($1), place: $0) }
      .sorted { ($0.zIndex, $0.place) < ($1.zIndex, $1.place) }
      .map { children[$0.place] }
  }

  /// The tap this element runs: its own, or for a merging one its topmost child's.
  private var tapAction: NativeAccessibilityAction? {
    let gestures = semanticClickActionTypes
    if gestures.contains(.tap) { return (semanticComponentID, gestures) }
    return semanticDescriptor?.mode == .merge ? descendantTapAction : nil
  }

  private var descendantTapAction: NativeAccessibilityAction? {
    for child in childrenInPressOrder(by: { $0.semanticZIndex }).reversed() {
      if let action = child.mergedTapAction { return action }
    }
    return nil
  }

  /// The tap this subtree gives an ancestor that merges: an element runs what it runs by itself,
  /// and what it clears stays out of reach.
  private var mergedTapAction: NativeAccessibilityAction? {
    guard isSemanticallyVisible else { return nil }
    guard let mode = semanticDescriptor?.mode else { return descendantTapAction }
    return tapAction ?? (mode == .set ? descendantTapAction : nil)
  }

  /// Gives `body` the descriptor of each behavior this subtree contributes to an ancestor that
  /// merges, in document order, until `body` returns false. Returns whether it never did.
  private func forEachEffectiveSemanticDescriptor(
    _ body: (NativeAccessibilityDescriptor) -> Bool
  ) -> Bool {
    guard isSemanticallyVisible else { return true }
    if let descriptor = semanticDescriptor {
      guard body(descriptor) else { return false }
      if descriptor.mode == .clearAndSet { return true }
    }
    return semanticChildren.allSatisfy { $0.forEachEffectiveSemanticDescriptor(body) }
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

  var semanticZIndex: Float {
    measureVersion >= NativeSwiftMeasureVersion.compositional ? zIndex : 0
  }
}
