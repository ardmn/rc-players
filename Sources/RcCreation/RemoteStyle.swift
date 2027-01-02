/// How one kind of control is drawn: a control of your own is a ``RemoteStyledView`` of its
/// ``RemoteStyleConfiguration``, and its styles draw that:
///
/// ```swift
/// struct DialConfiguration: RemoteStyleConfiguration {
///   let label: AnyRemoteView
///   static var builtInStyle: RingDialStyle { RingDialStyle() }
/// }
/// struct Dial<Label: RemoteView>: RemoteView {
///   @RemoteViewBuilder let label: Label
///   var body: some RemoteView {
///     RemoteStyledView(DialConfiguration(label: AnyRemoteView(label)))
///   }
/// }
/// struct RingDialStyle: RemoteStyle {
///   func makeBody(configuration: DialConfiguration) -> some RemoteView {
///     configuration.label.background(.red)
///   }
/// }
/// nonisolated extension RemoteView {
///   func dialStyle(_ style: some RemoteStyle<DialConfiguration>) -> some RemoteView {
///     controlStyle(style)
///   }
/// }
/// ```
///
/// `nonisolated` is for a module whose default isolation is the main actor, as a new Xcode app's.
public protocol RemoteStyle<StyleConfiguration>: Sendable {
  associatedtype StyleConfiguration: RemoteStyleConfiguration
  associatedtype Body: RemoteView

  @RemoteViewBuilder func makeBody(configuration: StyleConfiguration) -> Body
}

/// What the styles of one kind of control draw.
public protocol RemoteStyleConfiguration: Sendable {
  associatedtype BuiltInStyle: RemoteStyle where BuiltInStyle.StyleConfiguration == Self

  /// Draws the control where no view around it sets a style. It draws the configuration
  /// itself: a ``RemoteStyledView`` in it, or ``RemoteAutomaticStyle``, would be drawn by it again.
  static var builtInStyle: BuiltInStyle { get }
}

/// A control drawn by its style: the nearest one set with ``RemoteView/controlStyle(_:)``, else
/// the built-in one.
///
/// Inside a style it is drawn by the next one out, so a style can add to the one around it:
///
/// ```swift
/// struct FramedDialStyle: RemoteStyle {
///   func makeBody(configuration: DialConfiguration) -> some RemoteView {
///     RemoteStyledView(configuration).padding(4)
///   }
/// }
/// ```
///
/// A button is disabled around it, not in its style: `disabled()` on this view throws
/// ``RemoteEncodingError/buttonDisabledInStyle``.
public struct RemoteStyledView<Configuration: RemoteStyleConfiguration>: RemoteView,
  RemotePrimitive
{
  public typealias Body = Never

  let configuration: Configuration

  public init(_ configuration: Configuration) { self.configuration = configuration }

  /// Specialized for buttons, as a generic view's `write` is reached without its type.
  @_specialize(where Configuration == RemoteButtonStyleConfiguration)
  package func write(to writer: RemoteWriter) throws(RemoteEncodingError) {
    try writer.writeStyled(configuration)
  }
}

/// The built-in style for a control, whatever is set around it: every control's default.
public struct RemoteAutomaticStyle<StyleConfiguration: RemoteStyleConfiguration>: RemoteStyle {
  public init() {}

  public func makeBody(configuration: StyleConfiguration) -> some RemoteView {
    RemoteStyledView(configuration).controlStyle(self)
  }
}

extension RemoteView {
  /// Draws the controls inside this view that `style` is for with it. The modifier of your own
  /// control calls this, as ``buttonStyle(_:)`` does.
  public func controlStyle<Style: RemoteStyle>(_ style: Style) -> RemoteEnvironmentContent<Self> {
    RemoteEnvironmentContent(content: self) {
      let key = ControlStyleKey<Style.StyleConfiguration>.self
      $0[key] = SetStyle(style, inside: $0[key])
    }
  }
}

/// A style set around a view. Its identity tells whether it is being drawn.
private final class SetStyle<Configuration: RemoteStyleConfiguration>: Sendable {
  /// The view the style draws a control as, with the style's `@RemoteState` installed.
  let body: @Sendable (Configuration, RemoteWriter) throws(RemoteEncodingError) -> any RemoteView
  let isPlainButton: Bool
  /// The style set around the view that sets this one.
  let enclosing: SetStyle?

  init<Style: RemoteStyle>(_ style: Style, inside enclosing: SetStyle?)
  where Style.StyleConfiguration == Configuration {
    if style is RemoteAutomaticStyle<Configuration> {
      body = { configuration, writer throws(RemoteEncodingError) in
        try writer.installedBody(of: Configuration.builtInStyle, for: configuration)
      }
      isPlainButton = Configuration.BuiltInStyle.self == RemotePlainButtonStyle.self
    } else {
      body = { configuration, writer throws(RemoteEncodingError) in
        try writer.installedBody(of: style, for: configuration)
      }
      isPlainButton = Style.self == RemotePlainButtonStyle.self
    }
    self.enclosing = enclosing
  }
}

/// The nearest style set for a kind of control: `nil` for the built-in one.
private struct ControlStyleKey<Configuration: RemoteStyleConfiguration>: RemoteEnvironmentKey {
  static var defaultValue: SetStyle<Configuration>? { nil }
}

/// The label of a button that `style` draws, with that style in force for the buttons in it.
/// A class, as the writer's cast of a struct of this size to a protocol copies it to the heap.
private final class StyledButtonLabel: RemoteView, RemotePrimitive, RemoteContentWrapping {
  typealias Body = Never

  let content: any RemoteView
  let style: ObjectIdentifier

  init(content: any RemoteView, style: ObjectIdentifier) {
    self.content = content
    self.style = style
  }

  var wrappedContent: any RemoteStackContent { content }

  func write(to writer: RemoteWriter) throws(RemoteEncodingError) {
    let index = writer.stylesBeingDrawn.lastIndex(of: style)
    if let index { writer.stylesBeingDrawn.remove(at: index) }
    defer { if let index { writer.stylesBeingDrawn.insert(style, at: index) } }
    try writer.write(content)
  }
}

/// A control as its style draws it, ready to write.
private struct StyledControl {
  enum Drawing {
    /// The view is the button's label.
    case plainButton
    case builtInStyle, styleSetAround
  }

  let view: any RemoteView
  let drawing: Drawing
}

extension RemoteWriter {
  fileprivate func writeStyled<Configuration: RemoteStyleConfiguration>(
    _ configuration: Configuration
  ) throws(RemoteEncodingError) {
    try write(try enterStyle(of: configuration))
  }

  /// Recurses for a control in a control, so it is not generic and keeps one small value on the
  /// stack.
  private func write(_ control: StyledControl) throws(RemoteEncodingError) {
    defer { leaveStyle(control.drawing) }
    switch control.drawing {
    case .plainButton: try writePlainButton(control.view)
    case .builtInStyle, .styleSetAround: try write(control.view)
    }
  }

  /// What the style of a control draws it as. The style is then on the list of those being drawn.
  @inline(never)
  private func enterStyle<Configuration: RemoteStyleConfiguration>(
    of configuration: Configuration
  ) throws(RemoteEncodingError) -> StyledControl {
    // The button has written its tap already, in the environment around its styles.
    if !environment.isEnabled, let button = configuration as? RemoteButtonStyleConfiguration,
      button.isEnabled
    {
      throw .buttonDisabledInStyle
    }
    let style = nearestStyleNotBeingDrawn(Configuration.self)
    let isPlainStyle =
      style?.isPlainButton ?? (Configuration.BuiltInStyle.self == RemotePlainButtonStyle.self)
    // A row spaces a plain button by the views of its label.
    let plainLabel =
      isPlainStyle ? (configuration as? RemoteButtonStyleConfiguration)?.label : nil
    let view: any RemoteView =
      if let plainLabel {
        plainLabel.view
      } else if let style {
        try style.body(withStyleInLabel(configuration, ObjectIdentifier(style)), self)
      } else {
        try installedBody(of: Configuration.builtInStyle, for: configuration)
      }
    // A plain button's label is no style's body: the styles around are the label's own too.
    guard let style, plainLabel == nil else {
      return StyledControl(view: view, drawing: plainLabel == nil ? .builtInStyle : .plainButton)
    }
    stylesBeingDrawn.append(ObjectIdentifier(style))
    return StyledControl(view: view, drawing: .styleSetAround)
  }

  /// `configuration`, where a button's label leaves `style`, the one that draws the button, in
  /// force: a button in the label of a button takes the styles of that one, and any set in its body.
  private func withStyleInLabel<Configuration: RemoteStyleConfiguration>(
    _ configuration: Configuration, _ style: ObjectIdentifier
  ) -> Configuration {
    guard var button = configuration as? RemoteButtonStyleConfiguration else {
      return configuration
    }
    button.label = AnyRemoteView(StyledButtonLabel(content: button.label.view, style: style))
    return button as? Configuration ?? configuration
  }

  @inline(never)
  private func leaveStyle(_ drawing: StyledControl.Drawing) {
    switch drawing {
    case .plainButton, .builtInStyle: break
    case .styleSetAround: stylesBeingDrawn.removeLast()
    }
  }

  /// The nearest style set around the control that is not being drawn, so that each step into a
  /// style leaves one less. For up to ten styles the list costs less than changing the environment.
  /// Not inlined, as every control around a view would keep its variables on the stack.
  @inline(never)
  private func nearestStyleNotBeingDrawn<Configuration: RemoteStyleConfiguration>(
    _: Configuration.Type
  ) -> SetStyle<Configuration>? {
    var nearest = environment[ControlStyleKey<Configuration>.self]
    while let style = nearest, stylesBeingDrawn.contains(ObjectIdentifier(style)) {
      nearest = style.enclosing
    }
    return nearest
  }

  /// Not inlined, as every control around a view would keep a copy of its style on the stack.
  @inline(never)
  fileprivate func installedBody<Style: RemoteStyle>(
    of style: Style, for configuration: Style.StyleConfiguration
  ) throws(RemoteEncodingError) -> Style.Body {
    var installed = style
    try installStates(in: &installed)
    return installed.makeBody(configuration: configuration)
  }
}
