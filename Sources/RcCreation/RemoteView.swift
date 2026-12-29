/// Anything a stack's content builder accepts: every ``RemoteView``, and a view given a
/// ``RemoteView/flexWeight(_:)``, which only ``RemoteHStack`` and ``RemoteVStack`` can lay out.
///
/// A flex-weighted view is stack content but not a view, so placing one anywhere else is a
/// compile-time error rather than a document a player cannot lay out.
public protocol RemoteStackContent: Sendable {}

/// A piece of remote UI, composed as a SwiftUI `View` is.
///
/// The built-in views (``RemoteVStack``, ``RemoteHStack``, ``RemoteZStack``, ``RemoteText``,
/// ``RemoteCanvas``, ``RemoteSpacer``, ``RemoteColor``) write operations. Your own views are
/// structs whose `body` composes those, and every modifier applies to them as it does to a
/// built-in view:
///
/// ```swift
/// struct Badge: RemoteView {
///   let label: RemoteString
///   var body: some RemoteView {
///     RemoteText(label)
///       .font(.caption)
///       .foregroundStyle(.white)
///       .padding(.horizontal, 8)
///       .background(.red, in: .roundedRectangle(cornerRadius: 8))
///   }
/// }
///
/// Badge(label: "New").padding(4)
/// ```
///
/// The tree is static: each view's type records its children's types, as SwiftUI's does.
public protocol RemoteView: RemoteStackContent {
  /// The type of view this view's body is.
  associatedtype Body: RemoteView

  /// The view's content.
  @RemoteViewBuilder var body: Body { get }
}

extension Never: RemoteView {
  public typealias Body = Never
}

extension RemoteView where Body == Never {
  /// A built-in view writes its own operations; it has no body to read.
  public var body: Never { fatalError("\(Self.self) writes its own operations") }
}

/// Content that writes its own operations: every built-in view, and the builder's own types.
/// Package-internal, so the writer stays out of the public API; a view outside this package is
/// written through its `body`.
package protocol RemotePrimitive: RemoteStackContent {
  /// How many children of a stack content of this type may write.
  static func children(_ search: inout StackChildrenSearch) -> StackChildrenOfType

  func write(to writer: RemoteWriter) throws(RemoteEncodingError)
}

extension RemotePrimitive {
  /// A built-in view is one component.
  package static func children(_ search: inout StackChildrenSearch) -> StackChildrenOfType {
    .oneAtMost
  }
}

/// Content that can count its children that share a stack's leftover space, through the builder's
/// own types: `flexWeight` is stack content, so it is only ever a stack's direct child.
package protocol RemoteFlexWeightReporting {
  /// The members of a row (`alongWidth`) or a column.
  func flexibleMembers(alongWidth: Bool) -> FlexibleMembers
}

/// How many children a stack has, and how many of them take a share of its leftover space.
package struct FlexibleMembers {
  /// The children weighted on the wire: a play-time switch's spacers sit in its state boxes.
  let weighted: Int
  /// The children sharing the space as SwiftUI sizes them: a switch as its state with the most.
  let sharing: Int
  let children: StackChildren

  static let zero = FlexibleMembers(weighted: 0, sharing: 0, children: .none)
  static let one = FlexibleMembers(weighted: 1, sharing: 1, children: .one)
  static let oneFixed = FlexibleMembers(weighted: 0, sharing: 0, children: .one)

  static func + (lhs: Self, rhs: Self) -> Self {
    FlexibleMembers(
      weighted: lhs.weighted + rhs.weighted, sharing: lhs.sharing + rhs.sharing,
      children: lhs.children + rhs.children)
  }
}

/// How many children a stack's content writes, as far as it tells before it is written.
enum StackChildren {
  case none, one, several
  /// Only the type of the content is known.
  case ofType(any RemoteStackContent.Type)

  var mayBeSeveral: Bool {
    switch self {
    case .none, .one: false
    case .several: true
    case .ofType(let content): StackChildrenSearch.mayFindSeveral(in: content)
    }
  }

  static func + (lhs: Self, rhs: Self) -> Self {
    switch (lhs, rhs) {
    case (.none, let only), (let only, .none): only
    default: .several
    }
  }
}

/// A wrapper that writes its content with something added (a modifier, an environment value):
/// what the stacks look through to find a spacer.
package protocol RemoteContentWrapping {
  var wrappedContent: any RemoteStackContent { get }
}

/// The children of `content` that share a stack's leftover space: each one given a
/// ``RemoteView/flexWeight(_:)``, or a flexible ``RemoteSpacer``, however modified.
func flexibleMembers(_ content: some RemoteStackContent, alongWidth: Bool) -> FlexibleMembers {
  if let reporting = content as? any RemoteFlexWeightReporting {
    return reporting.flexibleMembers(alongWidth: alongWidth)
  }
  if let wrapper = content as? any RemoteContentWrapping {
    return flexibleMembers(wrapper.wrappedContent, alongWidth: alongWidth)
  }
  // A view of your own is what its body is.
  if !(content is any RemotePrimitive), let view = content as? any RemoteView {
    return flexibleMembers(ofBodyOf: view, alongWidth: alongWidth)
  }
  return .oneFixed
}

/// The body is read before its states are installed, so what it holds does not tell how many
/// children it will write; the view's type does.
private func flexibleMembers<View: RemoteView>(ofBodyOf view: View, alongWidth: Bool)
  -> FlexibleMembers
{
  let members = flexibleMembers(view.body, alongWidth: alongWidth)
  return FlexibleMembers(
    weighted: members.weighted, sharing: members.sharing,
    children: .ofType(View.self))
}

/// The children that content of one type may write; of two answers the greater holds for both.
package enum StackChildrenOfType: Comparable {
  case oneAtMost
  /// As many as the view has around which its view modifier stands.
  case asModifiedView
  case several
}

/// A look through the types of a stack's content for one that may write more than one child.
package struct StackChildrenSearch {
  private var answers: [ObjectIdentifier: StackChildrenOfType] = [:]
  /// More than a body names. A generic view that holds itself with another argument has no end.
  private static let mostTypes = 100

  static func mayFindSeveral(in type: any RemoteStackContent.Type) -> Bool {
    var search = StackChildrenSearch()
    // The view around which this stack's modifier stands is not known here.
    return search.children(of: type) != .oneAtMost
  }

  /// - Parameter whileOpen: The answer for the type inside itself, which has nothing new to add.
  mutating func children<Content: RemoteStackContent>(
    of type: Content.Type, whileOpen: StackChildrenOfType = .oneAtMost
  ) -> StackChildrenOfType {
    let id = ObjectIdentifier(type)
    if let known = answers[id] { return known }
    guard answers.count < Self.mostTypes else { return .several }

    answers[id] = whileOpen
    let children = newChildren(of: type)
    answers[id] = children
    return children
  }

  private mutating func newChildren<Content: RemoteStackContent>(of type: Content.Type)
    -> StackChildrenOfType
  {
    if let primitive = type as? any RemotePrimitive.Type { return primitive.children(&self) }
    if let maker = type as? any RemoteStateInstallingBody.Type { return maker.children(&self) }
    guard let view = type as? any RemoteView.Type else { return .several }

    return children(ofBodyOf: view)
  }

  /// A view of your own is what its body is.
  private mutating func children<View: RemoteView>(ofBodyOf _: View.Type) -> StackChildrenOfType {
    children(of: View.Body.self)
  }
}

extension RemoteTupleView {
  package static func children(_ search: inout StackChildrenSearch) -> StackChildrenOfType {
    .several
  }
}

extension RemoteForEach {
  package static func children(_ search: inout StackChildrenSearch) -> StackChildrenOfType {
    .several
  }
}

extension AnyRemoteView {
  package static func children(_ search: inout StackChildrenSearch) -> StackChildrenOfType {
    .several
  }
}

extension RemoteModifiedByViewModifier {
  static func children(_ search: inout StackChildrenSearch) -> StackChildrenOfType {
    // A modifier inside itself shows at least the view it is put around there.
    let ofBody = search.children(of: Modifier.Body.self, whileOpen: .asModifiedView)
    return ofBody == .asModifiedView ? search.children(of: Content.self) : ofBody
  }
}

extension RemoteViewModifierContent {
  package static func children(_ search: inout StackChildrenSearch) -> StackChildrenOfType {
    .asModifiedView
  }
}

extension RemoteStyledButton {
  package static func children(_ search: inout StackChildrenSearch) -> StackChildrenOfType {
    .several
  }
}

extension RemoteConditionalContent {
  package static func children(_ search: inout StackChildrenSearch) -> StackChildrenOfType {
    let first = search.children(of: First.self)
    return first == .several ? first : max(first, search.children(of: Second.self))
  }
}

extension Optional where Wrapped: RemoteStackContent {
  package static func children(_ search: inout StackChildrenSearch) -> StackChildrenOfType {
    search.children(of: Wrapped.self)
  }
}

extension RemoteModifiedContent {
  package static func children(_ search: inout StackChildrenSearch) -> StackChildrenOfType {
    search.children(of: Content.self)
  }
}

extension RemoteEnvironmentContent {
  package static func children(_ search: inout StackChildrenSearch) -> StackChildrenOfType {
    search.children(of: Content.self)
  }
}

extension RemoteEnvironmentReader {
  package static func children(_ search: inout StackChildrenSearch) -> StackChildrenOfType {
    search.children(of: Content.self)
  }
}

/// Whether `content` is a ``RemoteSpacer``, however modified: it has no children to draw.
func isSpacer(_ content: some RemoteStackContent) -> Bool {
  if content is RemoteSpacer { return true }
  if let wrapper = content as? any RemoteContentWrapping { return isSpacer(wrapper.wrappedContent) }
  return false
}

extension RemoteTupleView: RemoteFlexWeightReporting {
  package func flexibleMembers(alongWidth: Bool) -> FlexibleMembers {
    RcCreation.flexibleMembers(first, alongWidth: alongWidth)
      + RcCreation.flexibleMembers(second, alongWidth: alongWidth)
  }
}

extension RemoteConditionalContent: RemoteFlexWeightReporting {
  package func flexibleMembers(alongWidth: Bool) -> FlexibleMembers {
    switch storage {
    case .first(let content): RcCreation.flexibleMembers(content, alongWidth: alongWidth)
    case .second(let content): RcCreation.flexibleMembers(content, alongWidth: alongWidth)
    }
  }
}

extension Optional: RemoteFlexWeightReporting where Wrapped: RemoteStackContent {
  package func flexibleMembers(alongWidth: Bool) -> FlexibleMembers {
    map { content in RcCreation.flexibleMembers(content, alongWidth: alongWidth) } ?? .zero
  }
}

extension RemoteForEach: RemoteFlexWeightReporting {
  package func flexibleMembers(alongWidth: Bool) -> FlexibleMembers {
    contents.reduce(.zero) { members, content in
      members + RcCreation.flexibleMembers(content, alongWidth: alongWidth)
    }
  }
}

/// No view: what an empty builder produces.
public struct EmptyRemoteView: RemoteView, RemotePrimitive {
  public typealias Body = Never

  public init() {}

  package func write(to writer: RemoteWriter) throws(RemoteEncodingError) {}
}

extension EmptyRemoteView: RemoteFlexWeightReporting {
  package func flexibleMembers(alongWidth: Bool) -> FlexibleMembers { .zero }
}

/// Two pieces of content, one after the other: what the builder makes of consecutive statements.
public struct RemoteTupleView<First: RemoteStackContent, Second: RemoteStackContent>:
  RemoteStackContent, RemotePrimitive
{
  let first: First
  let second: Second

  package func write(to writer: RemoteWriter) throws(RemoteEncodingError) {
    try writer.write(first)
    try writer.write(second)
  }
}

extension RemoteTupleView: RemoteView where First: RemoteView, Second: RemoteView {
  public typealias Body = Never
}

/// One of two pieces of content, as an `if`–`else` or a `switch` chose.
public struct RemoteConditionalContent<First: RemoteStackContent, Second: RemoteStackContent>:
  RemoteStackContent, RemotePrimitive
{
  enum Storage: Sendable {
    case first(First)
    case second(Second)
  }

  let storage: Storage

  package func write(to writer: RemoteWriter) throws(RemoteEncodingError) {
    switch storage {
    case .first(let content): try writer.write(content)
    case .second(let content): try writer.write(content)
    }
  }
}

extension RemoteConditionalContent: RemoteView where First: RemoteView, Second: RemoteView {
  public typealias Body = Never
}

extension Optional: RemoteStackContent where Wrapped: RemoteStackContent {}

extension Optional: RemotePrimitive where Wrapped: RemoteStackContent {
  package func write(to writer: RemoteWriter) throws(RemoteEncodingError) {
    if let content = self { try writer.write(content) }
  }
}

extension Optional: RemoteView where Wrapped: RemoteView {
  public typealias Body = Never
}

/// One piece of content for each element of a collection, as SwiftUI's `ForEach`: the way to
/// repeat views in a builder.
///
/// ```swift
/// RemoteHStack(spacing: 8) {
///   RemoteForEach(["VStack", "HStack", "ZStack"]) { label in
///     Chip(label: label)
///   }
/// }
/// ```
///
/// The collection is read when the view is built, and each element's content is written in
/// order. Content can be stack content, so a stack's repeated children can take a flex weight.
public struct RemoteForEach<Content: RemoteStackContent>:
  RemoteStackContent, RemotePrimitive
{
  let contents: [Content]

  public init<Data: Sequence>(
    _ data: Data, @RemoteViewBuilder content: (Data.Element) -> Content
  ) {
    contents = data.map(content)
  }

  /// The same content for SwiftUI's `id:` spelling. The id is not used: a document is built once.
  // Disfavoured: a client's own initializer with these parameters is preferred.
  @_disfavoredOverload
  public init<Data: Sequence, ID: Hashable>(
    _ data: Data, id _: KeyPath<Data.Element, ID>,
    @RemoteViewBuilder content: (Data.Element) -> Content
  ) {
    self.init(data, content: content)
  }

  package func write(to writer: RemoteWriter) throws(RemoteEncodingError) {
    for content in contents { try writer.write(content) }
  }
}

extension RemoteForEach: RemoteView where Content: RemoteView {
  public typealias Body = Never
}

/// A view whose type is hidden: for `if #available` branches, and for storing views of
/// different types together.
public struct AnyRemoteView: RemoteView, RemotePrimitive, RemoteContentWrapping {
  public typealias Body = Never

  let view: any RemoteView

  package var wrappedContent: any RemoteStackContent { view }

  public init(_ view: some RemoteView) { self.view = view }

  package func write(to writer: RemoteWriter) throws(RemoteEncodingError) {
    try writer.write(view)
  }
}

/// Builds a view's content from statements, `if` and `switch`, as SwiftUI's `@ViewBuilder` does.
/// Repeated content is a ``RemoteForEach``.
///
/// Consecutive statements fold pairwise (`buildPartialBlock`), so a block of any length is one
/// static type. Parameter packs would give the same tree, but a variadic generic type needs the
/// Swift 5.9 runtime (iOS 17, macOS 14), above this package's floor.
@resultBuilder
public enum RemoteViewBuilder {
  public static func buildExpression<Content: RemoteStackContent>(_ content: Content) -> Content {
    content
  }

  public static func buildBlock() -> EmptyRemoteView { EmptyRemoteView() }

  public static func buildPartialBlock<Content: RemoteStackContent>(first content: Content)
    -> Content
  {
    content
  }

  public static func buildPartialBlock<First: RemoteStackContent, Next: RemoteStackContent>(
    accumulated: First, next: Next
  ) -> RemoteTupleView<First, Next> {
    RemoteTupleView(first: accumulated, second: next)
  }

  public static func buildOptional<Content: RemoteStackContent>(_ content: Content?) -> Content? {
    content
  }

  public static func buildEither<First: RemoteStackContent, Second: RemoteStackContent>(
    first content: First
  ) -> RemoteConditionalContent<First, Second> {
    RemoteConditionalContent(storage: .first(content))
  }

  public static func buildEither<First: RemoteStackContent, Second: RemoteStackContent>(
    second content: Second
  ) -> RemoteConditionalContent<First, Second> {
    RemoteConditionalContent(storage: .second(content))
  }

  public static func buildLimitedAvailability(_ content: some RemoteView) -> AnyRemoteView {
    AnyRemoteView(content)
  }
}
