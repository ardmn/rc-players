import RcWireOperations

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

  /// The whole width of a list's row. A row that needs a box, such as an aligned frame, starts at
  /// the leading edge of it.
  package func listRowWidth() -> RemoteModifiedContent<Self> {
    modifier(.frame(width: .fill(1), height: nil, role: .listRow))
  }

  /// A frame of a fixed width, height or both that places the view at `alignment`; a `nil` axis
  /// keeps the view's own size.
  ///
  /// - Parameters:
  ///   - width: The frame's width, in points.
  ///   - height: The frame's height, in points.
  ///   - alignment: Where the view sits in the frame. A spacer, and an image whose frame sets both
  ///     axes, take the frame's size themselves.
  public func frame(
    width: RemoteFloat? = nil, height: RemoteFloat? = nil, alignment: RemoteAlignment
  ) -> RemoteModifiedContent<Self> {
    modifier(
      .frame(
        width: width.map { .exact($0) }, height: height.map { .exact($0) }, alignment: alignment))
  }

  /// A frame that grows to the space the parent offers on each given axis and places the view at
  /// `alignment`.
  ///
  /// - Parameters:
  ///   - maxWidth: How much of the offered width the frame takes.
  ///   - maxHeight: How much of the offered height the frame takes.
  ///   - alignment: Where the view sits in the frame. A spacer, and an image whose frame sets both
  ///     axes, take the frame's size themselves.
  @_disfavoredOverload  // Else `frame(alignment:)` is ambiguous.
  public func frame(
    maxWidth: RemoteMaxLength? = nil, maxHeight: RemoteMaxLength? = nil,
    alignment: RemoteAlignment
  ) -> RemoteModifiedContent<Self> {
    modifier(
      .frame(
        width: maxWidth.map { .fill($0.fraction) }, height: maxHeight.map { .fill($0.fraction) },
        alignment: alignment))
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
