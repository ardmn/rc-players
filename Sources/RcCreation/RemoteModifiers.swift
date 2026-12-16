import RcWireOperations

/// The outline of a background or a clip.
public enum RemoteShape: Hashable, Sendable {
  case rectangle
  /// A rectangle with each corner rounded by its own radius, in points.
  case roundedCorners(
    topLeading: Double, topTrailing: Double, bottomLeading: Double, bottomTrailing: Double)

  /// A rectangle with every corner rounded by `cornerRadius` points.
  public static func roundedRectangle(cornerRadius: Double) -> RemoteShape {
    .roundedCorners(
      topLeading: cornerRadius, topTrailing: cornerRadius, bottomLeading: cornerRadius,
      bottomTrailing: cornerRadius)
  }
}

/// A view's edges, for ``RemoteView/padding(_:_:)``.
public struct RemoteEdgeSet: OptionSet, Hashable, Sendable {
  public let rawValue: UInt8
  public init(rawValue: UInt8) { self.rawValue = rawValue }

  public static let top = RemoteEdgeSet(rawValue: 1 << 0)
  public static let leading = RemoteEdgeSet(rawValue: 1 << 1)
  public static let bottom = RemoteEdgeSet(rawValue: 1 << 2)
  public static let trailing = RemoteEdgeSet(rawValue: 1 << 3)
  public static let horizontal: RemoteEdgeSet = [.leading, .trailing]
  public static let vertical: RemoteEdgeSet = [.top, .bottom]
  public static let all: RemoteEdgeSet = [.horizontal, .vertical]
}

/// Insets on each edge, in points.
public struct RemoteEdgeInsets: Hashable, Sendable {
  public var top: RemoteFloat
  public var leading: RemoteFloat
  public var bottom: RemoteFloat
  public var trailing: RemoteFloat

  public init(
    top: RemoteFloat = 0, leading: RemoteFloat = 0, bottom: RemoteFloat = 0,
    trailing: RemoteFloat = 0
  ) {
    self.top = top
    self.leading = leading
    self.bottom = bottom
    self.trailing = trailing
  }
}

/// The largest a ``RemoteView/frame(maxWidth:maxHeight:)`` lets a view grow: all the space it
/// is offered, or a fraction of it.
public struct RemoteMaxLength: Hashable, Sendable {
  let fraction: Double

  /// All the space the parent offers.
  public static let infinity = RemoteMaxLength(fraction: 1)

  /// `fraction` (0 to 1) of the space the parent offers.
  public static func fraction(_ fraction: Double) -> RemoteMaxLength {
    RemoteMaxLength(fraction: fraction)
  }
}

/// What a tap does.
public struct RemoteAction: Hashable, Sendable {
  enum Kind: Hashable, Sendable {
    case host(id: Int)
    case hostNamed(String, HostValue)
    /// Writes a string variable from an expression.
    case setString(RemoteString.Node, RemoteString)
    /// Writes a float variable from an expression.
    case setFloatTo(RemoteFloat.Node, RemoteFloat)
    /// Writes an integer variable (an `Int`, a `Bool` or a state enum's case) from an expression.
    case setIntTo(RemoteInt.Node, RemoteInt)
  }

  enum HostValue: Hashable, Sendable {
    case none
    case float(RemoteFloat)
    case int(RemoteVariable<Int>)
    case string(RemoteString)
  }

  let kind: Kind

  /// Tells the host action `id` happened (`HostAction`). An id outside 32 bits fails to encode
  /// with ``RemoteEncodingError/integerOutOfRange(_:)``.
  public static func host(id: Int) -> RemoteAction { RemoteAction(kind: .host(id: id)) }

  /// Tells the host the action `name` happened (`HostNamedAction`).
  public static func host(_ name: String) -> RemoteAction {
    RemoteAction(kind: .hostNamed(name, .none))
  }

  /// Tells the host the action `name` happened, with the value of `value` when it did.
  public static func host(_ name: String, value: RemoteFloat) -> RemoteAction {
    RemoteAction(kind: .hostNamed(name, .float(value)))
  }

  public static func host(_ name: String, value: RemoteVariable<Int>) -> RemoteAction {
    RemoteAction(kind: .hostNamed(name, .int(value)))
  }

  public static func host(_ name: String, value: RemoteString) -> RemoteAction {
    RemoteAction(kind: .hostNamed(name, .string(value)))
  }

  /// Writes `value` to `variable`, in the document.
  public static func set(_ variable: RemoteVariable<Double>, to value: Double) -> RemoteAction {
    .set(RemoteBinding(variable), to: RemoteFloat(value))
  }

  public static func set(_ variable: RemoteVariable<Int>, to value: Int) -> RemoteAction {
    .set(RemoteBinding(variable), to: RemoteInt(value))
  }

  /// Writes `value` to `variable`, `"Count \(count)"`: a variable directly, a computed text as the
  /// last frame computed it, as AndroidX does; before the first frame, computed from the current
  /// values.
  public static func set(_ variable: RemoteVariable<String>, to value: RemoteString) -> RemoteAction
  {
    .set(RemoteBinding(variable), to: value)
  }

  /// Writes the Swift string `value` to `variable`. Disfavoured so that a literal or an
  /// interpolation builds a play-time ``RemoteString``.
  @_disfavoredOverload
  public static func set(_ variable: RemoteVariable<String>, to value: String) -> RemoteAction {
    .set(variable, to: RemoteString(value))
  }

  public static func set(
    _ variable: RemoteVariable<RemoteVisibility>, to value: RemoteVisibility
  ) -> RemoteAction {
    RemoteAction(
      kind: .setIntTo(
        RemoteComponentVisibility.value(of: variable).node, RemoteInt(Int(value.wire))))
  }

  public static func set(_ variable: RemoteVariable<Bool>, to value: Bool) -> RemoteAction {
    .set(RemoteBinding(variable), to: RemoteBool(value))
  }

  /// Flips `variable`: what a switch does when tapped.
  public static func toggle(_ variable: RemoteVariable<Bool>) -> RemoteAction {
    .toggle(RemoteBinding(variable))
  }

  /// Writes `value`, evaluated when the action runs, to `variable`: `.set(count, to: count + 1)`.
  public static func set(_ variable: RemoteVariable<Double>, to value: RemoteFloat)
    -> RemoteAction
  {
    .set(RemoteBinding(variable), to: value)
  }

  public static func set(_ variable: RemoteVariable<Int>, to value: RemoteInt) -> RemoteAction {
    .set(RemoteBinding(variable), to: value)
  }

  /// Adds `step` to `variable`, kept within `range`: a stepper's buttons.
  public static func increment(
    _ variable: RemoteVariable<Double>, by step: Double = 1, in range: ClosedRange<Double>
  ) -> RemoteAction {
    .set(variable, to: (variable + RemoteFloat(step)).clamped(to: range))
  }

  public static func increment(
    _ variable: RemoteVariable<Int>, by step: Int = 1, in range: ClosedRange<Int>
  ) -> RemoteAction {
    .set(variable, to: (RemoteInt(variable) + RemoteInt(step)).clamped(to: range))
  }
}

extension RemoteAction {
  /// Checks the actions of a view's tap modifiers, one list per modifier, so the values a tap
  /// writes are the same on AndroidX and the native player (see RC_SWIFT_CREATION.md).
  ///
  /// - Throws: ``RemoteEncodingError/tapModifiersShareVariable`` when one modifier writes a value
  ///   another reads or writes; ``RemoteEncodingError/textSetterReadsEarlierWrite`` when a text
  ///   setter reads an earlier write of its own modifier;
  ///   ``RemoteEncodingError/variableReadAfterHostAction`` when an action reads a variable after
  ///   a host action, in the order AndroidX runs the tap.
  static func validateTap(_ actionsByModifier: [[RemoteAction]]) throws(RemoteEncodingError) {
    let accesses = actionsByModifier.map(TapAccess.init)
    for (index, access) in accesses.enumerated() {
      for other in accesses[(index + 1)...] where access.conflicts(with: other) {
        throw .tapModifiersShareVariable
      }
    }
    for actions in actionsByModifier { try validateOrderWithinModifier(actions) }
    try validateNoReadAfterHostAction(actionsByModifier.reversed().joined())
  }

  /// AndroidX calls the host in place, running tap modifiers last first in the wire
  /// (`ComponentModifiers.java:270`); the native player after the tap (RC_SWIFT_CREATION.md).
  private static func validateNoReadAfterHostAction(
    _ androidXOrder: some Sequence<RemoteAction>
  ) throws(RemoteEncodingError) {
    var afterHostAction = false
    for action in androidXOrder {
      if afterHostAction, action.readsVariable { throw .variableReadAfterHostAction }
      afterHostAction = afterHostAction || action.isHostAction
    }
  }

  private static func validateOrderWithinModifier(
    _ actions: [RemoteAction]
  ) throws(RemoteEncodingError) {
    var written: Set<TapOperand> = []
    for action in actions {
      if case .setString(_, let newText) = action.kind,
        !written.isDisjoint(with: TapOperand.text(newText.node).computedInputs)
      {
        throw .textSetterReadsEarlierWrite
      }
      written.formUnion(action.writes)
    }
  }

  /// The values one tap modifier's actions write and read.
  private struct TapAccess {
    let writes: Set<TapOperand>
    let reads: Set<TapOperand>

    init(_ actions: [RemoteAction]) {
      writes = Set(actions.flatMap(\.writes))
      reads = Set(actions.flatMap(\.reads))
    }

    func conflicts(with other: Self) -> Bool {
      !writes.isDisjoint(with: other.writes.union(other.reads))
        || !other.writes.isDisjoint(with: reads)
    }
  }

  /// The values this action writes.
  private var writes: [TapOperand] {
    switch kind {
    case .setIntTo(let target, _): [.integer(target)]
    case .setFloatTo(let target, _): [.float(target)]
    case .setString(let target, _): [.text(target)]
    case .host, .hostNamed: []
    }
  }

  /// Whether this action calls the host, which AndroidX does synchronously, in the middle of the
  /// list (`CoreDocument.java:1053`, `AndroidRemoteContext.java:396`).
  private var isHostAction: Bool {
    switch kind {
    case .host, .hostNamed: true
    case .setIntTo, .setFloatTo, .setString: false
    }
  }

  /// Whether this action reads a variable, which a host callback may have written.
  private var readsVariable: Bool { reads.contains(where: \.isVariable) }

  /// The variables and system values this action reads.
  private var reads: [TapOperand] {
    let operand: TapOperand? =
      switch kind {
      case .setIntTo(_, let newInt): .integer(newInt.node)
      case .setFloatTo(_, let newFloat): .float(newFloat.node)
      case .setString(_, let newText): .text(newText.node)
      case .hostNamed(_, .float(let float)): .float(float.node)
      case .hostNamed(_, .int(let variable)): .integer(RemoteInt(variable).node)
      case .hostNamed(_, .string(let string)): .text(string.node)
      case .host, .hostNamed(_, .none): nil
      }
    return operand?.leaves ?? []
  }

  /// An operand of a text, integer or float expression; ``leaves`` reaches a variable through
  /// either numeric view.
  private enum TapOperand: Hashable {
    case text(RemoteString.Node)
    case integer(RemoteInt.Node)
    case float(RemoteFloat.Node)

    /// Whether this operand is a variable, which a host can write.
    var isVariable: Bool {
      switch self {
      case .text(.variable), .integer(.variable), .float(.variable): true
      case .text(.constant), .text(.number), .text(.concatenation), .text(.lookup),
        .text(.withoutText), .integer(.constant), .integer(.floatView), .integer(.unary),
        .integer(.binary), .float(.constant), .float(.system), .float(.declared),
        .float(.canvasSize), .float(.canvasPixels), .float(.scroll), .float(.integerView),
        .float(.unary), .float(.binary):
        false
      }
    }

    /// The leaves this operand reads: itself when it has no inputs.
    var leaves: [Self] {
      let inputs = inputs
      return inputs.isEmpty ? [self] : inputs.flatMap(\.leaves)
    }

    /// The leaves read through a computed text: none for a direct copy of a variable, which
    /// AndroidX reads when the action runs (`AndroidRemoteContext.overrideText`).
    var computedInputs: Set<Self> { Set(inputs.flatMap(\.leaves)) }

    var inputs: [Self] {
      switch self {
      case .text(.number(let number, _, _, _)): [.float(number)]
      case .text(.concatenation(let lhs, let rhs)): [.text(lhs), .text(rhs)]
      case .text(.lookup(let index, let choices)): [.integer(index)] + choices.map(Self.text)
      case .integer(.floatView(let operand)): [.float(operand)]
      case .integer(.unary(_, let operand)): [.integer(operand)]
      case .integer(.binary(_, let lhs, let rhs)): [.integer(lhs), .integer(rhs)]
      case .float(.integerView(let operand)): [.integer(operand)]
      case .float(.unary(_, let operand)): [.float(operand)]
      case .float(.binary(_, let lhs, let rhs)): [.float(lhs), .float(rhs)]
      case .text(.constant), .text(.variable), .text(.withoutText), .integer(.constant),
        .integer(.variable), .float(.constant), .float(.variable), .float(.system),
        .float(.declared), .float(.canvasSize), .float(.canvasPixels), .float(.scroll):
        []
      }
    }
  }
}

/// A view's accessibility role, as `CoreSemantics` records it.
public enum RemoteAccessibilityRole: Hashable, Sendable {
  case button, checkbox, toggle, radioButton, tab, image, popUpButton, picker, carousel

  var wire: Int32 {
    switch self {
    case .button: CoreSemantics.roleButton
    case .checkbox: CoreSemantics.roleCheckbox
    case .toggle: CoreSemantics.roleSwitch
    case .radioButton: CoreSemantics.roleRadioButton
    case .tab: CoreSemantics.roleTab
    case .image: CoreSemantics.roleImage
    case .popUpButton: CoreSemantics.roleDropdownList
    case .picker: CoreSemantics.rolePicker
    case .carousel: CoreSemantics.roleCarousel
    }
  }
}

/// How a view's accessibility element relates to its children's.
public enum RemoteAccessibilityChildBehavior: Hashable, Sendable {
  /// The children are separate elements (`CoreSemantics` `MODE_SET`).
  case contain
  /// The children's labels merge into this one (`MODE_MERGE`).
  case combine
  /// The children are hidden; only this element's own label is read (`MODE_CLEAR_AND_SET`).
  case ignore

  var wire: Int32 {
    switch self {
    case .contain: CoreSemantics.modeSet
    case .combine: CoreSemantics.modeMerge
    case .ignore: CoreSemantics.modeClearAndSet
    }
  }
}

/// One modifier, as the writer applies it to the next built-in view.
enum RemoteModifierElement: Sendable {
  enum Length: Sendable {
    case exact(RemoteFloat)
    case fill(Double)
  }

  case frame(width: Length?, height: Length?)
  /// The least length the view takes on each axis, in points, even when offered less; `nil`
  /// leaves that axis free.
  case minimumSize(width: Double?, height: Double?)
  case padding(RemoteEdgeInsets)
  case background(RemoteColor, RemoteShape)
  case border(RemoteColor, width: Double, cornerRadius: Double)
  case clip(RemoteShape)
  case offset(x: RemoteFloat, y: RemoteFloat)
  case zIndex(Double)
  case visibility(RemoteVisibility)
  case visibilityVariable(RemoteVariable<RemoteVisibility>)
  case visibleIf(RemoteBool)
  case tap([RemoteAction])
  case accessibilityLabel(RemoteString)
  case accessibilityValue(RemoteString)
  case accessibilityRole(RemoteAccessibilityRole)
  case accessibilityChildren(RemoteAccessibilityChildBehavior)
  case flexWeight(Double)
  /// Clips the component and scrolls its children; written last, innermost, by a scroll view.
  case scroll(RemoteScrollConfiguration)
}

/// A view and one built-in modifier: what `padding`, `frame`, `background` and the other
/// built-in modifiers return, as SwiftUI's return `ModifiedContent`. Modifiers nest
/// outermost-first, as SwiftUI's do: `.padding(16).background(.blue)` paints the padding blue.
///
/// A concrete type rather than `some RemoteView`, so a modified view's type can be inferred
/// inside a `for` loop in a builder.
public struct RemoteModifiedContent<Content: RemoteView>: RemoteView, RemotePrimitive,
  RemoteContentWrapping
{
  public typealias Body = Never

  package var wrappedContent: any RemoteStackContent { content }

  let content: Content
  let modifier: RemoteModifierElement

  package func write(to writer: RemoteWriter) throws(RemoteEncodingError) {
    // A rounded background is drawn behind its content, which is a child of the background, so
    // the background never clips it. A shape with uneven corners still clips, as one radius is
    // all a `DrawRoundRect` takes.
    // A spacer has no children to clip, and drawing behind would move its stack sizing off it.
    if case .background(let color, .roundedCorners(let a, let b, let c, let d)) = modifier,
      a == b, b == c, c == d, !isSpacer(content)
    {
      return try writer.writeRoundedBackground(color, cornerRadius: a, content: content)
    }
    try writer.withModifier(modifier) { () throws(RemoteEncodingError) in
      try writer.write(content)
    }
  }
}

extension RemoteModifiedContent: RemoteFlexWeightReporting {
  /// An exact frame along the stack fixes the length, so the view shares none of the space, as
  /// SwiftUI's `frame(width:height:)`; a spacer under it still writes its weight.
  package func flexibleMembers(alongWidth: Bool) -> FlexibleMembers {
    let members = RcCreation.flexibleMembers(content, alongWidth: alongWidth)
    switch (modifier, alongWidth) {
    case (.frame(width: .exact?, _), true), (.frame(_, height: .exact?), false):
      return FlexibleMembers(weighted: members.weighted, sharing: 0)
    default: return members
    }
  }
}

/// The box a rounded background draws on: its content is its only child.
struct RoundedBackgroundBox<Content: RemoteView>: RemoteView, RemotePrimitive {
  typealias Body = Never

  let drawBehind: RemoteWriter.DrawBehind
  let content: Content

  package func write(to writer: RemoteWriter) throws(RemoteEncodingError) {
    try writer.writeLayout(
      .boxLayout(writer.centeredBox()), kind: .wrapper, content: content, drawBehind: drawBehind)
  }
}

/// A view a stack shares its leftover space with: what ``RemoteView/flexWeight(_:)`` makes. It is
/// stack content, not a view, so only a stack's builder accepts it.
public struct RemoteFlexWeightedContent<Content: RemoteView>: RemoteStackContent, RemotePrimitive,
  RemoteFlexWeightReporting
{
  package func flexibleMembers(alongWidth: Bool) -> FlexibleMembers { .one }

  let content: Content
  let weight: Double

  package func write(to writer: RemoteWriter) throws(RemoteEncodingError) {
    try writer.withModifier(.flexWeight(weight)) { () throws(RemoteEncodingError) in
      try writer.write(content)
    }
  }
}

extension RemoteView {
  private func modifier(_ element: RemoteModifierElement) -> RemoteModifiedContent<Self> {
    RemoteModifiedContent(content: self, modifier: element)
  }

  // MARK: Size

  /// A fixed width, height or both, in points; a `nil` axis keeps the view's own size.
  public func frame(width: RemoteFloat? = nil, height: RemoteFloat? = nil) -> RemoteModifiedContent<
    Self
  > {
    modifier(.frame(width: width.map { .exact($0) }, height: height.map { .exact($0) }))
  }

  /// Grows to the space the parent offers on each given axis: `.frame(maxWidth: .infinity)`.
  public func frame(maxWidth: RemoteMaxLength? = nil, maxHeight: RemoteMaxLength? = nil)
    -> RemoteModifiedContent<Self>
  {
    modifier(
      .frame(
        width: maxWidth.map { .fill($0.fraction) }, height: maxHeight.map { .fill($0.fraction) }))
  }

  /// The full width the parent offers, and a fixed height.
  public func frame(maxWidth: RemoteMaxLength, height: RemoteFloat) -> RemoteModifiedContent<Self> {
    modifier(.frame(width: .fill(maxWidth.fraction), height: .exact(height)))
  }

  /// A fixed width, and the full height the parent offers.
  public func frame(width: RemoteFloat, maxHeight: RemoteMaxLength) -> RemoteModifiedContent<Self> {
    modifier(.frame(width: .exact(width), height: .fill(maxHeight.fraction)))
  }

  /// Takes a share of the space a stack has left after its other children, in proportion to
  /// `weight` (above 0) among the weighted children. Stack content only.
  public func flexWeight(_ weight: Double) -> RemoteFlexWeightedContent<Self> {
    RemoteFlexWeightedContent(content: self, weight: weight)
  }

  // MARK: Spacing and position

  /// `length` points on every edge. 16 points, as SwiftUI usually pads, unless given.
  public func padding(_ length: RemoteFloat = 16) -> RemoteModifiedContent<Self> {
    padding(.all, length)
  }

  /// `length` points on the given edges.
  public func padding(_ edges: RemoteEdgeSet, _ length: RemoteFloat = 16) -> RemoteModifiedContent<
    Self
  > {
    func inset(_ edge: RemoteEdgeSet) -> RemoteFloat { edges.contains(edge) ? length : 0 }
    return padding(
      RemoteEdgeInsets(
        top: inset(.top), leading: inset(.leading), bottom: inset(.bottom),
        trailing: inset(.trailing)))
  }

  /// Each edge's own inset. Leading is the left edge: the wire's padding is not mirrored for a
  /// right-to-left layout.
  public func padding(_ insets: RemoteEdgeInsets) -> RemoteModifiedContent<Self> {
    modifier(.padding(insets))
  }

  /// Moves the view by `x` and `y` points without changing its layout.
  public func offset(x: RemoteFloat = 0, y: RemoteFloat = 0) -> RemoteModifiedContent<Self> {
    modifier(.offset(x: x, y: y))
  }

  /// Draws this view above siblings with a lower value.
  public func zIndex(_ value: Double) -> RemoteModifiedContent<Self> { modifier(.zIndex(value)) }

  // MARK: Drawing

  /// Fills the view's bounds behind its content.
  public func background(_ color: RemoteColor) -> RemoteModifiedContent<Self> {
    modifier(.background(color, .rectangle))
  }

  /// Fills `shape` behind the content, without clipping the content, as SwiftUI's does. A rounded
  /// shape is drawn on a box around the content (AndroidX's `drawWithContent`), so content that
  /// overflows, through an offset say, still shows; the modifiers applied after the background
  /// go on a box around that one. A shape with uneven corners clips the content, as one radius
  /// is all the wire's rounded rectangle takes.
  public func background(_ color: RemoteColor, in shape: RemoteShape) -> RemoteModifiedContent<Self>
  {
    modifier(.background(color, shape))
  }

  /// Clips the view and its content to `shape`.
  public func clipShape(_ shape: RemoteShape) -> RemoteModifiedContent<Self> {
    modifier(.clip(shape))
  }

  /// Strokes the view's outline, `width` points wide, with corners rounded by `cornerRadius`.
  public func border(_ color: RemoteColor, width: Double = 1, cornerRadius: Double = 0)
    -> RemoteModifiedContent<Self>
  {
    modifier(.border(color, width: width, cornerRadius: cornerRadius))
  }

  // MARK: State and input

  /// Shows, hides or removes the view.
  ///
  /// With other visibility modifiers on the view, it is gone while any removes it, else hidden
  /// while any hides it.
  public func visibility(_ visibility: RemoteVisibility) -> RemoteModifiedContent<Self> {
    modifier(.visibility(visibility))
  }

  /// Shows, hides or removes the view as the host writes `variable`.
  ///
  /// Combines with the view's other visibility modifiers as `visibility(_:)` with a value does.
  public func visibility(_ variable: RemoteVariable<RemoteVisibility>) -> RemoteModifiedContent<
    Self
  > {
    modifier(.visibilityVariable(variable))
  }

  /// Hides the view, keeping its space, as SwiftUI's `hidden()`.
  ///
  /// Combines with the view's other visibility modifiers as `visibility(_:)` with a value does.
  public func hidden() -> RemoteModifiedContent<Self> { visibility(.invisible) }

  /// Shows the view while `condition` holds and removes it, taking no space, while it does not.
  ///
  /// Combines with the view's other visibility modifiers as `visibility(_:)` with a value does.
  public func visible(if condition: RemoteBool) -> RemoteModifiedContent<Self> {
    modifier(.visibleIf(condition))
  }

  /// Runs `actions`, in order, when the view is tapped. For a control, prefer ``RemoteButton``,
  /// which also tells assistive technologies the view is a button.
  public func onTapGesture(_ actions: RemoteAction...) -> RemoteModifiedContent<Self> {
    onTapGesture(actions)
  }

  public func onTapGesture(_ actions: [RemoteAction]) -> RemoteModifiedContent<Self> {
    modifier(.tap(actions))
  }

  // MARK: Accessibility

  /// What VoiceOver and the other assistive technologies read for this view.
  public func accessibilityLabel(_ label: RemoteString) -> RemoteModifiedContent<Self> {
    modifier(.accessibilityLabel(label))
  }

  /// The view's current value or state, read after its label ("50 percent", "On").
  public func accessibilityValue(_ value: RemoteString) -> RemoteModifiedContent<Self> {
    modifier(.accessibilityValue(value))
  }

  /// What kind of control the view is.
  public func accessibilityRole(_ role: RemoteAccessibilityRole) -> RemoteModifiedContent<Self> {
    modifier(.accessibilityRole(role))
  }

  /// Makes the view one accessibility element, keeping, merging or hiding its children's.
  public func accessibilityElement(children: RemoteAccessibilityChildBehavior = .ignore)
    -> RemoteModifiedContent<Self>
  {
    modifier(.accessibilityChildren(children))
  }
}
