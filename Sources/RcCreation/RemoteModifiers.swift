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
    case setDouble(RemoteVariable<Double>, Double)
    case setInt(RemoteVariable<Int>, Int)
    case setString(RemoteVariable<String>, String)
    case setVisibility(RemoteVariable<RemoteVisibility>, RemoteVisibility)
    case setBool(RemoteVariable<Bool>, Bool)
    case toggle(RemoteVariable<Bool>)
    case setDoubleTo(RemoteVariable<Double>, RemoteFloat)
    /// Writes an integer variable or ``RemoteState`` (an `Int`, a `Bool` or a state enum's case)
    /// from an expression.
    case setIntTo(RemoteInt.Node, RemoteInt)
    /// Writes a float ``RemoteState`` from an expression.
    case setFloatState(RemoteFloat.Node, RemoteFloat)
    /// Writes a string ``RemoteState``.
    case setStringState(RemoteString.Node, String)
    /// A write to a ``RemoteState`` SwiftUI would not install, which SwiftUI drops.
    case droppedStateWrite
  }

  enum HostValue: Hashable, Sendable {
    case none
    case float(RemoteFloat)
    case int(RemoteVariable<Int>)
    case string(RemoteString)
  }

  let kind: Kind

  /// A write to a ``RemoteState`` SwiftUI would not install: the tap writes nothing.
  static let droppedStateWrite = RemoteAction(kind: .droppedStateWrite)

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
    RemoteAction(kind: .setDouble(variable, value))
  }

  public static func set(_ variable: RemoteVariable<Int>, to value: Int) -> RemoteAction {
    RemoteAction(kind: .setInt(variable, value))
  }

  public static func set(_ variable: RemoteVariable<String>, to value: String) -> RemoteAction {
    RemoteAction(kind: .setString(variable, value))
  }

  public static func set(
    _ variable: RemoteVariable<RemoteVisibility>, to value: RemoteVisibility
  ) -> RemoteAction {
    RemoteAction(kind: .setVisibility(variable, value))
  }

  public static func set(_ variable: RemoteVariable<Bool>, to value: Bool) -> RemoteAction {
    RemoteAction(kind: .setBool(variable, value))
  }

  /// Flips `variable`: what a switch does when tapped.
  public static func toggle(_ variable: RemoteVariable<Bool>) -> RemoteAction {
    RemoteAction(kind: .toggle(variable))
  }

  /// Writes `value`, evaluated when the action runs, to `variable`: `.set(count, to: count + 1)`.
  public static func set(_ variable: RemoteVariable<Double>, to value: RemoteFloat)
    -> RemoteAction
  {
    RemoteAction(kind: .setDoubleTo(variable, value))
  }

  public static func set(_ variable: RemoteVariable<Int>, to value: RemoteInt) -> RemoteAction {
    RemoteAction(kind: .setIntTo(RemoteInt(variable).node, value))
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

  /// What a frame is around.
  enum FrameRole {
    case view, listRow, rowButtonLabel

    /// Where a box for the frame places the view.
    var alignment: RemoteAlignment {
      switch self {
      case .view, .rowButtonLabel: .center
      case .listRow: .leading
      }
    }
  }

  /// A frame with an `alignment` is a box around the view, which places the view in it. One without
  /// is a box only around such a frame, a rounded background, a stack whose children it centres as
  /// one block or, as a list's row, a view with a width of its own, and places it as its role says.
  case frame(
    width: Length?, height: Length?, alignment: RemoteAlignment? = nil, role: FrameRole = .view)
  /// The least length the view takes on each axis, in points, even when offered less; `nil`
  /// leaves that axis free.
  case minimumSize(width: RemoteFloat?, height: RemoteFloat?)
  case padding(RemoteEdgeInsets)
  /// The theme's `defaultPadding` on these edges.
  case themePadding(RemoteEdgeSet)
  case background(RemoteColor, RemoteShape)
  case border(RemoteColor, width: Double, cornerRadius: Double)
  case clip(RemoteShape)
  case offset(x: RemoteFloat, y: RemoteFloat)
  case zIndex(Double)
  case visibility(RemoteVisibility)
  case visibilityVariable(RemoteVariable<RemoteVisibility>)
  case visibleIf(RemoteBool)
  /// A button acts on its whole label, a tap gesture on what is painted.
  case tap([RemoteAction], isButton: Bool = false)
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

extension RemoteModifiedContent {
  /// An exact frame along the stack fixes the length, so the view shares none of the space, as
  /// SwiftUI's `frame(width:height:)`; a spacer under it still writes its weight.
  package func flexibleMembers(alongWidth: Bool) -> FlexibleMembers {
    let members = RcCreation.flexibleMembers(content, alongWidth: alongWidth)
    switch (modifier, alongWidth) {
    case (.frame(width: .exact?, _, _, _), true), (.frame(_, height: .exact?, _, _), false):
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
      .boxLayout(writer.box(at: .center)), kind: .wrapper, content: content, drawBehind: drawBehind)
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

extension RemoteEdgeInsets {
  /// `length` on `edges`, and none on the others.
  // Inlined, as `padding` runs it for each view it is written on.
  @inline(__always) init(_ edges: RemoteEdgeSet, _ length: RemoteFloat) {
    func inset(_ edge: RemoteEdgeSet) -> RemoteFloat { edges.contains(edge) ? length : 0 }
    self.init(
      top: inset(.top), leading: inset(.leading), bottom: inset(.bottom),
      trailing: inset(.trailing))
  }
}
