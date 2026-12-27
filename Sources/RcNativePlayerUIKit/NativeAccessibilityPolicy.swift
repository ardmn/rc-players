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
  let role: NativeAccessibilityRole?
  let mode: NativeAccessibilityMode
  let contentDescription: String?
  let text: String?
  let stateDescription: String?
  let isEnabled: Bool
  let isClickable: Bool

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

  var hidesDescendants: Bool {
    mode == .clearAndSet || mode == .merge || derivesLabelFromDescendants
  }

  func mergingBehavior(from descendant: NativeAccessibilityDescriptor) -> Self {
    guard mode == .merge else { return self }
    return NativeAccessibilityDescriptor(
      role: mergeRole ?? descendant.mergeRole,
      mode: mode,
      contentDescription: contentDescription,
      text: text,
      stateDescription: stateDescription ?? descendant.stateDescription,
      isEnabled: isEnabled && descendant.isEnabled,
      isClickable: isClickable || descendant.isClickable)
  }

  /// Whether merging `descendant` would change nothing, as for most descendants of a large group.
  func describesBehavior(of descendant: NativeAccessibilityDescriptor) -> Bool {
    (mergeRole != nil || descendant.mergeRole == nil)
      && (stateDescription != nil || descendant.stateDescription == nil)
      && (!isEnabled || descendant.isEnabled)
      && (isClickable || !descendant.isClickable)
  }

  private var mergeRole: NativeAccessibilityRole? {
    role == .unknown ? nil : role
  }

  /// `descendantLabels` is asked for only when the label uses it: collecting it reads the subtree.
  func resolvedLabel(descendantLabels: @autoclosure () -> [String]) -> String? {
    var fragments: [String] = []
    if let description = Self.nonBlank(contentDescription) { fragments.append(description) }
    if let text = Self.nonBlank(text) { fragments.append(text) }
    if mode == .merge || derivesLabelFromDescendants {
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
  /// its own, the first merged descendant that has one.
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
}

extension NativeAccessibilityNode {
  /// Adds `effectiveSemanticLabels`; one array for the whole subtree, as a group may be large.
  private func appendEffectiveSemanticLabels(to labels: inout [String]) {
    guard isSemanticallyVisible else { return }
    guard let descriptor = semanticDescriptor else {
      return appendSubtreeSemanticLabels(to: &labels)
    }
    let label =
      descriptor.mode == .merge
      ? descriptor.resolvedLabel(
        descendantLabels: semanticLocalLabels + descendantSemanticLabels)
      : descriptor.resolvedLabel(descendantLabels: [])
    if let label { labels.append(label) }
    if descriptor.mode == .set { appendSubtreeSemanticLabels(to: &labels) }
  }

  private func appendSubtreeSemanticLabels(to labels: inout [String]) {
    labels += semanticLocalLabels
    for child in semanticChildren { child.appendEffectiveSemanticLabels(to: &labels) }
  }

  /// The labels this subtree contributes to an ancestor that merges or derives its label.
  var effectiveSemanticLabels: [String] {
    var labels: [String] = []
    appendEffectiveSemanticLabels(to: &labels)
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
    let readsSubtree = descriptor.mode == .merge || descriptor.derivesLabelFromDescendants
    return readsSubtree && hasLabelInSubtree
  }

  private var hasLabelInSubtree: Bool {
    semanticLocalLabels.contains { NativeAccessibilityDescriptor.nonBlank($0) != nil }
      || semanticChildren.contains { $0.contributesSemanticLabel }
  }

  /// Whether `effectiveSemanticLabels` holds a label that is not blank.
  private var contributesSemanticLabel: Bool {
    guard isSemanticallyVisible else { return false }
    guard let descriptor = semanticDescriptor else { return hasLabelInSubtree }
    return descriptor.hasOwnLabel || (descriptor.mode != .clearAndSet && hasLabelInSubtree)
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
    var mergedDescriptor = own
    var descendantAction: (componentID: Int, clickActionTypes: [NativeSwiftGestureKind])?
    for child in semanticChildren {
      child.forEachEffectiveSemanticBehavior { descriptor, componentID, clickActionTypes in
        if !mergedDescriptor.describesBehavior(of: descriptor) {
          mergedDescriptor = mergedDescriptor.mergingBehavior(from: descriptor)
        }
        if descendantAction == nil, !clickActionTypes.isEmpty {
          descendantAction = (componentID, clickActionTypes)
        }
      }
    }
    let ownsAction = !semanticClickActionTypes.isEmpty
    return NativeAccessibilityBehavior(
      descriptor: mergedDescriptor,
      componentID: ownsAction
        ? semanticComponentID : descendantAction?.componentID ?? semanticComponentID,
      clickActionTypes: ownsAction
        ? semanticClickActionTypes : descendantAction?.clickActionTypes ?? [],
      acceptsPointerAction: ownsAction)
  }

  /// The descriptor, action component and gestures of each behavior this subtree contributes to an
  /// ancestor that merges, in document order.
  private func forEachEffectiveSemanticBehavior(
    _ body: (NativeAccessibilityDescriptor, Int, [NativeSwiftGestureKind]) -> Void
  ) {
    guard isSemanticallyVisible else { return }
    if let descriptor = semanticDescriptor {
      if descriptor.mode == .merge {
        guard let merged = semanticBehavior else { return }
        return body(merged.descriptor, merged.componentID, merged.clickActionTypes)
      }
      body(descriptor, semanticComponentID, semanticClickActionTypes)
      if descriptor.mode == .clearAndSet { return }
    }
    for child in semanticChildren { child.forEachEffectiveSemanticBehavior(body) }
  }
}

/// What the policy reads of one node, without the rest of its snapshot: a merging element reads this
/// of every descendant for each answer.
struct NativeSemanticNode {
  let descriptor: NativeAccessibilityDescriptor?
  let localLabels: [String]
  let clickActionTypes: [NativeSwiftGestureKind]
  let isVisible: Bool

  init(_ node: NativeSwiftNodeSnapshot) {
    descriptor = node.semanticDescriptor
    localLabels = node.semanticLocalLabels
    clickActionTypes = node.semanticClickActionTypes
    isVisible = node.isSemanticallyVisible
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
}
