import RcCreation

/// Collects the actions a player performs when the user activates a remote control.
@resultBuilder
public enum RemoteActionBuilder {
  public static func buildExpression(_ action: RemoteAction) -> [RemoteAction] { [action] }
  public static func buildBlock(_ actions: [RemoteAction]...) -> [RemoteAction] {
    actions.flatMap { $0 }
  }

  public static func buildOptional(_ actions: [RemoteAction]?) -> [RemoteAction] { actions ?? [] }
  public static func buildEither(first: [RemoteAction]) -> [RemoteAction] { first }
  public static func buildEither(second: [RemoteAction]) -> [RemoteAction] { second }
  public static func buildArray(_ actions: [[RemoteAction]]) -> [RemoteAction] {
    actions.flatMap { $0 }
  }
}

/// A button with actions encoded into the document. Use `RemoteAction.host` for an app event.
public struct RemoteButton<Label: RcCreation.RemoteView>: RemoteView {
  private let button: RcCreation.RemoteButton<Label>

  public init(
    role: RemoteButtonRole? = nil,
    @RemoteActionBuilder action: () -> [RemoteAction],
    @RemoteViewBuilder label: () -> Label
  ) {
    button = RcCreation.RemoteButton(role: role, actions: action(), label: label)
  }

  public var body: some RemoteView { AuthoredView(body: button) }
}

extension RemoteButton where Label == RemoteText {
  public init(
    _ title: RemoteString, role: RemoteButtonRole? = nil,
    @RemoteActionBuilder action: () -> [RemoteAction]
  ) {
    self.init(role: role, action: action) { RemoteText(title) }
  }

  @_disfavoredOverload
  public init(
    _ title: some StringProtocol, role: RemoteButtonRole? = nil,
    @RemoteActionBuilder action: () -> [RemoteAction]
  ) {
    self.init(role: role, action: action) { RemoteText(title) }
  }
}

extension RemoteView {
  /// Records actions for a single tap. The builder runs while authoring the document.
  public func onTapGesture(
    @RemoteActionBuilder perform: () -> [RemoteAction]
  ) -> some RemoteView {
    onTapGesture(perform())
  }
}
