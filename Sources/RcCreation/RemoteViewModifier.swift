/// A reusable modifier, as SwiftUI's `ViewModifier`: a function from a view to a new one, applied
/// with ``RemoteView/modifier(_:)``.
///
/// ```swift
/// struct Card: RemoteViewModifier {
///   func body(content: Content) -> some RemoteView {
///     content
///       .padding(16)
///       .background(.white, in: .roundedRectangle(cornerRadius: 12))
///   }
/// }
///
/// RemoteText("Hello").modifier(Card())
/// ```
public protocol RemoteViewModifier: Sendable {
  /// The type of view the modifier makes.
  associatedtype Body: RemoteView

  /// The view the modifier is applied to.
  typealias Content = RemoteViewModifierContent

  @RemoteViewBuilder func body(content: Content) -> Body
}

/// The view a ``RemoteViewModifier`` is applied to, inside its `body`.
public struct RemoteViewModifierContent: RemoteView, RemotePrimitive, RemoteContentWrapping {
  public typealias Body = Never

  let view: any RemoteView

  package var wrappedContent: any RemoteStackContent { view }

  package func write(to writer: RemoteWriter) throws(RemoteEncodingError) {
    try writer.write(view)
  }
}

/// A view and a ``RemoteViewModifier``: what ``RemoteView/modifier(_:)`` returns.
public struct RemoteModifiedByViewModifier<Content: RemoteView, Modifier: RemoteViewModifier>:
  RemoteView
{
  let content: Content
  let modifier: Modifier

  public var body: Modifier.Body {
    modifier.body(content: RemoteViewModifierContent(view: content))
  }
}

extension RemoteModifiedByViewModifier: RemoteStateInstallingBody {
  func body(installingStatesBy writer: RemoteWriter) throws(RemoteEncodingError)
    -> any RemoteStackContent
  {
    var installed = modifier
    try writer.installStates(in: &installed)
    return installed.body(content: RemoteViewModifierContent(view: content))
  }
}

/// A view whose `body` comes from a value that owns state as a view does, which the writer
/// installs before making the body: a view modifier.
protocol RemoteStateInstallingBody {
  /// Whether it may write more than one child of a stack.
  static func mayBeSeveral(_ search: inout SeveralChildrenSearch) -> Bool

  func body(installingStatesBy writer: RemoteWriter) throws(RemoteEncodingError)
    -> any RemoteStackContent
}

extension RemoteView {
  /// Applies `modifier` to this view.
  public func modifier<Modifier: RemoteViewModifier>(_ modifier: Modifier)
    -> RemoteModifiedByViewModifier<Self, Modifier>
  {
    RemoteModifiedByViewModifier(content: self, modifier: modifier)
  }
}
