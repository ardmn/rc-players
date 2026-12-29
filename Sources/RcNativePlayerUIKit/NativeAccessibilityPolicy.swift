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

/// What VoiceOver says a component is and does; a merging one adds what its descendants say.
struct NativeAccessibilityState: Equatable, Sendable {
  let role: NativeAccessibilityRole?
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

  /// Private to this file, as only the walk over a merging node's descendants may combine two.
  fileprivate func merging(_ descendant: Self) -> Self {
    Self(
      role: mergeRole == nil ? descendant.mergeRole : role,
      stateDescription: stateDescription ?? descendant.stateDescription,
      isEnabled: isEnabled && descendant.isEnabled,
      isClickable: isClickable || descendant.isClickable)
  }

  /// The role a merging ancestor takes over; nil when there is none to take.
  var mergeRole: NativeAccessibilityRole? {
    role == .unknown ? nil : role
  }
}

struct NativeAccessibilityDescriptor: Equatable, Sendable {
  let mode: NativeAccessibilityMode
  let contentDescription: String?
  let text: String?
  /// The component's own, without what a merging one takes from its descendants.
  let state: NativeAccessibilityState

  var hasOwnLabel: Bool {
    Self.nonBlank(contentDescription) != nil || Self.nonBlank(text) != nil
  }

  var derivesLabelFromDescendants: Bool {
    guard !hasOwnLabel else { return false }
    switch state.elementKind {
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

/// What a renderer announces for one semantic node: the (possibly merged) state, and the
/// component whose tap an activation dispatches.
struct NativeAccessibilityBehavior: Equatable, Sendable {
  let state: NativeAccessibilityState
  /// The component an activation taps: the node itself, or for a merging node without a tap of
  /// its own, the topmost merged descendant that takes one.
  let componentID: Int
  let clickActionTypes: [NativeSwiftGestureKind]
  /// Whether the node itself accepts the pointer action, rather than a merged descendant.
  let acceptsPointerAction: Bool

  /// Whether activating this node dispatches a tap: an enabled node with a tap action.
  var activatesTap: Bool {
    state.isEnabled && clickActionTypes.contains(.tap)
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
    // What is inside comes too, so its words go one at a time: joined, the ancestor would not know
    // them when it meets them again.
    if descriptor.mode == .set {
      for label in [descriptor.contentDescription, descriptor.text] {
        if let label = NativeAccessibilityDescriptor.nonBlank(label), !body(label) { return false }
      }
      return forEachSubtreeSemanticLabel(body)
    }
    // An element that speaks for all it holds is one label: another may say the same number.
    let label =
      descriptor.mode == .merge
      ? resolvedSemanticLabel : descriptor.resolvedLabel(descendantLabels: [])
    return label.map(body) ?? true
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

  /// The node's semantic element, if it has one: its resolved state and the action it runs.
  var semanticBehavior: NativeAccessibilityBehavior? {
    guard let state = semanticAnswer({ $0 }, until: { _ in false }) else { return nil }
    let action = tapAction ?? (semanticComponentID, semanticClickActionTypes)
    return NativeAccessibilityBehavior(
      state: state, componentID: action.componentID,
      clickActionTypes: action.clickActionTypes,
      acceptsPointerAction: !semanticClickActionTypes.isEmpty)
  }

  /// What `answer` reads of the element's state. A merging node reads descendants only until
  /// `isAnswered`, as a group may have hundreds, so a half-merged state never leaves this.
  func semanticAnswer<Answer>(
    _ answer: (NativeAccessibilityState) -> Answer,
    until isAnswered: (NativeAccessibilityState) -> Bool
  ) -> Answer? {
    guard let own = semanticDescriptor else { return nil }
    var state = own.state
    if own.mode == .merge, !isAnswered(state) {
      _ = semanticChildren.allSatisfy {
        $0.forEachEffectiveSemanticState {
          state = state.merging($0)
          return !isAnswered(state)
        }
      }
    }
    return answer(state)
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

  /// Gives `body` the state of each behavior this subtree contributes to an ancestor that
  /// merges, in document order, until `body` returns false. Returns whether it never did.
  private func forEachEffectiveSemanticState(
    _ body: (NativeAccessibilityState) -> Bool
  ) -> Bool {
    guard isSemanticallyVisible else { return true }
    if let descriptor = semanticDescriptor {
      guard body(descriptor.state) else { return false }
      if descriptor.mode == .clearAndSet { return true }
    }
    return semanticChildren.allSatisfy { $0.forEachEffectiveSemanticState(body) }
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
      mode: accessibility.flatMap { NativeAccessibilityMode(rawValue: $0.mode) } ?? .set,
      contentDescription: accessibility?.contentDescription,
      text: accessibility?.text ?? text?.value,
      state: NativeAccessibilityState(
        role: role,
        stateDescription: accessibility?.stateDescription,
        isEnabled: accessibility?.isEnabled ?? true,
        isClickable: clickable))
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
